-- config.lua — la configuración del usuario (vim.g.pandoc_dispatch) mezclada
-- con los valores por defecto y validada. Sin setup(): basta con la variable.
--
--   vim.g.pandoc_dispatch = {
--     cmd = 'pandoc', pdf_engine = 'xelatex', timeout = 120000, open = true,
--     readers = { quarto = 'markdown', org = false },   -- añadir / quitar
--     targets = {
--       html = { key = 'w' },                          -- cambiar campos
--       epub = { key = 'e', label = 'EPUB', writer = 'epub3', ext = 'epub',
--                binary = true, implicit_standalone = true },  -- nuevo
--       docx = false,                                  -- quitar
--     },
--     toggles = { citeproc = { key = 'b' } },          -- mismas reglas
--   }
--
-- M.defaults            valores por defecto (cmd, pdf_engine, timeout, open,
--                       y readers/targets/toggles de targets.lua).
-- M.resolve(user) → pd.Config | nil, err
-- M.get()         → M.resolve(vim.g.pandoc_dispatch)
--
-- Contrato (cada regla tiene al menos un caso en tests/unit/test_config.lua):
--
--   C1  resolve(nil) = una COPIA de defaults: modificar el resultado no
--       cambia defaults. resolve no modifica la tabla del usuario.
--   C2  cmd, pdf_engine (string), timeout (number), open (boolean): el
--       valor del usuario reemplaza al de defaults.
--   C3  readers: mezcla clave a clave; un valor false quita la entrada.
--   C4  targets y toggles se configuran como mapas id → tabla | false:
--       - id existente: solo cambian los campos dados; conserva su posición;
--       - id nuevo: se añade AL FINAL; varios nuevos, ordenados por id;
--       - false: se quita.
--       El resultado es un array (el orden del menú) y cada entrada lleva su
--       campo id = la clave del mapa.
--   C5  Validación: cada campo de un destino o conmutador del resultado
--       tiene que tener su tipo (key: un solo carácter; label, writer, ext,
--       flag: string; binary, implicit_standalone, needs_standalone:
--       boolean; applies_to: lista de strings; los dos últimos, opcionales).
--       Un destino nuevo incompleto es un error.
--   C6  Un error devuelve nil, err; err nombra la ruta del campo:
--       'targets.epub.writer', 'readers.quarto', 'timeout'… Si
--       vim.g.pandoc_dispatch no es una tabla, la ruta es 'pandoc_dispatch'.
--   C7  Claves desconocidas (erratas): se ignoran aquí; las avisa
--       :checkhealth (5.3).

local M = {}

M.defaults = {}

---@param user table|nil
---@return pd.Config|nil
---@return string|nil err
function M.resolve(user) ---@diagnostic disable-line: unused-local
  error('config.resolve: sin implementar')
end

---@return pd.Config|nil
---@return string|nil err
function M.get()
  error('config.get: sin implementar')
end

return M
