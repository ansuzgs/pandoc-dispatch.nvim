-- tests/unit/test_fsm.lua — especificación de la máquina de estados del menú
--
-- Cada caso es una SECUENCIA de teclas desde el estado inicial y lo que se
-- espera al final: pantalla, destino, conmutadores y la última acción.
-- Las reglas F1–F14 están en la cabecera de lua/pandoc_dispatch/fsm.lua.

local function load(t)
  return t.load_pure('pandoc_dispatch.fsm'), t.load_pure('pandoc_dispatch.targets')
end

-- Juega keys desde initial(toggles) y devuelve el estado final y la última acción.
local function play(fsm, catalog, keys, toggles)
  local state = fsm.initial(toggles)
  local action = { kind = 'none' }
  for _, key in ipairs(keys) do
    state, action = fsm.step(state, key, catalog)
  end
  return state, action
end

local CASES = {
  -- Conmutadores (F3, F12) -------------------------------------------------------
  {
    name = '01_menos_abre_los_conmutadores',
    keys = { '-' },
    state = { screen = 'toggles', toggles = {} },
    action = { kind = 'none' },
  },
  {
    -- El caso del roadmap: {'-', 't'} deja toc activado y vuelve a root.
    name = '02_menos_t_activa_toc',
    keys = { '-', 't' },
    state = { screen = 'root', toggles = { toc = true } },
    action = { kind = 'none' },
  },
  {
    name = '03_dos_veces_lo_desactiva_con_false',
    keys = { '-', 't', '-', 't' },
    state = { screen = 'root', toggles = { toc = false } },
    action = { kind = 'none' },
  },
  {
    name = '04_varios_conmutadores',
    keys = { '-', 't', '-', 'n' },
    state = { screen = 'root', toggles = { toc = true, number_sections = true } },
    action = { kind = 'none' },
  },
  {
    name = '05_se_conservan_al_entrar_y_salir_de_un_grupo',
    keys = { '-', 'c', 'h', '<BS>' },
    state = { screen = 'root', toggles = { citeproc = true } },
    action = { kind = 'none' },
  },

  -- Destinos y modos (F4, F5) ----------------------------------------------------
  {
    name = '06_h_abre_el_grupo_html',
    keys = { 'h' },
    state = { screen = 'group', target = 'html', toggles = {} },
    action = { kind = 'none' },
  },
  {
    -- El "hecho cuando" del roadmap: -t y luego h o.
    name = '07_menos_t_h_o_exporta_y_abre_con_toc',
    keys = { '-', 't', 'h', 'o' },
    state = { screen = 'closed', toggles = { toc = true } },
    action = { kind = 'run', target = 'html', mode = 'open', toggles = { toc = true } },
  },
  {
    name = '08_p_f_exporta_a_fichero',
    keys = { 'p', 'f' },
    state = { screen = 'closed', toggles = {} },
    action = { kind = 'run', target = 'pdf', mode = 'file', toggles = {} },
  },
  {
    name = '09_m_b_exporta_a_buffer',
    keys = { 'm', 'b' },
    state = { screen = 'closed', toggles = {} },
    action = { kind = 'run', target = 'md', mode = 'buffer', toggles = {} },
  },
  {
    -- F6: pdf es binary; la tecla se rechaza pero el menú sigue abierto.
    name = '10_pdf_a_buffer_avisa_y_sigue_en_el_grupo',
    keys = { 'p', 'b' },
    state = { screen = 'group', target = 'pdf', toggles = {} },
    action = { kind = 'warn', msg_has = 'binario' },
  },

  -- Teclas especiales (F7, F8, F9) ---------------------------------------------------
  { name = '11_q_cierra_en_root', keys = { 'q' }, state = { screen = 'closed', toggles = {} }, action = { kind = 'close' } },
  {
    name = '12_esc_cierra_en_un_grupo',
    keys = { 'h', '<Esc>' },
    state = { screen = 'closed', toggles = {} },
    action = { kind = 'close' },
  },
  {
    name = '13_q_cierra_en_conmutadores',
    keys = { '-', 'q' },
    state = { screen = 'closed', toggles = {} },
    action = { kind = 'close' },
  },
  {
    name = '14_bs_en_conmutadores_vuelve_sin_cambiar_nada',
    keys = { '-', '<BS>' },
    state = { screen = 'root', toggles = {} },
    action = { kind = 'none' },
  },
  { name = '15_bs_en_root_no_hace_nada', keys = { '<BS>' }, state = { screen = 'root', toggles = {} }, action = { kind = 'none' } },
  { name = '16_punto_repite', keys = { '.' }, state = { screen = 'closed', toggles = {} }, action = { kind = 'repeat' } },
  -- 7.4: la ayuda es una pantalla del menú, ya no una acción.
  { name = '17_interrogacion_ayuda', keys = { '?' }, state = { screen = 'help', toggles = {} }, action = { kind = 'none' } },

  -- Teclas sin transición (F10) ------------------------------------------------------
  {
    name = '18_tecla_desconocida_en_root',
    keys = { 'z' },
    state = { screen = 'root', toggles = {} },
    action = { kind = 'warn', msg_has = 'z' },
  },
  {
    -- 't' es un conmutador, pero solo tras '-': en root no significa nada.
    name = '19_conmutador_sin_menos_es_desconocido',
    keys = { 't' },
    state = { screen = 'root', toggles = {} },
    action = { kind = 'warn', msg_has = 't' },
  },
  {
    -- Y un destino tras '-' tampoco: sigue esperando un conmutador.
    name = '20_destino_tras_menos_es_desconocido',
    keys = { '-', 'h' },
    state = { screen = 'toggles', toggles = {} },
    action = { kind = 'warn', msg_has = 'h' },
  },
  {
    name = '21_modo_desconocido_en_un_grupo',
    keys = { 'h', 'x' },
    state = { screen = 'group', target = 'html', toggles = {} },
    action = { kind = 'warn', msg_has = 'x' },
  },

  -- Cerrado (F13) ----------------------------------------------------------------------
  {
    name = '22_tras_cerrar_nada_responde',
    keys = { 'q', 'h', 'o' },
    state = { screen = 'closed', toggles = {} },
    action = { kind = 'none' },
  },

  -- Estado inicial con conmutadores (F1) ------------------------------------------------
  {
    -- La UI recordará los conmutadores entre aperturas (fase 5).
    name = '23_initial_con_conmutadores_previos',
    initial = { toc = true },
    keys = { 'h', 'f' },
    state = { screen = 'closed', toggles = { toc = true } },
    action = { kind = 'run', target = 'html', mode = 'file', toggles = { toc = true } },
  },

  -- F16 (7.4) ------------------------------------------------------------------------
  { name = '31_ayuda_interrogacion_vuelve', keys = { '?', '?' }, state = { screen = 'root', toggles = {} }, action = { kind = 'none' } },
  { name = '32_ayuda_bs_vuelve', keys = { '?', '<BS>' }, state = { screen = 'root', toggles = {} }, action = { kind = 'none' } },
  { name = '33_ayuda_q_cierra', keys = { '?', 'q' }, state = { screen = 'closed', toggles = {} }, action = { kind = 'close' } },
  { name = '34_ayuda_esc_cierra', keys = { '?', '<Esc>' }, state = { screen = 'closed', toggles = {} }, action = { kind = 'close' } },
  {
    name = '35_ayuda_otra_tecla_avisa',
    keys = { '?', 'h' },
    state = { screen = 'help', toggles = {} },
    action = { kind = 'warn', msg_has = 'h' },
  },
  {
    name = '36_ayuda_conserva_los_conmutadores',
    initial = { toc = true },
    keys = { '?', '<BS>', 'h', 'f' },
    state = { screen = 'closed', toggles = { toc = true } },
    action = { kind = 'run', target = 'html', mode = 'file', toggles = { toc = true } },
  },
}

