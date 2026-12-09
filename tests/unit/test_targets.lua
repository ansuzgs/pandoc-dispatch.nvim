-- tests/unit/test_targets.lua
--
-- Tests on the DATA of the catalog (lua/pandoc_dispatch/targets.lua).
-- They test no logic: they check invariants that, if broken, would cause
-- silent failures later (a toggle that never shows up, a key that clashes
-- with the menu's, an export that overwrites its input…).

local MOD = 'pandoc_dispatch.targets'

-- Keys the menu uses for itself (phase 4): no item may use them.
local RESERVED_KEYS = { q = true, ['?'] = true, ['.'] = true, ['-'] = true, x = true } -- x: 7.3

-- Common INPUT file extensions: if a target writes with one of them,
-- exporting a file of that type would overwrite it (checked with
-- pandoc 3.7: ejemplo.md → --output=ejemplo.md wipes the front matter).
local INPUT_EXTS = { md = true, markdown = true, org = true, rst = true, tex = true }

local TOGGLE_FIELDS = { id = 'string', key = 'string', label = 'string', flag = 'string' }
local TARGET_FIELDS = {
  id = 'string', key = 'string', label = 'string', writer = 'string', ext = 'string',
  binary = 'boolean', implicit_standalone = 'boolean',
}

-- Checks that list[i][field] is not repeated. `what` is for the message.
local function assert_unique(t, list, field, what)
  local seen = {}
  for i, item in ipairs(list) do
    local value = item[field]
    t.ok(not seen[value], ('%s: repeated %s "%s" (items %s and %d)'):format(
      what, field, tostring(value), tostring(seen[value]), i))
    seen[value] = i
  end
end

-- Checks that each required field exists and has the expected type.
-- type() == 'boolean' matters: binary = 'no' is true in Lua.
local function assert_fields(t, list, fields, what)
  for i, item in ipairs(list) do
    for field, expected in pairs(fields) do
      t.eq(type(item[field]), expected, ('%s[%d] (%s): campo %s'):format(
        what, i, tostring(item.id), field))
    end
  end
end

return {
  test_target_ids_are_unique = function(t)
    local cat = t.load_pure('pandoc_dispatch.targets')
    local vistos = {}
    for _, target in ipairs(cat.targets) do
      t.ok(not vistos[target.id], 'id repetido: ' .. target.id)
      vistos[target.id] = true
    end
  end,

  -- Uniqueness ---------------------------------------------------------------

  test_toggle_ids_are_unique = function(t)
    assert_unique(t, t.load_pure(MOD).toggles, 'id', 'toggles')
  end,

  test_keys_are_unique_in_each_list = function(t)
    local cat = t.load_pure(MOD)
    -- Separately: toggles come after '-', so a key may repeat across lists
    -- (toggle 's' and, some day, target 's').
    assert_unique(t, cat.toggles, 'key', 'toggles')
    assert_unique(t, cat.targets, 'key', 'targets')
  end,

  -- Format -------------------------------------------------------------------

  test_keys_are_one_unreserved_lowercase_letter = function(t)
    local cat = t.load_pure(MOD)
    for _, list in ipairs({ cat.toggles, cat.targets }) do
      for _, item in ipairs(list) do
        t.ok(item.key:match('^%l$'), ('%s: key "%s" is not a lowercase letter'):format(item.id, item.key))
        t.ok(not RESERVED_KEYS[item.key], ('%s: key "%s" is reserved by the menu'):format(item.id, item.key))
      end
    end
  end,

  test_flags_look_like_long_options = function(t)
    -- Catches '-toc', 'toc' or '--toc ' (with a space): pandoc would reject them
    -- or, worse, take them as a file name.
    for _, toggle in ipairs(t.load_pure(MOD).toggles) do
      t.ok(toggle.flag:match('^%-%-%l[%l%-]*$'), ('%s: flag mal formado "%s"'):format(toggle.id, toggle.flag))
    end
  end,

  -- Fields and types ---------------------------------------------------------

  test_required_fields_of_toggles = function(t)
    assert_fields(t, t.load_pure(MOD).toggles, TOGGLE_FIELDS, 'toggles')
  end,

  test_required_fields_of_targets = function(t)
    assert_fields(t, t.load_pure(MOD).targets, TARGET_FIELDS, 'targets')
  end,

  test_optional_fields_have_the_right_type = function(t)
    for _, toggle in ipairs(t.load_pure(MOD).toggles) do
      if toggle.applies_to ~= nil then
        t.eq(type(toggle.applies_to), 'table', toggle.id .. '.applies_to')
        t.ok(#toggle.applies_to > 0, toggle.id .. '.applies_to empty: better leave it out (= all)')
        for _, writer in ipairs(toggle.applies_to) do
          t.eq(type(writer), 'string', toggle.id .. '.applies_to')
        end
      end
      if toggle.needs_standalone ~= nil then
        -- The convention is to leave it out, not to write false.
        t.eq(toggle.needs_standalone, true, toggle.id .. '.needs_standalone')
      end
    end
    for _, target in ipairs(t.load_pure(MOD).targets) do
      if target.standalone ~= nil then
        t.eq(target.standalone, true, target.id .. '.standalone (leave it out, do not write false)')
      end
    end
  end,

  -- Consistency between lists ------------------------------------------------

  test_applies_to_uses_existing_writers = function(t)
    -- Catches typos like 'htlm' or using a target id ('md') instead of its
    -- writer ('gfm'): the toggle would simply never show up.
    local cat = t.load_pure(MOD)
    local writers = {}
    for _, target in ipairs(cat.targets) do
      writers[target.writer] = true
    end
    for _, toggle in ipairs(cat.toggles) do
      for _, writer in ipairs(toggle.applies_to or {}) do
        t.ok(writers[writer], ('%s.applies_to: unknown writer "%s"'):format(toggle.id, writer))
      end
    end
  end,

  test_no_output_extension_is_an_input_one = function(t)
    for _, target in ipairs(t.load_pure(MOD).targets) do
      t.ok(not INPUT_EXTS[target.ext], ('%s: ext "%s" would overwrite input files'):format(
        target.id, target.ext))
    end
  end,

  -- Order contracts ----------------------------------------------------------

  test_order_of_toggles = function(t)
    -- The order of the array is the menu's and the order of flags in argv.
    -- Changing it changes the argv expected by test_argv.lua: do it on purpose.
    local ids = {}
    for _, toggle in ipairs(t.load_pure(MOD).toggles) do
      table.insert(ids, toggle.id)
    end
    t.eq(ids, { 'standalone', 'toc', 'number_sections', 'citeproc', 'embed_resources' })
  end,

  test_embed_resources = function(t)
    -- HTML only: the others embed images when they are built, or (gfm,
    -- latex) have nowhere to put them. Needs --standalone.
    local toggle
    for _, tg in ipairs(t.load_pure(MOD).toggles) do
      if tg.id == 'embed_resources' then
        toggle = tg
      end
    end
    t.eq(toggle, {
      id = 'embed_resources', key = 'e', label = 'Embed images and CSS',
      flag = '--embed-resources', needs_standalone = true, applies_to = { 'html' },
    })
  end,

  test_order_of_targets = function(t)
    local ids = {}
    for _, target in ipairs(t.load_pure(MOD).targets) do
      table.insert(ids, target.id)
    end
    t.eq(ids, { 'html', 'pdf', 'docx', 'md', 'latex' })
  end,

  -- 6.2: the target to debug LaTeX errors.
  test_latex_target = function(t)
    local latex
    for _, target in ipairs(t.load_pure(MOD).targets) do
      if target.id == 'latex' then
        latex = target
      end
    end
    t.eq(latex, {
      id = 'latex', key = 'l', label = 'LaTeX (.tex)', writer = 'latex', ext = 'latex.tex',
      binary = false, implicit_standalone = false, standalone = true,
    })
  end,
}
