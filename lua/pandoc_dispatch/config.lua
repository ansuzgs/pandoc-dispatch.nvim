-- config.lua — the user's configuration (vim.g.pandoc_dispatch) merged with
-- the defaults and validated. No setup(): the variable is enough.
--
--   vim.g.pandoc_dispatch = {
--     cmd = 'pandoc', pdf_engine = 'xelatex', timeout = 120000, open = true,
--     readers = { quarto = 'markdown', org = false },   -- add / remove
--     targets = {
--       html = { key = 'w' },                          -- change fields
--       epub = { key = 'e', label = 'EPUB', writer = 'epub3', ext = 'epub',
--                binary = true, implicit_standalone = true },  -- new
--       docx = false,                                  -- remove
--     },
--     toggles = { citeproc = { key = 'b' } },          -- same rules
--   }
--
-- M.defaults            default values (cmd, pdf_engine, timeout, open,
--                       and readers/targets/toggles from targets.lua).
-- M.resolve(user) → pd.Config | nil, err
-- M.get()         → M.resolve(vim.g.pandoc_dispatch)
-- M.lint(user)    → { { level = 'ok'|'warn'|'error', msg }, … } for :checkhealth
--
-- Contract (every rule has at least one case in tests/unit/test_config.lua):
--
--   C1  resolve(nil) = a COPY of defaults: modifying the result does not
--       change defaults. resolve does not modify the user's table.
--   C2  cmd, pdf_engine (string), timeout (number), open and diagnostics
--       (boolean; diagnostics since v0.2, default true, Q4 in test_init):
--       the user's value replaces the default.
--   C3  readers: merged key by key; a false value removes the entry.
--   C4  targets and toggles are configured as maps id → table | false:
--       - existing id: only the given fields change; it keeps its place;
--       - new id: added AT THE END; several new ones, sorted by id;
--       - false: removed.
--       The result is an array (the order of the menu) and each entry has
--       an id field = the key of the map.
--   C5  Validation: each field of a target or toggle of the result must
--       have its type (key: a single character; label, writer, ext,
--       flag: string; binary, implicit_standalone, needs_standalone:
--       boolean; applies_to: list of strings; the last two, optional).
--       An incomplete new target is an error.
--   C6  An error returns nil, err; err names the path of the field:
--       'targets.epub.writer', 'readers.quarto', 'timeout'… If
--       vim.g.pandoc_dispatch is not a table, the path is 'pandoc_dispatch'.
--   C7  Unknown keys (typos): ignored here; :checkhealth reports them
--       (5.3).
--   C8  A target may have defaults (string, optional): the name or the
--       path of a pandoc defaults file (7.1).
--   C9  (8.1) fields() → { targets = {…}, toggles = {…} }: the field names
--       each schema accepts, sorted. A new table every time.
--       Used by the documentation test.
--   C10 (v0.2) A target may have viewer (optional): a non-empty list of
--       strings, the command that opens its result (P1–P6 in test_init).
--       Otherwise the error names 'targets.<id>.viewer'.
--   C11 (v0.6) output_dir (optional): a non-empty string, kept as given
--       (relative, absolute or with '~'; the shell resolves it, OD1).
--       Otherwise the error names 'output_dir'. No default.
--
-- lint(user): what :checkhealth says about the configuration. Does not modify user.
--
--   L1  If resolve(user) fails: only { level = 'error', msg = err }.
--   L2  Unknown top-level key → warn
--       '<key>: unknown key (valid: cmd, open, …)'.
--   L3  Unknown field in a target or toggle of the user → warn
--       'targets.<id>.<field>: unknown field'. (id is valid: ignored.)
--   L4  Two targets with the same key → error
--       'targets.<id1>, targets.<id2>: the same key '<k>'' (ids in order).
--   L5  Same with two toggles ('toggles.<id1>, toggles.<id2>: …').
--   L6  Target with a key reserved by the menu (q - . ? x) → error
--       'targets.<id>: the key '<k>' is reserved by the menu'.
--   L7  Toggle with the key q → error, the same message with toggles.
--       ('-', '.' and '?' mean nothing on the toggles screen, and targets
--       and toggles may share a key: they are on different screens.)
--   L8  None of the above → { { level = 'ok', msg = 'valid configuration' } }.
--   L9  (v0.2) A target whose viewer has no '{output}' in any element →
--       warn 'targets.<id>.viewer: no {output}, the viewer will not know
--       what to open'. A warn, like L2 and L3: the export still runs.
--   Entries are sorted by msg (which starts with the path): the order of
--   pairs must not reach :checkhealth.

local M = {}

local catalog = require('pandoc_dispatch.targets')

