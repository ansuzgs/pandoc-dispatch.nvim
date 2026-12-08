-- diagnose.lua — turns pandoc's result into something a person understands.
-- PURE module: no vim, io, os or require.
--
-- Contract of parse(res, log) → pd.Diagnosis
-- res has the shape of vim.SystemCompleted: { code, signal, stderr }.
-- (every rule has at least one case in tests/unit/test_diagnose.lua):
--
--   D1  ok = (code == 0 and signal == 0). CAREFUL: cancelling with kill(15),
--       vim.system gives code = 0 and signal = 15, so that is NOT success.
--   D2  stderr may be nil or ''; both are treated alike. Lines are split on
--       '\n', trailing spaces are removed and empty lines ignored.
--   D3  Success without stderr: summary = 'ok', items = {}.
--   D4  Success with stderr: each warning is an item { type = 'W' }.
--       A line that does NOT start with a space opens a new warning; one
--       that does continues the previous one (joined with a space, without
--       the leading spaces). A leading '[WARNING] ' is removed.
--       summary = '1 aviso' or 'N avisos'.
--   D5  Signal: code 124 → 'tiempo agotado' (vim.system's timeout); any
--       other code → 'cancelado', with items = {} (the user asked for it).
--   D6  Non-zero code, no signal; summary by code:
--         43 → 'error de LaTeX'
--         47 → 'motor de PDF no encontrado'
--          6 → 'opción no válida'
--          N → 'pandoc salió con código N'
--   D7  Items of an error (D5 timeout and D6):
--       - the first one is { type = 'E' } with the most useful stderr line:
--         with 43, the first that starts with '! ' (without the '! ');
--         otherwise, the first line. No lines → the summary.
--       - then, the remaining stderr lines as { type = '' }, in order,
--         without leading spaces and without repeating the one already
--         used in the first item.
--   D8  cancelled = true only in the 'cancelado' case of D5; false in all
--       others (timeout included). Callers must not infer it from the
--       summary, which is text for the user.
--   D9  log: the entries of pandoc's JSON log, already decoded (or nil).
--       Those with verbosity 'WARNING' are paired IN ORDER with the
--       warnings of D4; if the entry has source and line, the warning gets
--       source, lnum (= line) and col (= column, if any). If the number of
--       WARNING entries is not the number of warnings, nothing is paired:
--       better no position than a wrong one. Others (INFO…) are ignored.
--   D10 The E item of an error with the text 'at "<file>" (line N, column M)'
--       gets source = <file>, lnum = N, col = M (YAML and syntax errors:
--       pandoc writes no log when it fails like that).
--   Without a position, items have no source, lnum or col.
--   D11 Only with 43 (LaTeX): before choosing the main line, TeX noise is
--       removed: 'Error producing PDF.', 'Type X to quit…', 'or enter
--       new name…', 'Enter file name:', '! Emergency stop.', '<read *>',
--       'Type  H <return>…', '...' and 'See the … documentation for
--       explanation.'. The 'l.NN …' lines stay.
--   D12 Only with 43: the prefix of a package's continuation lines,
--       '(babel)   ', is removed.
--   D13 Only with 43: after the E come items { type = 'I' } with actions:
--       - "File `X' not found" → "falta X: sudo dnf install 'tex(X)'
--         (TeX Live: tlmgr search --global --file X)"; summary 'falta X'.
--       - "babel Error: Unknown option 'L'" → "falta el idioma L de babel:
--         sudo dnf install 'tex(L.ldf)'"; summary 'falta el idioma L'.
--       - "Undefined control sequence" → "comando LaTeX desconocido: mira la
--         línea N del .tex" (N from the first 'l.N …'; without it, without
--         "la línea N"); summary 'comando LaTeX desconocido'.
--       - Always, the last one: 'exporta a LaTeX (tecla l) con los mismos
--         conmutadores para ver el .tex'.
--       Order of the items: E, I actions, '' context.
--   D14 With any code: 'HasCallStack backtrace:' and everything after it
--       is Haskell noise and is dropped. "X: withBinaryFile: does
--       not exist" with X ending in .yaml/.yml → summary 'defaults file no
--       encontrado: X'.
--
-- parse modifies none of its arguments.

local M = {}

