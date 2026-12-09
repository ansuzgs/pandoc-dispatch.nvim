-- tests/unit/test_fsm.lua — specification of the menu state machine
--
-- Each case is a SEQUENCE of keys from the initial state and what is
-- expected at the end: screen, target, toggles and the last action.
-- Rules F1–F16 are in the header of lua/pandoc_dispatch/fsm.lua.

local function load(t)
  return t.load_pure('pandoc_dispatch.fsm'), t.load_pure('pandoc_dispatch.targets')
end

-- Plays keys from initial(toggles) and returns the final state and the last action.
local function play(fsm, catalog, keys, toggles)
  local state = fsm.initial(toggles)
  local action = { kind = 'none' }
  for _, key in ipairs(keys) do
    state, action = fsm.step(state, key, catalog)
  end
  return state, action
end

local CASES = {
  -- Toggles (F3, F12) -----------------------------------------------------------
  {
    name = '01_minus_opens_the_toggles',
    keys = { '-' },
    state = { screen = 'toggles', toggles = {} },
    action = { kind = 'none' },
  },
  {
    -- The roadmap's case: {'-', 't'} turns toc on and goes back to root.
    name = '02_minus_t_turns_toc_on',
    keys = { '-', 't' },
    state = { screen = 'root', toggles = { toc = true } },
    action = { kind = 'none' },
  },
  {
    name = '03_twice_turns_it_off_with_false',
    keys = { '-', 't', '-', 't' },
    state = { screen = 'root', toggles = { toc = false } },
    action = { kind = 'none' },
  },
  {
    name = '04_several_toggles',
    keys = { '-', 't', '-', 'n' },
    state = { screen = 'root', toggles = { toc = true, number_sections = true } },
    action = { kind = 'none' },
  },
  {
    name = '05_kept_when_entering_and_leaving_a_group',
    keys = { '-', 'c', 'h', '<BS>' },
    state = { screen = 'root', toggles = { citeproc = true } },
    action = { kind = 'none' },
  },

  -- Targets and modes (F4, F5) -------------------------------------------------
  {
    name = '06_h_opens_the_html_group',
    keys = { 'h' },
    state = { screen = 'group', target = 'html', toggles = {} },
    action = { kind = 'none' },
  },
  {
    -- The roadmap's "done when": -t and then h o.
    name = '07_minus_t_h_o_exports_and_opens_with_toc',
    keys = { '-', 't', 'h', 'o' },
    state = { screen = 'closed', toggles = { toc = true } },
    action = { kind = 'run', target = 'html', mode = 'open', toggles = { toc = true } },
  },
  {
    name = '08_p_f_exports_to_file',
    keys = { 'p', 'f' },
    state = { screen = 'closed', toggles = {} },
    action = { kind = 'run', target = 'pdf', mode = 'file', toggles = {} },
  },
  {
    name = '09_m_b_exports_to_buffer',
    keys = { 'm', 'b' },
    state = { screen = 'closed', toggles = {} },
    action = { kind = 'run', target = 'md', mode = 'buffer', toggles = {} },
  },
  {
    -- F6: pdf is binary; the key is rejected but the menu stays open.
    name = '10_pdf_to_buffer_warns_and_stays_in_the_group',
    keys = { 'p', 'b' },
    state = { screen = 'group', target = 'pdf', toggles = {} },
    action = { kind = 'warn', msg_has = 'binary' },
  },

  -- Special keys (F7, F8, F9) ---------------------------------------------------
  { name = '11_q_closes_at_root', keys = { 'q' }, state = { screen = 'closed', toggles = {} }, action = { kind = 'close' } },
  {
    name = '12_esc_closes_in_a_group',
    keys = { 'h', '<Esc>' },
    state = { screen = 'closed', toggles = {} },
    action = { kind = 'close' },
  },
  {
    name = '13_q_closes_in_toggles',
    keys = { '-', 'q' },
    state = { screen = 'closed', toggles = {} },
    action = { kind = 'close' },
  },
  {
    name = '14_bs_in_toggles_goes_back_changing_nothing',
    keys = { '-', '<BS>' },
    state = { screen = 'root', toggles = {} },
    action = { kind = 'none' },
  },
  { name = '15_bs_at_root_does_nothing', keys = { '<BS>' }, state = { screen = 'root', toggles = {} }, action = { kind = 'none' } },
  { name = '16_dot_repeats', keys = { '.' }, state = { screen = 'closed', toggles = {} }, action = { kind = 'repeat' } },
  -- 7.4: help is a menu screen, no longer an action.
  { name = '17_question_mark_help', keys = { '?' }, state = { screen = 'help', toggles = {} }, action = { kind = 'none' } },

  -- Keys without a transition (F10) ---------------------------------------------
  {
    name = '18_unknown_key_at_root',
    keys = { 'z' },
    state = { screen = 'root', toggles = {} },
    action = { kind = 'warn', msg_has = 'z' },
  },
  {
    -- 't' is a toggle, but only after '-': at root it means nothing.
    name = '19_toggle_without_minus_is_unknown',
    keys = { 't' },
    state = { screen = 'root', toggles = {} },
    action = { kind = 'warn', msg_has = 't' },
  },
  {
    -- Nor does a target after '-': it keeps waiting for a toggle.
    name = '20_target_after_minus_is_unknown',
    keys = { '-', 'h' },
    state = { screen = 'toggles', toggles = {} },
    action = { kind = 'warn', msg_has = 'h' },
  },
  {
    name = '21_unknown_mode_in_a_group',
    keys = { 'h', 'x' },
    state = { screen = 'group', target = 'html', toggles = {} },
    action = { kind = 'warn', msg_has = 'x' },
  },

  -- Closed (F13) -----------------------------------------------------------------
  {
    name = '22_after_closing_nothing_responds',
    keys = { 'q', 'h', 'o' },
    state = { screen = 'closed', toggles = {} },
    action = { kind = 'none' },
  },

  -- Initial state with toggles (F1) ---------------------------------------------
  {
    -- The UI remembers the toggles between openings (phase 5).
    name = '23_initial_with_previous_toggles',
    initial = { toc = true },
    keys = { 'h', 'f' },
    state = { screen = 'closed', toggles = { toc = true } },
    action = { kind = 'run', target = 'html', mode = 'file', toggles = { toc = true } },
  },

  -- F16 (7.4) ------------------------------------------------------------------------
  { name = '31_help_question_mark_goes_back', keys = { '?', '?' }, state = { screen = 'root', toggles = {} }, action = { kind = 'none' } },
  { name = '32_help_bs_goes_back', keys = { '?', '<BS>' }, state = { screen = 'root', toggles = {} }, action = { kind = 'none' } },
  { name = '33_help_q_closes', keys = { '?', 'q' }, state = { screen = 'closed', toggles = {} }, action = { kind = 'close' } },
  { name = '34_help_esc_closes', keys = { '?', '<Esc>' }, state = { screen = 'closed', toggles = {} }, action = { kind = 'close' } },
  {
    name = '35_help_other_key_warns',
    keys = { '?', 'h' },
    state = { screen = 'help', toggles = {} },
    action = { kind = 'warn', msg_has = 'h' },
  },
  {
    name = '36_help_keeps_the_toggles',
    initial = { toc = true },
    keys = { '?', '<BS>', 'h', 'f' },
    state = { screen = 'closed', toggles = { toc = true } },
    action = { kind = 'run', target = 'html', mode = 'file', toggles = { toc = true } },
  },
}

