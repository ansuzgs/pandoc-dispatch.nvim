-- sections.lua — the sections of a Markdown document, by its headings.
-- PURE module: no vim, io, os or require.
--
-- A section is a range that computes itself: from a heading to the line
-- before the next heading of the same or a higher level. It is found again
-- by its id, which does not change when lines move.
--
-- Contract (every rule has at least one case in tests/unit/test_sections.lua):
--
--   M1  headings(lines) → list of { lnum, level, title, id } in document
--       order. find(lines, lnum) → sec = { first, last, level, title, id }:
--       the section of the closest heading at or above lnum, with its
--       subsections; last is the line before the next heading of level
--       <= its level, or the last line of the document.
--   M2  Headings, as pandoc's markdown reads them (the integration suite
--       checks them against the real pandoc, A8):
--       - ATX: 1–6 '#' at the start of the line (no indentation) then a
--         space or the end of the line. A closing run of '#' is not part
--         of the title, even attached ('# C# y F#' → 'C# y F'). '#tag'
--         (no space) is not a heading.
--       - setext: a line of text followed by '===…' (level 1) or '---…'
--         (level 2), the underline not indented; the heading starts at
--         the text line. The underline wins: '# A' over '---' is a
--         level-2 heading titled '# A'.
--       - An attribute block '{…}' at the end ('{-}', '{.unnumbered}',
--         '{#id .class}') is not part of the title.
--       - Only at the start of a block: at the start of the document, or
--         after a blank line, a heading, a fenced code block or a YAML
--         block. Never after a line of a paragraph (pandoc's
--         blank_before_header).
--       - Never inside a fenced code block: ``` or ~~~, indented at most
--         3 spaces, closed by a fence of the same character at least as
--         long. A fence that is never closed opens no block.
--       - Never inside a YAML block: '---' at the start of a block (the
--         document's or a later one) followed by a non-blank line, up to
--         '---' or '...'. Never closed: not a block. So '---' right after
--         '---' is an empty block, not a setext heading.
--   M3  lnum before the first heading (the YAML block of the document is
--       too) or out of the document → nil, err that names the line.
--   M4  id: the '#id' of the attribute block, else pandoc's auto
--       identifier: link targets removed, lowercase (ASCII and Latin-1
--       letters), spaces → '-', only letters, digits, '_', '-' and '.'
--       kept, everything before the first letter removed, 'section' if
--       nothing is left. A repeated id gets '-1', '-2'… in document order.
--   M5  find_by_id(lines, id) → sec of the heading with that id, or nil,
--       err 'section not found: <id>'.
--   No function modifies its arguments.

local M = {}

-- M4: lowercase, ASCII and Latin-1 (UTF-8 C3 80–9E → C3 A0–BE, except ×).
local function lower(s)
  return (s:lower():gsub('\195([\128-\158])', function(c)
    if c == '\151' then
      return '\195' .. c
    end
    return '\195' .. string.char(c:byte() + 32)
  end))
end

-- M4: a UTF-8 character that counts as a letter: Latin-1 letters (but × ÷),
-- the other 2-byte scripts (Latin Extended, Greek, Cyrillic…) and 3/4-byte
-- characters outside General Punctuation and the symbol blocks (E2).
local function is_letter(ch)
  if #ch == 1 then
    return ch:match('%a') ~= nil
  end
  local lead = ch:byte(1)
  if lead == 0xC3 then
    return ch ~= '\195\151' and ch ~= '\195\183'
  end
  return (lead >= 0xC4 and lead <= 0xDF) or (lead >= 0xE0 and lead ~= 0xE2)
end

-- M4: pandoc's auto identifier.
local function auto_id(title)
  local s = title:gsub('%[([^%]]*)%]%b()', '%1') -- links: their text
  s = lower(s):gsub('%s+', '-')
  local kept = {}
  for ch in s:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
    if (#ch == 1 and ch:match('[%w_%-%.]')) or (#ch > 1 and is_letter(ch)) then
      kept[#kept + 1] = ch
    end
  end
  -- Everything before the first letter goes.
  local first
  for i, ch in ipairs(kept) do
    if is_letter(ch) then
      first = i
      break
    end
  end
  local id = first and table.concat(kept, '', first) or ''
  return id ~= '' and id or 'section'
end

-- M2: the line that closes a YAML block opened at line i ('---' followed by
-- a non-blank line), or nil if it is not one. The block that opens the
-- document is one more: line 1 is the start of a block.
local function yaml_close(lines, i)
  if lines[i] ~= '---' or not (lines[i + 1] or ''):match('%S') then
    return nil
  end
  for j = i + 1, #lines do
    if lines[j] == '---' or lines[j] == '...' then
      return j
    end
  end
  return nil
end

-- M2: whether l closes a fence opened with run.
local function closes(l, run)
  local close = l:match('^ ? ? ?([`~]+)%s*$')
  return close ~= nil and close:sub(1, 1) == run:sub(1, 1) and #close >= #run
    and not close:find('[^' .. run:sub(1, 1) .. ']')