local function check_action(t, got, expected)
  if expected.msg_has then
    t.eq(got.kind, expected.kind, 'tipo de acción')
    t.ok(type(got.msg) == 'string' and got.msg:find(expected.msg_has, 1, true),
      ('el aviso debería mencionar "%s"; fue: %s'):format(expected.msg_has, tostring(got.msg)))
  else
    t.eq(got, expected, 'acción')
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
suite.test_24_step_no_modifica_sus_argumentos = function(t)
  local fsm, catalog = load(t)
  local state = { screen = 'toggles', toggles = { toc = true } }
  local before = vim.deepcopy({ state = state, catalog = catalog })

  local new_state = fsm.step(state, 'n', catalog)

  t.eq({ state = state, catalog = catalog }, before, 'step modificó sus argumentos')
  t.ok(new_state ~= state, 'step debe devolver una tabla nueva')
  t.ok(new_state.toggles ~= state.toggles, 'los toggles del estado nuevo deben ser otra tabla')
end

-- F1 ---------------------------------------------------------------------------
suite.test_25_initial_copia_los_conmutadores = function(t)
  local fsm = load(t)
  local mine = { toc = true }
  local state = fsm.initial(mine)
  state.toggles.citeproc = true
  t.eq(mine, { toc = true }, 'initial debe copiar, no compartir, la tabla del que llama')