local function check_action(t, got, expected)
  if expected.msg_has then
    t.eq(got.kind, expected.kind, 'action kind')
    t.ok(type(got.msg) == 'string' and got.msg:find(expected.msg_has, 1, true),
      ('the warning should mention "%s"; it was: %s'):format(expected.msg_has, tostring(got.msg)))
  else
    t.eq(got, expected, 'action')
  end
end

local suite = {}

for _, c in ipairs(CASES) do
  suite['test_' .. c.name] = function(t)
    local fsm, catalog = load(t)
    local state, action = play(fsm, catalog, c.keys, c.initial)
    t.eq(state, c.state, 'estado final')
    check_action(t, action, c.action)
  end
end

-- F2 ---------------------------------------------------------------------------
suite.test_24_step_does_not_modify_its_arguments = function(t)
  local fsm, catalog = load(t)
  local state = { screen = 'toggles', toggles = { toc = true } }
  local before = vim.deepcopy({ state = state, catalog = catalog })

  local new_state = fsm.step(state, 'n', catalog)

  t.eq({ state = state, catalog = catalog }, before, 'step modified its arguments')
  t.ok(new_state ~= state, 'step must return a new table')
  t.ok(new_state.toggles ~= state.toggles, 'the toggles of the new state must be another table')
end

