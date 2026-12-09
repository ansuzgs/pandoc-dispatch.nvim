-- argv.lua — builds the pandoc command line. PURE module.
--
-- No vim, io, os or require: the test runner loads it in an isolated
-- environment. The catalogs (targets and toggles) come in as arguments.
--
-- Contract of build(req, targets, toggles) → pd.Command | nil, err
-- (every rule has at least one case in tests/unit/test_argv.lua):
--
--   R1  req.path must be absolute; otherwise, error.
--   R2  cwd = directory of path; the input is passed by its relative name.
--   R3  Unknown target_id → error that includes the id.
--   R4  --from=<readers[filetype]>; unknown filetype → no --from.
--   R5  Always --to=<writer>.
--   R6  Toggles in CATALOG ORDER; a flag goes in if it is on and applies to
--       the writer. A state id that does not exist → error.
--   R7  --standalone once, before the other flags, if it is on or an active
--       toggle needs it (needs_standalone), unless the target is
--       implicit_standalone.
--   R8  --pdf-engine=<pdf_engine> only if the writer is pdf.
--   R9  File mode: --output=<base>.<ext> and output = absolute path; if the
--       output is the input → error. Buffer mode: no --output,
--       output = nil; binary target → error.
--   R10 argv ends with '--', <input>.
--   R11 mode other than 'file' or 'buffer' → error; path without a file
--       name (ends in '/') → error; pdf writer without pdf_engine → error.
--   R12 req.log (a path) → --log=<path> right before '--'. No log, nothing.
--   R13 Target with standalone = true → always --standalone (in its place
--       and once, as in R7): a .tex without preamble does not compile.
--   R14 Target with defaults = 'X' → --defaults=X right after 'pandoc':
--       whatever comes after (the toggles) adds to or overrides the profile.
--   R15 req.provides (ids of toggles the profile already enables, e.g.
--       { citeproc = true }): those toggles emit no flag even when on.
--       Without provides, nothing changes.
--   R16 (v0.2) req.range = { first, last } (a selection): pandoc reads
--       stdin, so argv has neither '--' nor the input. cwd is still the
--       document's directory (relative images and bibliographies).
--   R17 (v0.2) With range, in file mode, the output is
--       <base>.L<first>-<last>.<ext>. R9 still applies.
--   R18 (v0.4) With req.section (the id of a section, sections.lua) as
--       well as its range, the output is <base>.<id>.<ext>: the same file
--       however the lines move. Everything else as R16 and R17.
--   R19 (v0.6) req.output_dir (absolute; a trailing '/' is ignored): in
--       file mode the output goes there, --output=<output_dir>/<name> with
--       the name of R9, R17 or R18; cwd and the input do not change.
--       Relative → error 'output_dir must be absolute: <dir>'. R9 compares
--       the whole paths: the input's name in another directory is not an
--       overwrite. Buffer mode: ignored.
--
-- Canonical order:
--   pandoc [--defaults=…] --from=… --to=… [--standalone] [flags] [--pdf-engine=…] [--output=…] [--log=…] [-- input]
--
-- build modifies none of its arguments.

local M = {}

local function split_path(path)
  local dir, name = path:match('^(.*)/([^/]*)$')
  if dir == '' then
    dir = '/'
  end
  return dir, name
end

local function strip_ext(name)
  return name:match('^(.+)%.[^.]*$') or name
end

local function join(dir, name)
  if dir == '/' then
    return '/' .. name
  end
  return dir .. '/' .. name
end

local function find_by_id(list, id)
  for _, item in ipairs(list) do
    if item.id == id then
      return item
    end
  end
  return nil
end

-- Does this toggle apply to this writer? Public: render.lua gets it injected
-- to grey out what build would not emit (R6).
---@param toggle pd.Toggle
---@param writer string
---@return boolean
local function applies(toggle, writer)
  if toggle.applies_to == nil then
    return true
  end
  for _, w in ipairs(toggle.applies_to) do
    if w == writer then
      return true
    end
  end
  return false
