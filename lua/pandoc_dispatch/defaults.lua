-- defaults.lua — what the plugin needs to know about pandoc defaults files
-- (-d). PURE module: no vim, io, os or require. Reading the disk is the job
-- of init.lua; here there are only paths and text.
--
-- The plugin only READS defaults files: you write them. It cares about one
-- thing only: whether the profile already enables citeproc. With pandoc 3.7,
-- citeproc twice (profile + --citeproc) duplicates the bibliography; the
-- other toggles are booleans and repeating them changes nothing.
--
-- candidates(name, cwd, env) → string[]   paths to look in, in order
-- provides_citeproc(text)    → boolean    does the YAML enable citeproc?
--
-- Contract (every rule has at least one case in tests/unit/test_defaults.lua):
--
--   V1  A name without extension gets '.yaml' (as pandoc does).
--   V2  Absolute name → only that path.
--   V3  Otherwise: <cwd>/<name>, then <data>/defaults/<name> with
--       <data> = env.XDG_DATA_HOME/pandoc or, without it,
--       env.HOME/.local/share/pandoc; and last the legacy directory
--       env.HOME/.pandoc/defaults/<name>.
--   V4  provides_citeproc: true if there is, unindented and outside a
--       comment, 'citeproc: true', or if the top-level 'filters' key
--       includes citeproc: in flow style ('filters: [a, citeproc]') or in
--       block style ('- citeproc' or '- type: citeproc' on the next lines).
--       A line-by-line reading, not a YAML parser: anchors, unusual quoting
--       or nested keys with that name do not count.
--
-- No function modifies its arguments.

local M = {}

---@param name string
---@param cwd string
---@param env { XDG_DATA_HOME?: string, HOME?: string }
---@return string[]
function M.candidates(name, cwd, env)
  -- V1: like pandoc, a name without extension means <name>.yaml.
  if not name:match('%.ya?ml$') then
    name = name .. '.yaml'
  end
  -- V2
  if name:sub(1, 1) == '/' then
    return { name }
  end
  -- V3: pandoc's data directory (what 'pandoc --version' reports).
  local home = env.HOME or ''
  local data = env.XDG_DATA_HOME and (env.XDG_DATA_HOME .. '/pandoc')
    or (home .. '/.local/share/pandoc')
  return {
    cwd .. '/' .. name,
    data .. '/defaults/' .. name,
    home .. '/.pandoc/defaults/' .. name, -- the legacy directory
  }
end

---@param text string
---@return boolean
function M.provides_citeproc(text)
  local in_filters = false -- inside the block list of filters?
  for line in (text .. '\n'):gmatch('(.-)\n') do
    -- Drop the CR (CRLF) and '# …' comments (a '#' after a space).
    line = line:gsub('\r$', ''):gsub('^#.*', ''):gsub('%s+#.*$', '')

    if line:match('^citeproc:%s*true%s*$') then
      return true
    end

    local flow = line:match('^filters:%s*%[(.*)%]')
    if flow then -- filters: [a, citeproc]
      for item in flow:gmatch('[^,%s]+') do
        if item == 'citeproc' then
          return true
        end
      end
      in_filters = false
    elseif line:match('^filters:%s*$') then
      in_filters = true
    elseif in_filters then
      -- Items may be indented or not: look at them BEFORE deciding that an
      -- unindented line closes the key.
      local item = line:match('^%s*%-%s*(.-)%s*$')
      if item == 'citeproc' or (item and item:match('^type:%s*citeproc$')) then
        return true
      elseif not item and line:match('^%S') then
        in_filters = false -- another top-level key
      end
    end
  end
  return false
end

return M