-- Copies: targets.lua is read-only for the whole plugin.
M.defaults = {
  cmd = 'pandoc',
  pdf_engine = 'xelatex',
  timeout = 120000, -- ms
  open = true, -- open the result if M.run gets no mode
  diagnostics = true, -- positioned errors and warnings also as vim.diagnostic
  readers = vim.deepcopy(catalog.readers),
  targets = vim.deepcopy(catalog.targets),
  toggles = vim.deepcopy(catalog.toggles),
}

-- Validators for vim.validate: a Lua type or a function.
local function is_key(v)
  return type(v) == 'string' and vim.fn.strchars(v) == 1 -- characters, not bytes: 'ñ' is fine
end

local function is_string_list(v)
  if type(v) ~= 'table' or not vim.islist(v) then
    return false
  end
  for _, item in ipairs(v) do
    if type(item) ~= 'string' then
      return false
    end
  end
  return true
end

-- C10: a command needs at least the program.
local function is_viewer(v)
  return is_string_list(v) and #v > 0
end

-- C11: '' would be the document's directory without saying so.
local function is_dir(v)
  return type(v) == 'string' and v ~= ''
end

-- field → { validator, optional, description for the message }
local SCALARS = {
  output_dir = { is_dir, true, 'a non-empty string' }, -- C11
  cmd = { 'string' },
  pdf_engine = { 'string' },
  timeout = { 'number' },
  open = { 'boolean' },
  diagnostics = { 'boolean' },
}

local TARGET = {
  key = { is_key, false, 'a single character' },
  label = { 'string' },
  writer = { 'string' },
  ext = { 'string' },
  binary = { 'boolean' },
  implicit_standalone = { 'boolean' },
  standalone = { 'boolean', true },
  defaults = { 'string', true }, -- C8
  viewer = { is_viewer, true, 'a non-empty list of strings' }, -- C10
}

local TOGGLE = {
  key = { is_key, false, 'a single character' },
  label = { 'string' },
  flag = { 'string' },
  needs_standalone = { 'boolean', true },
  applies_to = { is_string_list, true, 'a list of writers' },
}

-- vim.validate throws an error that already starts with the name (the path):
-- 'targets.html.key: expected a single character, got ab'. We turn it into
-- false, err (C6).
local function check(path, value, spec)
  local ok, err = pcall(vim.validate, path, value, spec[1], spec[2], spec[3])
  return ok, not ok and err or nil
end

local function table_or_nil(path, value)
  return check(path, value, { 'table', true })
end