-- F1 ---------------------------------------------------------------------------
suite.test_25_initial_copies_the_toggles = function(t)
  local fsm = load(t)
  local mine = { toc = true }
  local state = fsm.initial(mine)
  state.toggles.citeproc = true
  t.eq(mine, { toc = true }, 'initial must copy, not share, the table of the caller')
end

-- F5 ---------------------------------------------------------------------------
suite.test_26_run_carries_a_copy_of_the_toggles = function(t)
  local fsm, catalog = load(t)
  local state = fsm.step(fsm.initial({ toc = true }), 'h', catalog)
  local new_state, action = fsm.step(state, 'f', catalog)
  action.toggles.citeproc = true
  t.eq(new_state.toggles, { toc = true }, 'touching action.toggles must not change the state')
end

-- F11 --------------------------------------------------------------------------
suite.test_27_keys_of_the_injected_catalog = function(t)
  local fsm = load(t)
  local catalog = {
    targets = { { id = 'epub', key = 'e', label = 'EPUB', writer = 'epub', ext = 'epub', binary = true, implicit_standalone = true } },
    toggles = { { id = 'toc', key = 'x', label = 'TOC', flag = '--toc' } },
  }
  local state, action = play(fsm, catalog, { '-', 'x', 'e', 'o' })
  t.eq(state, { screen = 'closed', toggles = { toc = true } })
  t.eq(action, { kind = 'run', target = 'epub', mode = 'open', toggles = { toc = true } })

  local _, unknown = play(fsm, catalog, { 'h' }) -- 'h' is not in THIS catalog
  t.eq(unknown.kind, 'warn', 'h does not exist in the injected catalog')
end

-- F14 --------------------------------------------------------------------------
suite.test_28_keys_lists_every_key = function(t)
  local fsm, catalog = load(t)
  t.eq(fsm.keys(catalog), {
    '-', '.', '<BS>', '<Esc>', '?',
    'b', 'c', 'd', 'e', 'f', 'h', 'l', 'm', 'n', 'o', 'p', 'q', 's', 't', 'x',
  })
end

-- F15 (7.3) --------------------------------------------------------------------------
suite.test_29_x_other_format = function(t)
  local fsm, catalog = load(t)
  local s0 = fsm.initial({ toc = true })
  local s1, action = fsm.step(s0, 'x', catalog)
  t.eq(s1, { screen = 'closed', toggles = { toc = true } })
  t.eq(action, { kind = 'other', toggles = { toc = true } })
  t.ok(action.toggles ~= s0.toggles and action.toggles ~= s1.toggles, 'its own copy')
end

suite.test_30_x_only_at_root = function(t)
  local fsm, catalog = load(t)
  for _, keys in ipairs({ { '-', 'x' }, { 'h', 'x' } }) do
    local state, action = play(fsm, catalog, keys)
    t.ok(state.screen ~= 'closed' and action.kind == 'warn', vim.inspect({ keys, state, action }))
  end
end

return suite
