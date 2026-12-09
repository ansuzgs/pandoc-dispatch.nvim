-- tests/unit/test_language.lua — the user interface is in English (0.2).
--
-- The messages are spread over many modules, several of them pure, so
-- there is no message catalog to check: this test reads the source.
--
--   E1  No string literal in lua/**/*.lua or plugin/*.lua contains a
--       Spanish letter: á é í ó ú ü ñ ¿ ¡ (either case). Other non-ASCII
--       characters are fine ('…', '→', '·').
--   E2  No string literal contains, as a whole word, one of the common
--       Spanish words in SPANISH_WORDS (case ignored).
--   E3  Comments do not count: only string literals ('…', "…", [[…]]).
--
-- The scanner is tested on its own first (scan_* cases): a check that
-- finds nothing must be able to find something.

local SPANISH_LETTERS = { 'á', 'é', 'í', 'ó', 'ú', 'ü', 'ñ', '¿', '¡', 'Á', 'É', 'Í', 'Ó', 'Ú', 'Ü', 'Ñ' }

-- Short, frequent and never English words. Enough to catch a forgotten
-- message; not a dictionary.
local SPANISH_WORDS = {
  'de', 'del', 'el', 'los', 'las', 'una', 'que', 'para', 'con', 'sin', 'por', 'hay', 'tecla',
  'fichero', 'destino', 'destinos', 'conmutador', 'conmutadores', 'falta', 'aviso', 'avisos',
  'ruta', 'mira', 'abrir', 'cerrar', 'salir', 'ayuda', 'exportar', 'exportando', 'lanzar',
}

-- String literals of a Lua source, without comments: { { line, text }, … }.
local function strings_of(src)
  local out, i, n = {}, 1, #src
  local function line_at(pos)
    local _, newlines = src:sub(1, pos):gsub('\n', '')
    return newlines + 1
  end
  while i <= n do
    local c = src:sub(i, i)
    if src:sub(i, i + 1) == '--' then
      local eq = src:match('^%[(=*)%[', i + 2)
      if eq then
        local close = src:find(']' .. eq .. ']', i, true)
        i = (close or n) + #eq + 2
      else
        i = (src:find('\n', i, true) or n) + 1
      end
    elseif c == '[' and src:match('^%[=*%[', i) then
      local eq = src:match('^%[(=*)%[', i)
      local start = i + #eq + 2
      local close = src:find(']' .. eq .. ']', start, true) or n + 1
      out[#out + 1] = { line_at(i), src:sub(start, close - 1) }
      i = close + #eq + 2
    elseif c == "'" or c == '"' then
      local j = i + 1
      while j <= n and src:sub(j, j) ~= c do
        j = j + (src:sub(j, j) == '\\' and 2 or 1)
      end
      out[#out + 1] = { line_at(i), src:sub(i + 1, j - 1) }
      i = j + 1
    else
      i = i + 1
    end
  end
  return out
end

-- What in s looks Spanish (nil if nothing).
local function spanish_in(s)
  for _, letter in ipairs(SPANISH_LETTERS) do
    if s:find(letter, 1, true) then
      return letter
    end
  end
  local lower = s:lower()
  for _, word in ipairs(SPANISH_WORDS) do
    if lower:find('%f[%a]' .. word .. '%f[%A]') then
      return word
    end
  end
  return nil
end

local function sources(t)
  local files = vim.fn.glob(t.root .. '/lua/**/*.lua', false, true)
  vim.list_extend(files, vim.fn.glob(t.root .. '/plugin/*.lua', false, true))
  table.sort(files)
  return files
end

local suite = {}

-- The scanner -------------------------------------------------------------------

suite.test_scan_01_finds_every_kind_of_string = function(t)
  local src = "local a = 'uno'\nlocal b = \"dos\"\nlocal c = [[tres]]\nlocal d = [==[cuatro]==]\n"
  t.eq(strings_of(src), { { 1, 'uno' }, { 2, 'dos' }, { 3, 'tres' }, { 4, 'cuatro' } })
end

suite.test_scan_02_ignores_comments_and_escapes = function(t)
  local src = "-- 'en un comentario'\n--[[ 'tampoco' ]]\nlocal a = 'it\\'s' -- 'no'\n"
  t.eq(strings_of(src), { { 3, "it\\'s" } })
end

suite.test_scan_03_detects_spanish = function(t)
  t.eq(spanish_in('configuración inválida'), 'á')
  t.eq(spanish_in('ya hay una exportación'), 'ó')
  t.eq(spanish_in('Conmutadores: pulsa una tecla'), 'una')
  t.eq(spanish_in('el buffer no tiene fichero'), 'el')
end

suite.test_scan_04_accepts_english = function(t)
  t.eq(spanish_in('an export is already running in this buffer (:PandocDispatch cancel)'), nil)
  t.eq(spanish_in('--defaults=informe'), nil, 'a word inside another does not count')
  t.eq(spanish_in('Other format…'), nil, 'other non-ASCII characters are fine')
  t.eq(spanish_in('pdf → .pdf (binary) · -d informe'), nil)
end

-- E1–E3 -------------------------------------------------------------------------

suite.test_01_no_spanish_in_the_code = function(t)
  local found = {}
  for _, path in ipairs(sources(t)) do
    local f = assert(io.open(path, 'rb'))
    local src = f:read('*a')
    f:close()
    for _, s in ipairs(strings_of(src)) do
      local what = spanish_in(s[2])
      if what then
        found[#found + 1] = ('%s:%d: %q (%s)'):format(path:sub(#t.root + 2), s[1], s[2], what)
      end
    end
  end
  t.ok(#found > 0 or #sources(t) > 10, 'the scan must see the modules')
  t.eq(found, {}, 'strings in Spanish')
end

return suite