-- C4: base (array with id) + user (map id → table | false) → new array.
local function merge_by_id(base, user, path, schema)
  local ok, err = table_or_nil(path, user)
  if not ok then
    return nil, err
  end
  user = user or {}

  local out, known = {}, {}
  for _, item in ipairs(base) do
    known[item.id] = true
    local change = user[item.id]
    if change == nil then
      out[#out + 1] = vim.deepcopy(item)
    elseif change ~= false then
      ok, err = check(path .. '.' .. item.id, change, { 'table', false, 'a table or false' })
      if not ok then
        return nil, err
      end
      -- The last table wins: the user's fields override the default ones.
      out[#out + 1] = vim.tbl_extend('force', vim.deepcopy(item), vim.deepcopy(change), { id = item.id })
    end
  end

  -- New ones: at the end, sorted by id (pairs has no order).
  local new = {}
  for id, change in pairs(user) do
    if not known[id] and change ~= false then
      ok, err = check(path .. '.' .. id, change, { 'table', false, 'a table or false' })
      if not ok then
        return nil, err
      end
      new[#new + 1] = id
    end
  end
  table.sort(new)
  for _, id in ipairs(new) do
    out[#out + 1] = vim.tbl_extend('force', vim.deepcopy(user[id]), { id = id })
  end

  -- C5: the RESULT of the merge is validated: { key = 'w' } on html is
  -- valid; a new target without writer is not.
  for _, item in ipairs(out) do
    local prefix = path .. '.' .. item.id .. '.'
    for field, spec in pairs(schema) do
      ok, err = check(prefix .. field, item[field], spec)
      if not ok then
        return nil, err
      end
    end
  end
  return out
end

---@param user table|nil
---@return pd.Config|nil
---@return string|nil err
function M.resolve(user)
  local ok, err = table_or_nil('pandoc_dispatch', user)
  if not ok then
    return nil, err
  end
  user = user or {}
  local cfg = vim.deepcopy(M.defaults) -- C1: defaults is never returned

  -- C2
  for key, spec in pairs(SCALARS) do
    if user[key] ~= nil then
      ok, err = check(key, user[key], spec)
      if not ok then
        return nil, err
      end
      cfg[key] = user[key]
    end
  end

  -- C3
  ok, err = table_or_nil('readers', user.readers)
  if not ok then
    return nil, err
  end
  for filetype, reader in pairs(user.readers or {}) do
    if reader == false then
      cfg.readers[filetype] = nil
    else
      ok, err = check('readers.' .. filetype, reader, { 'string', false, 'string o false' })
      if not ok then
        return nil, err
      end
      cfg.readers[filetype] = reader
    end
  end

  -- C4, C5
  cfg.targets, err = merge_by_id(M.defaults.targets, user.targets, 'targets', TARGET)
  if not cfg.targets then
    return nil, err
  end
  cfg.toggles, err = merge_by_id(M.defaults.toggles, user.toggles, 'toggles', TOGGLE)
  if not cfg.toggles then
    return nil, err
  end
  return cfg
end

-- Keys the menu already uses on each screen, before looking at the catalog
-- (fsm.step): in root, q - . ? x (and <Esc>, <BS>, which are not one character);
-- in toggles only q. The f, o and b modes only exist inside a group.
local RESERVED = {
  targets = { q = true, ['-'] = true, ['.'] = true, ['?'] = true, x = true },
  toggles = { q = true },
}

local SCHEMAS = { targets = TARGET, toggles = TOGGLE }

-- Valid top-level keys, sorted for the message of L2.
local KNOWN = { readers = true, targets = true, toggles = true }
for key in pairs(SCALARS) do
  KNOWN[key] = true
end
local KNOWN_LIST = vim.tbl_keys(KNOWN)
table.sort(KNOWN_LIST)

---@param user table|nil
---@return { level: string, msg: string }[]
function M.lint(user)
  local cfg, err = M.resolve(user)
  if not cfg then
    return { { level = 'error', msg = err } } -- L1: without cfg there is nothing more to look at
  end
  user = user or {}

  local out = {}
  local function add(level, fmt, ...)
    out[#out + 1] = { level = level, msg = fmt:format(...) }
  end

  -- L2: what the user WROTE.
  for key in pairs(user) do
    if not KNOWN[key] then
      add('warn', '%s: unknown key (valid: %s)', key, table.concat(KNOWN_LIST, ', '))
    end
  end

  for name, schema in pairs(SCHEMAS) do
    -- L3: also the user's; an odd field in the catalog is not their fault.
    for id, entry in pairs(user[name] or {}) do
      if type(entry) == 'table' then
        for field in pairs(entry) do
          if not schema[field] and field ~= 'id' then
            add('warn', '%s.%s.%s: unknown field', name, id, field)
          end
        end
      end
    end

    -- L4–L7: the RESULT. A collision may be between a target of the
    -- user and a default one.
    local by_key = {}
    for _, item in ipairs(cfg[name]) do
      by_key[item.key] = by_key[item.key] or {}
      table.insert(by_key[item.key], name .. '.' .. item.id)
      if RESERVED[name][item.key] then
        add('error', "%s.%s: the key '%s' is reserved by the menu", name, item.id, item.key)
      end
    end
    for key, paths in pairs(by_key) do
      if #paths > 1 then
        table.sort(paths)
        add('error', "%s: the same key '%s'", table.concat(paths, ', '), key)
      end
    end
  end

  -- L9: a viewer that would not know what to open.
  for _, tg in ipairs(cfg.targets) do
    local has_output = false
    for _, arg in ipairs(tg.viewer or {}) do
      has_output = has_output or arg:find('{output}', 1, true) ~= nil
    end
    if tg.viewer and not has_output then
      add('warn', 'targets.%s.viewer: no {output}, the viewer will not know what to open', tg.id)
    end
  end

  if #out == 0 then
    return { { level = 'ok', msg = 'valid configuration' } } -- L8
  end
  -- The pairs above have no order: :checkhealth must have one.
  table.sort(out, function(a, b)
    return a.msg < b.msg
  end)
  return out
end

-- Called on every action: changing vim.g works at once, without a restart.
-- vim.g returns a copy, so resolve never touches the user's variable.
---@return pd.Config|nil
---@return string|nil err
function M.get()
  return M.resolve(vim.g.pandoc_dispatch)
end

---@return { targets: string[], toggles: string[] }
function M.fields()
  -- C9: from the same schemas that validate, so the docs cannot fall behind.
  local out = {}
  for name, schema in pairs({ targets = TARGET, toggles = TOGGLE }) do
    out[name] = vim.tbl_keys(schema)
    table.sort(out[name])
  end
  return out
end

return M
