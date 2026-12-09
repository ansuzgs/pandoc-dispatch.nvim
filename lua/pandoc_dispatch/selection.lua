-- selection.lua — a range of lines of the document as pandoc's stdin. PURE
-- module: no vim, io, os or require.
--
-- A selection without the document's YAML block loses its title,
-- bibliography, lang…, so the block is prepended; map() undoes the shift
-- for the lines pandoc reports.
--
-- Contract (every rule has at least one case in tests/unit/test_selection.lua):
--
--   Y1  slice(lines, first, last) → sel = { lines, first, last, yaml }.
--       If the document starts with a YAML block (line 1 is '---', closed
--       by a later '---' or '...') and first is AFTER the block, the
--       block's lines are prepended to lines[first..last]; yaml = how many.
--   Y2  If the range touches the block, or there is no block (or it is
--       never closed), nothing is prepended: yaml = 0.
--   Y3  map(sel, n), n a line of what pandoc read: n <= yaml → n (the
--       block is at the top of the document, same numbers); otherwise
--       n - yaml + first - 1.
--   Y4  first < 1, last > #lines or first > last → nil, err with the range.
--   Y5  slice(lines, first, last, extra), extra a list of { first, last }
--       (the definitions sections.needed finds): after lines[first..last],
--       for each one a blank line and its lines, in the order given; sel
--       gets extra = list of { first, last, at }, at being the line of what
--       pandoc reads where it starts. Without extra, or with an empty one,
--       sel is as in Y1 (no extra field). An invalid range in extra → nil,
--       err with that range.
--   Y6  map(sel, n), n inside an added definition → its line in the
--       document; the blank line before one → the definition's first
--       line; after the last one, counted from the last one.
--   Y7  slice(lines, first, last, extra, blank), blank a list of
--       { first, last } inside first..last (sections.unused): those lines
--       are sent as blank lines, so the numbering does not change and map
--       is as without blank. A range of blank outside first..last → nil,
--       err with that range.
--   slice modifies none of its arguments.

local M = {}

-- Last line of the YAML block that opens the document, or nil.
local function yaml_end(lines)
  if lines[1] ~= '---' then
    return nil
  end
  for i = 2, #lines do
    if lines[i] == '---' or lines[i] == '...' then
      return i
    end
  end
  return nil -- never closed: not a YAML block
end

---@class pd.Selection
---@field lines string[]  -- what pandoc reads: the YAML block (if prepended) and the range
---@field first integer
---@field last integer
---@field yaml integer    -- how many lines were prepended (0 if none)
---@field extra? { first: integer, last: integer, at: integer }[] -- Y5: definitions appended

local function invalid(first, last, n)
  return ('invalid range %d-%d: the document has %d lines'):format(first, last, n)
end

-- Y1, Y2, Y4, Y5, Y7. Modifies none of its arguments.
---@param lines string[]
---@param first integer
---@param last integer
---@param extra? integer[][] ranges { first, last } to append (sections.needed)
---@param blank? integer[][] ranges { first, last } of the range to send blank (Y7)
---@return pd.Selection|nil
---@return string|nil err
function M.slice(lines, first, last, extra, blank)
  if first < 1 or last > #lines or first > last then
    return nil, invalid(first, last, #lines)
  end
  for _, e in ipairs(extra or {}) do
    if e[1] < 1 or e[2] > #lines or e[1] > e[2] then
      return nil, invalid(e[1], e[2], #lines)
    end
  end
  local blanked = {}
  for _, b in ipairs(blank or {}) do
    if b[1] < first or b[2] > last or b[1] > b[2] then
      return nil, invalid(b[1], b[2], #lines)
    end
    for i = b[1], b[2] do
      blanked[i] = true
    end
  end
  local out = {}
  local yend = yaml_end(lines)
  local yaml = 0
  if yend and first > yend then -- Y1
    for i = 1, yend do
      out[#out + 1] = lines[i]
    end
    yaml = yend
  end
  for i = first, last do
    out[#out + 1] = blanked[i] and '' or lines[i] -- Y7
  end
  local sel = { lines = out, first = first, last = last, yaml = yaml }
  if extra and #extra > 0 then -- Y5
    sel.extra = {}
    for _, e in ipairs(extra) do
      out[#out + 1] = ''
      sel.extra[#sel.extra + 1] = { first = e[1], last = e[2], at = #out + 1 }
      for i = e[1], e[2] do
        out[#out + 1] = lines[i]
      end
    end
  end
  return sel
end

-- Y3, Y6: line n of what pandoc read → line of the document.
---@param sel pd.Selection
---@param n integer
---@return integer
function M.map(sel, n)
  if n <= sel.yaml then
    return n
  end
  if not sel.extra or n <= sel.yaml + sel.last - sel.first + 1 then
    return n - sel.yaml + sel.first - 1
  end
  -- Y6: inside the definitions appended, or the blank line before one.
  local e
  for _, x in ipairs(sel.extra) do
    e = x
    if n < x.at then
      return x.first
    elseif n <= x.at + x.last - x.first then
      return x.first + n - x.at
    end
  end
  return e.last + n - (e.at + e.last - e.first) -- after the end
end

return M