local function lines(s)
  local out = {}
  for l in ((s or '') .. '\n'):gmatch('(.-)\n') do
    -- remove the trailing spaces of l
    l = l:gsub('%s+$', '')
    -- if l is not empty, add it to out
    if l ~= '' then out[#out + 1] = l end
  end
  return out
end

-- D6: summary of pandoc's known exit codes.
local SUMMARY = {
  [6] = 'opción no válida',
  [43] = 'error de LaTeX',
  [47] = 'motor de PDF no encontrado',
}

-- D4: an indented line continues the previous warning; otherwise it opens a new one.
local function warnings(ls)
  local items = {}
  for _, l in ipairs(ls) do
    local last = items[#items]
    if last and l:match('^%s') then
      last.text = last.text .. ' ' .. (l:gsub('^%s+', ''))
    else
      items[#items + 1] = { type = 'W', text = (l:gsub('^%[WARNING%] ', '')) }
    end
  end
  return items
end

-- D7: index of the most useful stderr line (nil if there are no lines).
local function main_line(ls, code)
  if code == 43 then
    for i, l in ipairs(ls) do
      if l:sub(1, 2) == '! ' then
        return i
      end
    end
  end
  return ls[1] and 1 or nil
end

-- D11: TeX lines that say nothing to whoever writes the document.
-- They are compared without leading spaces.
local TEX_NOISE = {
  '^Error producing PDF%.$',
  '^Type X to quit',
  '^or enter new name',
  '^Enter file name:',
  '^! Emergency stop%.$',
  '^<read %*>$',
  '^Type%s+H <return>',
  '^%.%.%.$',
  '^See the .* documentation for explanation%.$',
}

local function is_noise(l)
  for _, pattern in ipairs(TEX_NOISE) do
    if l:find(pattern) then
      return true
    end
  end
  return false
end

-- D11, D12: LaTeX's stderr without noise and without the '(babel)   ' prefix.
local function clean_tex(ls)
  local out = {}
  for _, l in ipairs(ls) do
    l = l:gsub('^%s+', ''):gsub('^%(%a+%)%s+', '')
    if not is_noise(l) then
      out[#out + 1] = l
    end
  end
  return out
end

local EXPORT_TEX = 'exporta a LaTeX (tecla l) con los mismos conmutadores para ver el .tex'

-- D13: from the main line of a LaTeX error to what the user can do.
-- Returns the actions (the generic one always last) and a summary more
-- useful than 'error de LaTeX', or nil if the error is not a known one.
---@param text string the main line, without '! '
---@param ls string[] the lines, already cleaned (to look for 'l.N')
---@return string[] actions
---@return string|nil summary
local function tex_actions(text, ls)
  local file = text:match("File `(.-)' not found")
  if file then
    return {
      ("falta %s: sudo dnf install 'tex(%s)' (TeX Live: tlmgr search --global --file %s)")
        :format(file, file, file),
      EXPORT_TEX,
    }, 'falta ' .. file
  end

  local lang = text:match("babel Error: Unknown option '(.-)'")
  if lang then
    return {
      ("falta el idioma %s de babel: sudo dnf install 'tex(%s.ldf)'"):format(lang, lang),
      EXPORT_TEX,
    }, 'falta el idioma ' .. lang
  end

  if text:find('Undefined control sequence', 1, true) then
    local where
    for _, l in ipairs(ls) do
      where = where or l:match('^l%.(%d+)')
    end
    local action = 'comando LaTeX desconocido'
    if where then
      action = ('%s: mira la línea %s del .tex'):format(action, where)
    end
    return { action, EXPORT_TEX }, 'comando LaTeX desconocido'
  end

  return { EXPORT_TEX }, nil
end

-- D7: text of the main line ('! ' removed) or nil.
local function main_text(ls, main)
  local text = main and ls[main]
  if text and text:sub(1, 2) == '! ' then
    text = text:sub(3)
  end
  return text
end

-- D7: an E item with the most useful line, the actions (D13) and the context.
local function errors(ls, code, summary)
  local main = main_line(ls, code)
  local text = main_text(ls, main) or summary

  local items = { { type = 'E', text = text } }
  -- D10: 'Error parsing YAML metadata at "doc.md" (line 1, column 1):'
  local source, lnum, col = text:match('at "(.-)" %(line (%d+), column (%d+)%)')
  if source then
    items[1].source, items[1].lnum, items[1].col = source, tonumber(lnum), tonumber(col)
  end
  if code == 43 then
    for _, action in ipairs((tex_actions(text, ls))) do
      items[#items + 1] = { type = 'I', text = action }
    end
  end
  for i, l in ipairs(ls) do
    if i ~= main then
      items[#items + 1] = { type = '', text = (l:gsub('^%s+', '')) }
    end
  end
  return items
end

-- D9: position of each warning, taken from the JSON log. Modifies items,
-- tables freshly created by warnings(); the log is only read.
local function attach_positions(items, log)
  local entries = {}
  for _, entry in ipairs(log or {}) do
    if entry.verbosity == 'WARNING' then
      entries[#entries + 1] = entry
    end
  end
  -- Pairing by order only works if there are as many in both places.
  if #entries ~= #items then
    return
  end
  for i, item in ipairs(items) do
    local entry = entries[i]
    if entry.source and entry.line then
      item.source, item.lnum, item.col = entry.source, entry.line, entry.column
    end
  end
end

---@param res { code: integer, signal: integer, stderr?: string }
---@param log? table[] entries of pandoc's JSON log, already decoded
---@return pd.Diagnosis
function M.parse(res, log)
  local ls = lines(res.stderr)
  -- D14: the Haskell backtrace says nothing to the user. Before anything else.
  for i, l in ipairs(ls) do
    if l:find('^HasCallStack backtrace:') then
      ls = { unpack(ls, 1, i - 1) }
      break
    end
  end

  -- D1, D3, D4: success, with or without warnings.
  if res.code == 0 and res.signal == 0 then
    local items = warnings(ls)
    attach_positions(items, log)
    local n = #items
    local summary
    if n == 0 then
      summary = 'ok'
    elseif n == 1 then
      summary = '1 aviso'
    else
      summary = n .. ' avisos'
    end
    return { ok = true, summary = summary, items = items, cancelled = false }
  end

  -- D5: signals. Cancelling is not an error: there is nothing to show.
  local summary
  if res.signal ~= 0 then
    if res.code ~= 124 then
      return { ok = false, summary = 'cancelado', items = {}, cancelled = true } -- D8
    end
    summary = 'tiempo agotado'
  else
    -- D6
    summary = SUMMARY[res.code] or ('pandoc salió con código %d'):format(res.code)
    -- D14: 'pandoc: X.yaml: withBinaryFile: does not exist (…)'
    local missing = (ls[1] or ''):match('^pandoc: (.-%.ya?ml): withBinaryFile: does not exist')
    if missing then
      summary = 'defaults file no encontrado: ' .. missing
    end
    if res.code == 43 then
      ls = clean_tex(ls) -- D11, D12: BEFORE choosing the main line
      local _, better = tex_actions(main_text(ls, main_line(ls, 43)) or '', ls)
      summary = better or summary -- D13
    end
  end

  return { ok = false, summary = summary, items = errors(ls, res.code, summary), cancelled = false }
end

return M