end
M.applies = applies

---@param req pd.Request
---@param targets pd.Target[]
---@param toggles pd.Toggle[]
---@return pd.Command|nil
---@return string|nil err
function M.build(req, targets, toggles)
  if req.path:sub(1, 1) ~= '/' then
    return nil, ('the path must be absolute: %s'):format(req.path)
  end

  if req.mode ~= 'file' and req.mode ~= 'buffer' then
    return nil, ('unknown mode: %s'):format(tostring(req.mode))
  end

  local target = find_by_id(targets, req.target_id)
  if not target then
    return nil, ('unknown target: %s'):format(req.target_id)
  end

  if req.mode == 'buffer' and target.binary then
    return nil, ('%s is binary: it cannot be exported to a buffer'):format(target.id)
  end

  if target.writer == 'pdf' and type(req.pdf_engine) ~= 'string' then
    return nil, 'exporting to pdf needs pdf_engine'
  end

  local dir, name = split_path(req.path)
  if name == '' then
    return nil, ('the path has no file name: %s'):format(req.path)
  end
  local out_name = strip_ext(name) .. '.' .. target.ext
  if req.range then -- R17: next to the whole export, not over it
    out_name = req.section and ('%s.%s.%s'):format(strip_ext(name), req.section, target.ext) -- R18
      or ('%s.L%d-%d.%s'):format(strip_ext(name), req.range[1], req.range[2], target.ext)
  end
  local reader = req.readers[req.filetype]

  -- R19: another directory for the output; pandoc still runs in dir.
  local out_dir = dir
  if req.output_dir and req.mode == 'file' then
    if req.output_dir:sub(1, 1) ~= '/' then
      return nil, ('output_dir must be absolute: %s'):format(req.output_dir)
    end
    out_dir = req.output_dir:gsub('/+$', '')
    if out_dir == '' then
      out_dir = '/'
    end
  end

  if req.mode == 'file' and join(out_dir, out_name) == join(dir, name) then
    return nil, ('the output would overwrite the input: %s'):format(name)
  end

  for id in pairs(req.toggles) do
    if not find_by_id(toggles, id) then
      return nil, ('unknown toggle: %s'):format(id)
    end
  end

  -- A toggle counts if it is on in the state and applies to the writer.
  -- R15: what the defaults file already enables is not repeated.
  local provides = req.provides or {}
  local function is_on(toggle)
    return req.toggles[toggle.id] and not provides[toggle.id] and applies(toggle, target.writer)
  end

  local want_standalone = target.standalone == true -- R13
  for _, toggle in ipairs(toggles) do
    if is_on(toggle) and (toggle.flag == '--standalone' or toggle.needs_standalone) then
      want_standalone = true
    end
  end

  local cmd = { 'pandoc' }
  -- R14: first, so that everything after it adds to it or overrides it.
  if target.defaults then
    table.insert(cmd, '--defaults=' .. target.defaults)
  end
  if reader then
    table.insert(cmd, '--from=' .. reader)
  end
  table.insert(cmd, '--to=' .. target.writer)
  if want_standalone and not target.implicit_standalone then
    table.insert(cmd, '--standalone')
  end
  for _, toggle in ipairs(toggles) do
    if toggle.flag ~= '--standalone' and is_on(toggle) then
      table.insert(cmd, toggle.flag)
    end
  end
  if target.writer == 'pdf' then
    table.insert(cmd, '--pdf-engine=' .. req.pdf_engine)
  end

  local output = nil
  if req.mode == 'file' then
    output = join(out_dir, out_name)
    -- Next to the input, by its name, as always; elsewhere, the whole path.
    table.insert(cmd, '--output=' .. (req.output_dir and output or out_name))
  end
  -- R12
  if req.log then
    table.insert(cmd, '--log=' .. req.log)
  end
  if not req.range then -- R16: with a range pandoc reads stdin
    table.insert(cmd, '--')
    table.insert(cmd, name)
  end

  return { cmd = cmd, cwd = dir, output = output }
end

return M