end

-- M2: whether the fence opened at line i with run is ever closed.
local function closed_after(lines, i, run)
  for j = i + 1, #lines do
    if closes(lines[j], run) then
      return true
    end
  end
  return false
end

-- M2, M4: title and explicit id of a heading's raw text.
local function parse(raw, atx)
  local s = raw:match('^%s*(.-)%s*$')
  local attrs
  local before, block = s:match('^(.-)%s*(%b{})$')
  if block then
    s, attrs = before, block
  end
  if atx then
    s = s:gsub('%s*#+$', '')
  end
  return s, attrs and attrs:match('#([^%s}]+)')
end

---@class pd.Heading
---@field lnum integer   -- its first line (the text line of a setext heading)
---@field level integer  -- 1–6
---@field title string   -- without the '#', the closing run or the attributes
---@field id string

---@class pd.Section
---@field first integer
---@field last integer
---@field level integer
---@field title string
---@field id string

-- M1, M2: the headings, in order.
---@param lines string[]
---@return pd.Heading[]
function M.headings(lines)
  local out, used = {}, {}
  local i = 1
  -- At the start of a block (M2): where a heading or a YAML block may begin.
  local blank_before = true
  local fence -- the opening run while inside a fenced code block
  while i <= #lines do
    local l = lines[i]
    local step = 1
    if fence then
      if closes(l, fence) then
        fence = nil
        blank_before = true -- the block is over
      end
    else
      local run = l:match('^ ? ? ?(```+)') or l:match('^ ? ? ?(~~~+)')
      if run and not closed_after(lines, i, run) then
        run = nil -- never closed: not a fence
      end
      local level, raw, atx
      local yaml = blank_before and not run and yaml_close(lines, i)
      if run then
        fence = run
      elseif yaml then
        step = yaml - i + 1 -- metadata, not headings
      elseif blank_before then
        -- The underline first: '# A' over '---' is setext (M2).
        local under = lines[i + 1] or ''
        if l:match('%S') and under:match('^=+%s*$') then
          level, raw, step = 1, l, 2
        elseif l:match('%S') and under:match('^%-+%s*$') then
          level, raw, step = 2, l, 2
        else
          local hashes, rest = l:match('^(#+)(.*)$')
          if hashes and #hashes <= 6 and (rest == '' or rest:match('^%s')) then
            level, raw, atx = #hashes, rest, true
          end
        end
      end
      if level then
        local title, id = parse(raw, atx)
        if not id then
          id = auto_id(title)
          if used[id] then
            local n = 1
            while used[id .. '-' .. n] do
              n = n + 1
            end
            id = id .. '-' .. n
          end
        end
        used[id] = true
        out[#out + 1] = { lnum = i, level = level, title = title, id = id }
        blank_before = true
      elseif yaml then
        blank_before = true
      else
        -- A blank line ends the paragraph; the fence's opening line and a
        -- line of text do not start a block for the next one.
        blank_before = not run and not l:match('%S')
      end
    end
    i = i + step
  end
  return out
end

-- M1: the section of heading number k, in a document of n lines.
---@param hs pd.Heading[]
---@param k integer
---@param n integer
---@return pd.Section
local function section(hs, k, n)
  local h = hs[k]
  local last = n
  for j = k + 1, #hs do
    if hs[j].level <= h.level then
      last = hs[j].lnum - 1
      break
    end
  end
  return { first = h.lnum, last = last, level = h.level, title = h.title, id = h.id }
end

-- M1, M3: the section around line lnum.
---@param lines string[]
---@param lnum integer
---@return pd.Section|nil
---@return string|nil err
function M.find(lines, lnum)
  if lnum < 1 or lnum > #lines then
    return nil, ('line %d is outside the document'):format(lnum)
  end
  -- The YAML block comes before the first heading: the error below.
  local hs = M.headings(lines)
  local k
  for j, h in ipairs(hs) do
    if h.lnum > lnum then
      break
    end
    k = j
  end
  if not k then
    return nil, ('no section at line %d: it comes before the first heading'):format(lnum)
  end
  return section(hs, k, #lines)
end

-- M5: the section of the heading with that id, wherever it is now.
---@param lines string[]
---@param id string
---@return pd.Section|nil
---@return string|nil err
function M.find_by_id(lines, id)
  local hs = M.headings(lines)
  for k, h in ipairs(hs) do
    if h.id == id then
      return section(hs, k, #lines)
    end
  end
  return nil, 'section not found: ' .. id
end

return M
