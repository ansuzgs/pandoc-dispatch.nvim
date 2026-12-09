-- ui.lua — the floating menu. Shell: it joins fsm (what each key does) and
-- render (what is shown) with a real window. It knows nothing about pandoc:
-- the actions that are not its own (run, repeat, other) go to whoever
-- opened the menu.
--
-- open(opts) → menu
--   opts = {
--     catalog   = { targets, toggles },        -- targets.lua
--     applies   = function(toggle, writer, target), -- for render (R8)
--     toggles   = { [id] = boolean } | nil,    -- initial toggles
--     on_action = function(action),            -- run / repeat / other
--   }
--   menu = { buf, win, state = function() → pd.MenuState, close = function() }
--
-- Contract (every rule has at least one case in tests/unit/test_ui.lua):
--
--   U1  Scratch buffer (nvim_create_buf(false, true)), bufhidden = 'wipe',
--       modifiable = false.
--   U2  Floating window: relative = 'editor', centred, style = 'minimal',
--       border = 'rounded' (explicit: otherwise 'winborder' decides), title
--       ' pandoc ' and footer ' q quit · ? help '. It takes the focus.
--   U3  Height = number of lines. Width = the widest line ON SCREEN
--       (vim.fn.strdisplaywidth) + 2.
--   U4  Paints the lines of render and one extmark per highlight, in the
--       'pandoc_dispatch' namespace. Clears the namespace before repainting.
--   U5  One local keymap (nowait) per key of fsm.keys(catalog). Each key:
--       fsm.step → keeps the state → runs the action.
--   U6  Actions. Whether the menu closes is decided by the FSM (screen):
--         warn            → vim.notify(msg, WARN)
--         screen 'closed' → CLOSES FIRST and then on_action(action) if it is
--                           run, repeat or other (7.3), so that the current buffer
--                           is the document (close does not call on_action)
--         otherwise       → repaints (help is a screen, 7.4)
--   U7  WinLeave of the menu → it closes, without on_action.
--   U8  close() is idempotent. Opening with a menu open closes the old one.
--   U9  Defines PandocDispatchTitle/Key/On/Inapt with default = true (linked
--       to Title, Special, DiagnosticOk and Comment): if the user already
--       defined them, they are kept.
--   U10 (v0.2) opts.title replaces the title of U2 (default ' pandoc ').

local M = {}

local fsm = require('pandoc_dispatch.fsm')
local render = require('pandoc_dispatch.render')

-- Always returns the same id for the same name: asking once is enough.
local NS = vim.api.nvim_create_namespace('pandoc_dispatch')

-- U9
local LINKS = {
  PandocDispatchTitle = 'Title',
  PandocDispatchKey = 'Special',
  PandocDispatchOn = 'DiagnosticOk',
  PandocDispatchInapt = 'Comment',
}

-- Actions that are not the UI's: they go to whoever opened the menu.
local FORWARD = { run = true, ['repeat'] = true, other = true } -- other: 7.3

-- The open menu, if there is one (U8).
---@type pd.Menu?
local current

local function define_highlights()
  for name, link in pairs(LINKS) do
    vim.api.nvim_set_hl(0, name, { link = link, default = true })
  end
end

-- U3: size in screen cells, not in bytes.
local function size(lines)
  local width = 0
  for _, line in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(line))
  end
  return width + 2, #lines
end

---@param opts pd.MenuOpts
---@return pd.Menu
function M.open(opts)
  define_highlights()
  if current then
    current.close()
  end

  local state = fsm.initial(opts.toggles)
  local first = render.render(state, opts.catalog, opts.applies)

  -- U1
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'

  -- U2
  local width, height = size(first.lines)
  local win = vim.api.nvim_open_win(buf, true, {
    relative = 'editor',
    row = math.floor((vim.o.lines - height) / 2),
    col = math.floor((vim.o.columns - width) / 2),
    width = width,
    height = height,
    style = 'minimal',
    border = 'rounded',
    title = opts.title or ' pandoc ', -- U10
    footer = ' q quit · ? help ',
  })

  local group = vim.api.nvim_create_augroup('pandoc_dispatch_menu', { clear = true })
  local closed = false

  local menu ---@type pd.Menu

  -- U8: idempotent. It may run twice: the q key closes the window and the
  -- close triggers WinLeave, which calls here again.
  local function close()
    if closed then
      return
    end
    closed = true
    vim.api.nvim_del_augroup_by_id(group)
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true) -- bufhidden=wipe deletes the buffer
    end
    if current == menu then
      current = nil
    end
  end

  menu = {
    buf = buf,
    win = win,
    state = function()
      return state
    end,
    close = close,
  }

  -- U4
  local function paint(out)
    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, out.lines)
    vim.bo[buf].modifiable = false

    vim.api.nvim_buf_clear_namespace(buf, NS, 0, -1)
    for _, h in ipairs(out.highlights) do
      vim.api.nvim_buf_set_extmark(buf, NS, h[1], h[2], {
        end_row = h[1],
        end_col = h[3],
        hl_group = h[4],
      })
    end

    local w, hh = size(out.lines)
    vim.api.nvim_win_set_config(win, { width = w, height = hh })
  end

  -- U5, U6
  local function press(key)
    local action
    state, action = fsm.step(state, key, opts.catalog)

    if action.kind == 'warn' then
      vim.notify('pandoc-dispatch: ' .. action.msg, vim.log.levels.WARN)
    end

    if state.screen == 'closed' then
      close() -- close first: the focus goes back to the document
      if FORWARD[action.kind] then
        opts.on_action(action)
      end
      return
    end

    if FORWARD[action.kind] then
      opts.on_action(action)
    end
    paint(render.render(state, opts.catalog, opts.applies))
  end

  for _, key in ipairs(fsm.keys(opts.catalog)) do
    vim.keymap.set('n', key, function()
      press(key)
    end, { buffer = buf, nowait = true })
  end

  -- U7
  vim.api.nvim_create_autocmd('WinLeave', {
    group = group,
    buffer = buf,
    callback = close,
  })

  paint(first)
  current = menu
  return menu
end

return M