end

-- F5 ---------------------------------------------------------------------------
suite.test_26_run_lleva_una_copia_de_los_conmutadores = function(t)
  local fsm, catalog = load(t)
  local state = fsm.step(fsm.initial({ toc = true }), 'h', catalog)
  local new_state, action = fsm.step(state, 'f', catalog)
  action.toggles.citeproc = true
  t.eq(new_state.toggles, { toc = true }, 'tocar action.toggles no debe cambiar el estado')
end

-- F11 --------------------------------------------------------------------------
suite.test_27_teclas_del_catalogo_inyectado = function(t)
  local fsm = load(t)
  local catalog = {
    targets = { { id = 'epub', key = 'e', label = 'EPUB', writer = 'epub', ext = 'epub', binary = true, implicit_standalone = true } },
    toggles = { { id = 'toc', key = 'x', label = 'TOC', flag = '--toc' } },
  }
  local state, action = play(fsm, catalog, { '-', 'x', 'e', 'o' })
  t.eq(state, { screen = 'closed', toggles = { toc = true } })
  t.eq(action, { kind = 'run', target = 'epub', mode = 'open', toggles = { toc = true } })

  local _, unknown = play(fsm, catalog, { 'h' }) -- 'h' no está en ESTE catálogo
  t.eq(unknown.kind, 'warn', 'h no existe en el catálogo inyectado')
end

-- F14 --------------------------------------------------------------------------
suite.test_28_keys_lista_todas_las_teclas = function(t)
  local fsm, catalog = load(t)
  t.eq(fsm.keys(catalog), {
    '-', '.', '<BS>', '<Esc>', '?',
    'b', 'c', 'd', 'f', 'h', 'l', 'm', 'n', 'o', 'p', 'q', 's', 't', 'x',
  })
end

-- F15 (7.3) --------------------------------------------------------------------------
suite.test_29_x_otro_formato = function(t)
  local fsm, catalog = load(t)
  local s0 = fsm.initial({ toc = true })
  local s1, action = fsm.step(s0, 'x', catalog)
  t.eq(s1, { screen = 'closed', toggles = { toc = true } })
  t.eq(action, { kind = 'other', toggles = { toc = true } })
  t.ok(action.toggles ~= s0.toggles and action.toggles ~= s1.toggles, 'una copia propia')
end

suite.test_30_x_solo_en_root = function(t)
  local fsm, catalog = load(t)
  for _, keys in ipairs({ { '-', 'x' }, { 'h', 'x' } }) do
    local state, action = play(fsm, catalog, keys)
    t.ok(state.screen ~= 'closed' and action.kind == 'warn', vim.inspect({ keys, state, action }))
  end
end

return suite
