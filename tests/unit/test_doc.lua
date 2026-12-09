-- tests/unit/test_doc.lua — the documentation does not fall behind the code.
--
-- doc/pandoc-dispatch.txt (vimdoc, in English):
--
--   V1  :helptags accepts it without errors (nor duplicated tags).
--   V2  Required tags: pandoc-dispatch, :PandocDispatch, g:pandoc_dispatch,
--       PandocDispatchDone, <Plug>(…) of every mapping in plugin/, and the
--       sections pandoc-dispatch-{menu,config,targets,toggles,defaults,
--       quickfix,events,health,limitations}.
--   V3  Every key of config.defaults has its tag pandoc-dispatch-<key>.
--   V4  Every field of config.fields() appears, at the start of an indented
--       line, in the section of its schema (from the tag
--       *pandoc-dispatch-targets* or *pandoc-dispatch-toggles* to the
--       next line of '='): '    writer   …'.
--   V5  Every subcommand of M.subcommand_names() appears as
--       ':PandocDispatch <name>'.
--   V6  Every |link| exists: in the doc itself or in Neovim's help
--       ($VIMRUNTIME/doc/tags).
--   V7  No line is wider than 78 screen columns; the last one is the
--       modeline 'vim:tw=78:ts=8:ft=help:norl:'.
--
-- README.md (in English):
--
--   V8  The code block after '<!-- menu -->' is, line by line, what render
--       paints on the main screen with the default catalog: the
--       "screenshot" does not go stale.
--   V9  It points to :help pandoc-dispatch.

local suite = {}

local function read(t, rel)
  local f = io.open(t.root .. '/' .. rel, 'r')
  if not f then
    return nil
  end
  local s = f:read('*a')
  f:close()
  return s
end

local function doc(t)
  local s = read(t, 'doc/pandoc-dispatch.txt')
  t.ok(s, 'doc/pandoc-dispatch.txt is missing')
  return s or ''
end

-- The tags the doc defines: *like this*.
local function own_tags(text)
  local tags = {}
  for tag in text:gmatch('%*([^%s*|]+)%*') do
    tags[tag] = true
  end
  return tags
end

-- V1 ---------------------------------------------------------------------------
suite.test_01_helptags = function(t)
  local text = doc(t)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  vim.fn.writefile(vim.split(text, '\n'), dir .. '/pandoc-dispatch.txt')
  local ok, err = pcall(function()
    vim.cmd('helptags ' .. vim.fn.fnameescape(dir))
  end)
  local generated = vim.fn.filereadable(dir .. '/tags') == 1 and #vim.fn.readfile(dir .. '/tags') or 0
  vim.fn.delete(dir, 'rf')
  t.ok(ok, tostring(err))
  t.ok(generated > 0, 'helptags generated no tags')
end

-- V2 ---------------------------------------------------------------------------
suite.test_02_required_tags = function(t)
  local tags = own_tags(doc(t))
  local wanted = { 'pandoc-dispatch', ':PandocDispatch', 'g:pandoc_dispatch', 'PandocDispatchDone' }
  for _, s in ipairs({ 'menu', 'config', 'targets', 'toggles', 'defaults', 'quickfix', 'events', 'health', 'limitations' }) do
    wanted[#wanted + 1] = 'pandoc-dispatch-' .. s
  end
  for plug in (read(t, 'plugin/pandoc_dispatch.lua') or ''):gmatch("'(<Plug>%b())'") do
    wanted[#wanted + 1] = plug
  end
  t.ok(#wanted > 13, 'no <Plug> found in plugin/')
  local missing = vim.tbl_filter(function(tag) return not tags[tag] end, wanted)
  t.eq(missing, {}, 'missing tags')
end

-- V3 ---------------------------------------------------------------------------
suite.test_03_every_config_key = function(t)
  local tags = own_tags(doc(t))
  local keys = vim.tbl_keys(require('pandoc_dispatch.config').defaults)
  table.sort(keys)
  local missing = vim.tbl_filter(function(k) return not tags['pandoc-dispatch-' .. k] end, keys)
  t.eq(missing, {}, 'configuration keys without a tag')
end

-- V4 ---------------------------------------------------------------------------
suite.test_04_every_field = function(t)
  local text = doc(t)
  local fields = require('pandoc_dispatch.config').fields()
  for _, schema in ipairs({ 'targets', 'toggles' }) do
    local from = text:find('*pandoc-dispatch-' .. schema .. '*', 1, true)
    t.ok(from, 'missing section ' .. schema)
    local section = from and text:sub(from):match('^(.-)\n=====') or ''
    local missing = vim.tbl_filter(function(field)
      return not ('\n' .. section):find('\n%s+' .. vim.pesc(field) .. '%s')
    end, fields[schema])
    t.eq(missing, {}, 'fields of ' .. schema .. ' not documented')
  end
end

-- V5 ---------------------------------------------------------------------------
suite.test_05_every_subcommand = function(t)
  local text = doc(t)
  local missing = vim.tbl_filter(function(name)
    return not text:find(':PandocDispatch ' .. name, 1, true)
  end, require('pandoc_dispatch').subcommand_names())
  t.eq(missing, {}, 'subcommands not documented')
end

-- V6 ---------------------------------------------------------------------------
suite.test_06_links = function(t)
  local text = doc(t)
  local known = own_tags(text)
  for _, line in ipairs(vim.fn.readfile(vim.env.VIMRUNTIME .. '/doc/tags')) do
    known[line:match('^[^\t]+')] = true
  end
  local broken = {}
  for link in text:gmatch('|([^|%s]+)|') do
    if not known[link] then
      broken[#broken + 1] = link
    end
  end
  t.eq(broken, {}, 'links without a target')
end

-- V7 ---------------------------------------------------------------------------
suite.test_07_width_and_modeline = function(t)
  local lines = vim.split(doc(t), '\n', { plain = true })
  while lines[#lines] == '' do
    lines[#lines] = nil
  end
  local wide = {}
  for i, l in ipairs(lines) do
    if vim.fn.strdisplaywidth(l) > 78 then
      wide[#wide + 1] = i
    end
  end
  t.eq(wide, {}, 'lines wider than 78 columns')
  t.eq(lines[#lines], ' vim:tw=78:ts=8:ft=help:norl:')
end

-- V8 ---------------------------------------------------------------------------
suite.test_08_readme_real_menu = function(t)
  local readme = read(t, 'README.md') or ''
  local block = readme:match('<!%-%- menu %-%->%s*```[^\n]*\n(.-)\n```')
  t.ok(block, "missing the block after '<!-- menu -->'")
  local render = t.load_pure('pandoc_dispatch.render')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local argv = t.load_pure('pandoc_dispatch.argv')
  local lines = render.render({ screen = 'root', toggles = {} }, catalog, argv.applies).lines
  t.eq(vim.split(block or '', '\n', { plain = true }), lines)
end

-- V9 ---------------------------------------------------------------------------
suite.test_09_readme_points_to_the_help = function(t)
  t.ok((read(t, 'README.md') or ''):find(':help pandoc-dispatch', 1, true), 'the README does not point to the help')
end

return suite
