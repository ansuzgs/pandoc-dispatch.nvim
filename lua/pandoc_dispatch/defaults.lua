-- defaults.lua — lo que el plugin necesita saber de los defaults files de
-- pandoc (-d). Módulo PURO: sin vim, io, os ni require. Quien lee el disco
-- es init.lua; aquí solo hay rutas y texto.
--
-- El plugin solo LEE los defaults files: los escribes tú. Solo le interesa
-- una cosa: si el perfil ya activa citeproc. Con pandoc 3.7, citeproc dos
-- veces (perfil + --citeproc) duplica la bibliografía; los demás conmutadores
-- son booleanos y repetirlos no cambia nada.
--
-- candidates(name, cwd, env) → string[]   rutas donde buscarlo, en orden
-- provides_citeproc(text)    → boolean    ¿el YAML activa citeproc?
--
-- Contrato (cada regla tiene al menos un caso en tests/unit/test_defaults.lua):
--
--   V1  Sin extensión en el nombre, se añade '.yaml' (como pandoc).
--   V2  Nombre absoluto → solo esa ruta.
--   V3  Si no: <cwd>/<nombre>, luego <datos>/defaults/<nombre> con
--       <datos> = env.XDG_DATA_HOME/pandoc o, sin él,
--       env.HOME/.local/share/pandoc; y al final el directorio antiguo
--       env.HOME/.pandoc/defaults/<nombre>.
--   V4  provides_citeproc: true si hay, sin sangría y fuera de un comentario,
--       'citeproc: true', o si la clave 'filters' de primer nivel incluye
--       citeproc: en flujo ('filters: [a, citeproc]') o en bloque
--       ('- citeproc' o '- type: citeproc' en las líneas siguientes).
--       Una lectura línea a línea, no un parser de YAML: anclas, comillas
--       raras o claves anidadas con ese nombre no cuentan.
--
-- Ninguna función modifica sus argumentos.

local M = {}

---@param name string
---@param cwd string
---@param env { XDG_DATA_HOME?: string, HOME?: string }
---@return string[]
function M.candidates(name, cwd, env)
  -- V1: como pandoc, sin extensión se busca <nombre>.yaml.
  if not name:match('%.ya?ml$') then
    name = name .. '.yaml'
  end
  -- V2
  if name:sub(1, 1) == '/' then
    return { name }
  end
  -- V3: el directorio de datos de pandoc (lo que dice 'pandoc --version').
  local home = env.HOME or ''
  local data = env.XDG_DATA_HOME and (env.XDG_DATA_HOME .. '/pandoc')
    or (home .. '/.local/share/pandoc')
  return {
    cwd .. '/' .. name,
    data .. '/defaults/' .. name,
    home .. '/.pandoc/defaults/' .. name, -- el directorio antiguo
  }
end

---@param text string
---@return boolean
function M.provides_citeproc(text)
  local in_filters = false -- ¿estamos dentro de la lista en bloque de filters?
  for line in (text .. '\n'):gmatch('(.-)\n') do
    -- Fuera el CR (CRLF) y los comentarios '# …' (un '#' tras un espacio).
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
      -- Los elementos pueden ir con o sin sangría: se miran ANTES de decidir
      -- que una línea sin sangría cierra la clave.
      local item = line:match('^%s*%-%s*(.-)%s*$')
      if item == 'citeproc' or (item and item:match('^type:%s*citeproc$')) then
        return true
      elseif not item and line:match('^%S') then
        in_filters = false -- otra clave de primer nivel
      end
    end
  end
  return false
end

return M
