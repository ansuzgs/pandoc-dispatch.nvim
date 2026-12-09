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
--       summary = '1 warning' or 'N warnings'.
--   D5  Signal: code 124 → 'timed out' (vim.system's timeout); any
--       other code → 'cancelled', with items = {} (the user asked for it).
--   D6  Non-zero code, no signal; summary by code:
--         43 → 'LaTeX error'
--         47 → 'PDF engine not found'
--          6 → 'invalid option'
--          N → 'pandoc exited with code N'
--   D7  Items of an error (D5 timeout and D6):
--       - the first one is { type = 'E' } with the most useful stderr line:
--         with 43, the first that starts with '! ' (without the '! ');
--         otherwise, the first line. No lines → the summary.
--       - then, the remaining stderr lines as { type = '' }, in order,
--         without leading spaces and without repeating the one already
--         used in the first item.
--   D8  cancelled = true only in the 'cancelled' case of D5; false in all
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
--       - "File `X' not found" → "missing X: sudo dnf install 'tex(X)'
--         (TeX Live: tlmgr search --global --file X)"; summary 'missing X'.
--       - "babel Error: Unknown option 'L'" → "missing babel language L:
--         sudo dnf install 'tex(L.ldf)'"; summary 'missing language L'.
--       - "Undefined control sequence" → "unknown LaTeX command: see line
--         N of the .tex" (N from the first 'l.N …'; without it, without
--         "see line N"); summary 'unknown LaTeX command'.
--       - Always, the last one: 'export to LaTeX (key l) with the same
--         toggles to see the .tex'.
--       Order of the items: E, I actions, '' context.
--   D14 With any code: 'HasCallStack backtrace:' and everything after it
--       is Haskell noise and is dropped. "X: withBinaryFile: does
--       not exist" with X ending in .yaml/.yml → summary 'defaults file not
--       found: X'. (v0.2) Also without the 'pandoc: ' prefix and with X
--       without extension, as pandoc 3.14 writes it ('informe:
--       withBinaryFile…'): the plugin's input always exists (it was just
--       saved), so a missing file with no extension is the defaults file.
--   D15 (v0.2) Like D10 when pandoc read stdin (a selection): the E item
--       with 'at (line N, column M)', without a file, gets source = '',
--       lnum = N, col = M. init maps '' to the document (Z3).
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
  [6] = 'invalid option',
  [43] = 'LaTeX error',
  [47] = 'PDF engine not found',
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

local EXPORT_TEX = 'export to LaTeX (key l) with the same toggles to see the .tex'

-- D13: from the main line of a LaTeX error to what the user can do.
-- Returns the actions (the generic one always last) and a summary more
-- useful than 'LaTeX error', or nil if the error is not a known one.
---@param text string the main line, without '! '
---@param ls string[] the lines, already cleaned (to look for 'l.N')
---@return string[] actions
---@return string|nil summary
local function tex_actions(text, ls)
  local file = text:match("File `(.-)' not found")
  if file then
    return {
      ("missing %s: sudo dnf install 'tex(%s)' (TeX Live: tlmgr search --global --file %s)")
        :format(file, file, file),
      EXPORT_TEX,
    }, 'missing ' .. file
  end

  local lang = text:match("babel Error: Unknown option '(.-)'")
  if lang then
    return {
      ("missing babel language %s: sudo dnf install 'tex(%s.ldf)'"):format(lang, lang),
      EXPORT_TEX,
    }, 'missing language ' .. lang
  end

  if text:find('Undefined control sequence', 1, true) then
    local where
    for _, l in ipairs(ls) do
      where = where or l:match('^l%.(%d+)')
    end
    local action = 'unknown LaTeX command'
    if where then
      action = ('%s: see line %s of the .tex'):format(action, where)
    end
    return { action, EXPORT_TEX }, 'unknown LaTeX command'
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
  if not source then
    -- D15: the same from stdin (a selection), without a file name.
    lnum, col = text:match('at %(line (%d+), column (%d+)%)')
    source = lnum and '' or nil
  end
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
      summary = '1 warning'
    else
      summary = n .. ' warnings'
    end
    return { ok = true, summary = summary, items = items, cancelled = false }
  end

  -- D5: signals. Cancelling is not an error: there is nothing to show.
  local summary
  if res.signal ~= 0 then
    if res.code ~= 124 then
      return { ok = false, summary = 'cancelled', items = {}, cancelled = true } -- D8
    end
    summary = 'timed out'
  else
    -- D6
    summary = SUMMARY[res.code] or ('pandoc exited with code %d'):format(res.code)
    -- D14: 'pandoc: X.yaml: withBinaryFile: does not exist (…)'
    -- 3.0–3.7: 'pandoc: X.yaml: …'; 3.14: 'X: …', with the name as given.
    local name = (ls[1] or ''):gsub('^pandoc: ', ''):match('^(.-): withBinaryFile: does not exist')
    local missing = name and (name:match('%.ya?ml$') or not name:match('%.[^/]*$')) and name or nil
    if missing then
      summary = 'defaults file not found: ' .. missing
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
