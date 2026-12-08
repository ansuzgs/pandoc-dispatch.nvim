-- tests/unit/test_ui.lua — especificación del menú flotante (ui.lua)
--
-- Tests en headless con ventanas de verdad. Las teclas se envían con
-- nvim_feedkeys(…, 'x'), que ejecuta los keymaps locales del menú al
-- momento. Las reglas U1–U9 están en la cabecera de lua/pandoc_dispatch/ui.lua.

local ui = require('pandoc_dispatch.ui')
local catalog = require('pandoc_dispatch.targets')
local applies = require('pandoc_dispatch.argv').applies
local render = require('pandoc_dispatch.render')

local NS = 'pandoc_dispatch'

local function feed(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), 'x', false)
end

local function floats()
  local out = {}
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= '' then
      out[#out + 1] = win
    end
  end
  return out
end

-- Deja Neovim limpio: sin flotantes y con un buffer "documento" actual.
local function reset()
  for _, win in ipairs(floats()) do
    pcall(vim.api.nvim_win_close, win, true)
  end
  local doc = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_set_current_buf(doc)
  return doc
end

-- Abre el menú con un registro de acciones y de avisos.
-- Devuelve menu, actions (cada una con el buffer actual al recibirla) y notes.
local function open(cat, toggles)
  local actions, notes = {}, {}
  local menu = ui.open({
    catalog = cat or catalog,
    applies = applies,
    toggles = toggles,
    on_action = function(action)
      actions[#actions + 1] = { action = action, buf = vim.api.nvim_get_current_buf() }
    end,
  })
  return menu, actions, notes
end

-- Ejecuta body con vim.notify capturado en notes; lo restaura siempre.
local function capturing_notify(body)
  local notes, real = {}, vim.notify
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function(msg, level)
    notes[#notes + 1] = { msg = msg, level = level }
  end
  local ok, e = pcall(body, notes)
  vim.notify = real
  if not ok then
    error(e, 0)
  end
end

local suite = {}

-- U2 ---------------------------------------------------------------------------
suite.test_01_ventana_flotante = function(t)
  reset()
  local menu = open()
  local cfg = vim.api.nvim_win_get_config(menu.win)

  t.eq(cfg.relative, 'editor')
  t.eq(cfg.border, { '╭', '─', '╮', '│', '╯', '─', '╰', '│' }, 'borde rounded explícito')
  t.eq(cfg.title, { { ' pandoc ' } })
  t.eq(cfg.footer, { { ' q salir · ? ayuda ' } })
  t.eq(vim.api.nvim_get_current_win(), menu.win, 'el menú debe recibir el foco')
  menu.close()
end

-- U1, U4 -------------------------------------------------------------------------
suite.test_02_lineas_de_render_y_no_modificable = function(t)
  reset()
  local menu = open(nil, { toc = true })
  local expected = render.render({ screen = 'root', toggles = { toc = true } }, catalog, applies).lines

  t.eq(vim.api.nvim_buf_get_lines(menu.buf, 0, -1, false), expected)
  t.eq(vim.bo[menu.buf].modifiable, false, 'el menú no debe poder editarse')
  t.eq(vim.bo[menu.buf].bufhidden, 'wipe')
  menu.close()
end

-- U4 ---------------------------------------------------------------------------
suite.test_03_un_extmark_por_resaltado = function(t)
  reset()
  local menu = open(nil, { toc = true })
  local expected = render.render({ screen = 'root', toggles = { toc = true } }, catalog, applies).highlights

  local ns = vim.api.nvim_create_namespace(NS)
  local got = {}
  for _, m in ipairs(vim.api.nvim_buf_get_extmarks(menu.buf, ns, 0, -1, { details = true })) do
    local row, col, d = m[2], m[3], assert(m[4])
    t.eq(d.end_row, row, 'cada resaltado está en una sola línea')
    got[#got + 1] = { row, col, d.end_col, d.hl_group }
  end
  local function key(h) return ('%03d %03d %03d %s'):format(h[1], h[2], h[3], h[4]) end
  table.sort(got, function(a, b) return key(a) < key(b) end)
  local exp = vim.deepcopy(expected)
  table.sort(exp, function(a, b) return key(a) < key(b) end)

  t.eq(got, exp)
  menu.close()
end

-- U5, U6 (none: repinta) -----------------------------------------------------------
suite.test_04_menos_t_repinta_con_x = function(t)
  reset()
  local menu = open()
  feed('-')
  t.eq(vim.api.nvim_buf_get_lines(menu.buf, 0, 1, false), { ' Conmutadores: pulsa una tecla' })
  feed('t')
  t.eq(vim.api.nvim_buf_get_lines(menu.buf, 2, 3, false), { '   t  [x] Tabla de contenidos' })
  t.eq(menu.state().toggles, { toc = true })

  -- Al repintar no deben quedar extmarks del pintado anterior (U4).
  local ns = vim.api.nvim_create_namespace(NS)
  local expected = render.render(menu.state(), catalog, applies).highlights
  t.eq(#vim.api.nvim_buf_get_extmarks(menu.buf, ns, 0, -1, {}), #expected,
    'tras repintar, un extmark por resaltado (¿se borró el namespace?)')
  menu.close()
end

-- U6 (run: cerrar primero) ---------------------------------------------------------
suite.test_05_run_cierra_y_luego_avisa_desde_el_documento = function(t)
  local doc = reset()
  local menu, actions = open()
  feed('-')
  feed('t')
  feed('h')
  feed('o')

  t.ok(not vim.api.nvim_win_is_valid(menu.win), 'el menú debe cerrarse')
  t.eq(#actions, 1, 'on_action debe llamarse una vez')
  t.eq(actions[1].action, { kind = 'run', target = 'html', mode = 'open', toggles = { toc = true } })
  t.eq(actions[1].buf, doc, 'on_action debe llegar con el DOCUMENTO como buffer actual')
end

-- U6 (close) -------------------------------------------------------------------------
suite.test_06_q_y_esc_cierran_sin_accion = function(t)
  for _, key in ipairs({ 'q', '<Esc>' }) do
    reset()
    local menu, actions = open()
    feed(key)
    t.ok(not vim.api.nvim_win_is_valid(menu.win), key .. ' debe cerrar el menú')
    t.ok(not vim.api.nvim_buf_is_valid(menu.buf), key .. ': el buffer debe borrarse (bufhidden=wipe)')
    t.eq(actions, {}, key .. ' no debe llamar a on_action')
  end
end

-- U6 (warn) --------------------------------------------------------------------------
suite.test_07_tecla_sin_uso_avisa_y_sigue_abierto = function(t)
  reset()
  local menu
  capturing_notify(function(notes)
    menu = open()
    feed('t') -- 't' sin '-' no significa nada en root
    t.eq(#notes, 1, 'se esperaba un aviso: ' .. vim.inspect(notes))
    t.eq(notes[1].level, vim.log.levels.WARN)
    t.ok(vim.api.nvim_win_is_valid(menu.win), 'tras un aviso el menú sigue abierto')
  end)
  menu.close()
end

-- U7 ---------------------------------------------------------------------------
suite.test_08_salir_del_menu_lo_cierra = function(t)
  reset()
  local menu, actions = open()
  vim.cmd('wincmd p')
  t.ok(not vim.api.nvim_win_is_valid(menu.win), 'WinLeave debe cerrar el menú')
  t.eq(actions, {}, 'salir no es una acción')
  local ok, e = pcall(menu.close)
  t.ok(ok, 'close() tras cerrarse debe ser inofensivo: ' .. tostring(e))
end

-- U8 ---------------------------------------------------------------------------
suite.test_09_abrir_dos_veces_deja_uno = function(t)
  reset()
  local first = open()
  local second = open()
  t.ok(not vim.api.nvim_win_is_valid(first.win), 'el primer menú debe cerrarse')
  t.eq(floats(), { second.win }, 'debe quedar un solo menú flotante')
  second.close()
end

-- U9 ---------------------------------------------------------------------------
suite.test_10_grupos_de_resaltado = function(t)
  reset()
  open().close()
  for name, link in pairs({
    PandocDispatchTitle = 'Title',
    PandocDispatchKey = 'Special',
    PandocDispatchOn = 'DiagnosticOk',
    PandocDispatchInapt = 'Comment',
  }) do
    t.eq(vim.api.nvim_get_hl(0, { name = name }).link, link, name)
  end

  -- Un grupo que el usuario ya definió se respeta.
  vim.api.nvim_set_hl(0, 'PandocDispatchKey', { fg = 0xff0000 })
  open().close()
  local hl = vim.api.nvim_get_hl(0, { name = 'PandocDispatchKey' })
  vim.api.nvim_set_hl(0, 'PandocDispatchKey', { link = 'Special' }) -- restaurar
  t.eq({ hl.fg, hl.link }, { 0xff0000, nil }, 'no debe pisar la definición del usuario')
end

-- U3 ---------------------------------------------------------------------------
suite.test_11_tamano_en_celdas_de_pantalla = function(t)
  reset()
  local cat = {
    toggles = { { id = 'toc', key = 'i', label = 'Índice con muchísimas tildes: áéíóú ñ', flag = '--toc' } },
    targets = { { id = 'html', key = 'h', label = 'HTML', writer = 'html', ext = 'html', binary = false, implicit_standalone = false } },
  }
  local menu = open(cat)
  local lines = vim.api.nvim_buf_get_lines(menu.buf, 0, -1, false)
  local widest = 0
  for _, l in ipairs(lines) do
    widest = math.max(widest, vim.fn.strdisplaywidth(l))
  end
  local cfg = vim.api.nvim_win_get_config(menu.win)
  menu.close()

  t.ok(widest < #lines[2], 'precondición: la línea con tildes ocupa más bytes que celdas')
  t.eq({ cfg.width, cfg.height }, { widest + 2, #lines })
end

-- U6 (7.3): other también llega, con el menú ya cerrado ----------------------------
suite.test_12_x_cierra_y_pasa_other = function(t)
  local doc = reset()
  local menu, actions = open(nil, { toc = true })
  feed('x')

  t.ok(not vim.api.nvim_win_is_valid(menu.win), 'el menú debe cerrarse')
  t.eq(#actions, 1, 'on_action debe llamarse una vez')
  t.eq(actions[1] and actions[1].action, { kind = 'other', toggles = { toc = true } })
  t.eq(actions[1] and actions[1].buf, doc, 'con el DOCUMENTO como buffer actual')
end

-- 7.4: ? repinta con la ayuda y la ventana se ajusta ------------------------------------
suite.test_13_ayuda_repinta_y_ajusta = function(t)
  reset()
  local menu, actions = open()
  feed('?')
  local lines = vim.api.nvim_buf_get_lines(menu.buf, 0, -1, false)
  local expected = render.render(menu.state(), catalog, applies).lines
  local height = vim.api.nvim_win_get_height(menu.win)
  local width = vim.api.nvim_win_get_width(menu.win)
  feed('?')
  local back = vim.api.nvim_buf_get_lines(menu.buf, 0, 1, false)
  menu.close()

  t.eq(lines[1], ' Ayuda  (? o <BS> para volver)')
  t.eq(lines, expected)
  t.eq(height, #lines, 'alto = líneas de la ayuda')
  local widest = 0
  for _, l in ipairs(lines) do
    widest = math.max(widest, vim.fn.strdisplaywidth(l))
  end
  t.ok(width >= widest, ('ancho %d < %d'):format(width, widest))
  t.eq(back, { ' Conmutadores  (-)' }, '? vuelve a root')
  t.eq(actions, {}, 'la ayuda no llama a on_action')
end

return suite
