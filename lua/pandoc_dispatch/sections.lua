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
--   M6  needed(lines, first, last) → list of { first, last }, in document
--       order: the definitions outside lines first..last that those lines
--       use, and those that the definitions added use, and so on. pandoc
--       does not find a note or a link reference whose definition is not
--       in what it reads, and leaves '[^1]' as text, without a warning;
--       adding every definition instead would make it warn about each one
--       not used.
--       - Definitions: a note '[^label]:' or a link reference '[label]:',
--         indented at most 3 spaces, at the start of a block (M2), or
--         unindented on the line after the first paragraph of a note or
--         after a link reference. Never inside a fenced code block or a
--         YAML block, nor in the middle of a paragraph.
--       - A note goes on with the non-blank lines after it, up to one
--         that starts a definition, and then, after blank lines, with
--         each block that starts indented 4 spaces or a tab (its
--         paragraphs), including the non-blank lines that follow it. A
--         link reference goes on with the non-blank indented lines after
--         it (its URL or title on the next line).
--       - Uses: in the lines of the range, except those of its unused
--         definitions (M7), and in the definitions kept. '[^label]' for a
--         note, label as written; for a link, any
--         '[text]' whose text is a label, case and runs of spaces ignored
--         ('[t][ref]', '[ref][]' and '[ref]'). Not inside inline code
--         (backticks) or a fenced code block, and the label of a
--         definition is not a use. Lines indented 4 spaces outside a note
--         (an indented code block) count as text.
--       - Only definitions with all their lines outside first..last; for a
--         label defined more than once, all of them.
--       - A range partly outside the document: its lines that exist.
--   M7  unused(lines, first, last) → list of { first, last }, in document
--       order: the definitions with all their lines inside first..last
--       that neither the rest of the range nor the definitions kept (in
--       the range or added by M6) use. pandoc would warn of each unused
--       note: the notes at the end of a document are in its last section.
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

-- M6: a definition at the start of line l: '^label' for a note, the
-- normalized label for a link reference; nil if none.
local function def_key(l)
  local note = l:match('^ ? ? ?%[%^([^%]]+)%]:')
  if note then
    return '^' .. note
  end
  local label = l:match('^ ? ? ?%[([^%]%^][^%]]*)%]:')
  return label and lower(label):gsub('%s+', ' '):match('^%s*(.-)%s*$')
end

-- M6: the last line of the note that starts at line i.
local function note_end(lines, i)
  local j = i
  -- Its first paragraph: up to a definition at the start of a line.
  while lines[j + 1] and lines[j + 1]:match('%S') and not (lines[j + 1]:match('^%[') and def_key(lines[j + 1])) do
    j = j + 1
  end
  -- Its other blocks: after blank lines, indented 4 spaces or a tab.
  while true do
    local k = j + 1
    while lines[k] and not lines[k]:match('%S') do
      k = k + 1
    end
    if k == j + 1 or not lines[k] or not (lines[k]:match('^    ') or lines[k]:match('^\t')) then
      return j
    end
    j = k
    while lines[j + 1] and lines[j + 1]:match('%S') do
      j = j + 1
    end
  end
end

-- M6: the last line of the link reference that starts at line i.
local function ref_end(lines, i)
  local j = i
  while lines[j + 1] and lines[j + 1]:match('^%s+%S') do
    j = j + 1
  end
  return j
end

-- M6: the definitions of the document, { first, last, key }, and the
-- lines of code (fenced) or YAML, where nothing is a use.
local function definitions(lines)
  local heading_end = {}
  for _, h in ipairs(M.headings(lines)) do
    local under = lines[h.lnum + 1] or ''
    heading_end[h.lnum] = (under:match('^=+%s*$') or under:match('^%-+%s*$')) and h.lnum + 1 or h.lnum
  end
  local defs, code = {}, {}
  local blank_before, fence = true, nil
  local i = 1
  while i <= #lines do
    local l = lines[i]
    if fence then
      code[i] = true
      if closes(l, fence) then
        fence = nil
        blank_before = true
      end
      i = i + 1
    else
      local run = l:match('^ ? ? ?(```+)') or l:match('^ ? ? ?(~~~+)')
      if run and not closed_after(lines, i, run) then
        run = nil
      end
      local yaml = blank_before and not run and yaml_close(lines, i)
      local key = blank_before and not run and not yaml and def_key(l)
      if run then
        code[i], fence, blank_before = true, run, false
        i = i + 1
      elseif yaml then
        for j = i, yaml do
          code[j] = true
        end
        blank_before = true
        i = yaml + 1
      elseif key then
        local last = key:sub(1, 1) == '^' and note_end(lines, i) or ref_end(lines, i)
        defs[#defs + 1] = { first = i, last = last, key = key }
        blank_before = true -- the next definition may follow at once
        i = last + 1
      elseif heading_end[i] then
        blank_before = true
        i = heading_end[i] + 1
      else
        blank_before = not l:match('%S')
        i = i + 1
      end
    end
  end
  return defs, code
end

-- M6: the keys used by lines a..b (but those in skip), into keys.
local function uses(lines, a, b, code, starts, keys, skip)
  for i = math.max(a, 1), math.min(b, #lines) do
    if not code[i] and not (skip and skip[i]) then
      local l = lines[i]:gsub('(`+).-%1', '') -- inline code
      if starts[i] then
        l = l:gsub('^ ? ? ?%[[^%]]*%]:', '', 1) -- its own label
      end
      for note in l:gmatch('%[%^([^%]]+)%]') do
        keys['^' .. note] = true
      end
      for text in l:gmatch('%[([^%[%]]+)%]') do
        if text:sub(1, 1) ~= '^' then
          keys[lower(text):gsub('%s+', ' '):match('^%s*(.-)%s*$')] = true
        end
      end
    end
  end
end

-- M6, M7: the definitions kept, from the uses of the range without its
-- own definitions. Returns defs, kept (index → true), inside (index → true).
local function closure(lines, first, last)
  local defs, code = definitions(lines)
  local starts, inside, skip = {}, {}, {}
  for k, d in ipairs(defs) do
    starts[d.first] = true
    if d.first >= first and d.last <= last then
      inside[k] = true
      for i = d.first, d.last do
        skip[i] = true
      end
    end
  end
  local keys, kept = {}, {}
  uses(lines, first, last, code, starts, keys, skip)
  local more = true
  while more do
    more = false
    for k, d in ipairs(defs) do
      if not kept[k] and keys[d.key] and (inside[k] or d.last < first or d.first > last) then
        kept[k] = true
        more = true
        uses(lines, d.first, d.last, code, starts, keys)
      end
    end
  end
  return defs, kept, inside
end

-- M6: the definitions outside first..last that it needs, in order.
---@param lines string[]
---@param first integer
---@param last integer
---@return integer[][]
function M.needed(lines, first, last)
  local defs, kept, inside = closure(lines, first, last)
  local out = {}
  for k, d in ipairs(defs) do
    if kept[k] and not inside[k] then
      out[#out + 1] = { d.first, d.last }
    end
  end
  return out
end

-- M7: the definitions inside first..last that nothing uses, in order.
---@param lines string[]
---@param first integer
---@param last integer
---@return integer[][]
function M.unused(lines, first, last)
  local defs, kept, inside = closure(lines, first, last)
  local out = {}
  for k, d in ipairs(defs) do
    if inside[k] and not kept[k] then
      out[#out + 1] = { d.first, d.last }
    end
  end
  return out
end

return M
