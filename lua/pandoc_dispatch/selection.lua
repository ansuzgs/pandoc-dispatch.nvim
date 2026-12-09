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

-- Y1, Y2, Y4. Modifies none of its arguments.
---@param lines string[]
---@param first integer
---@param last integer
---@return pd.Selection|nil
---@return string|nil err
function M.slice(lines, first, last)
  if first < 1 or last > #lines or first > last then
    return nil, ('invalid range %d-%d: the document has %d lines'):format(first, last, #lines)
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
    out[#out + 1] = lines[i]
  end
  return { lines = out, first = first, last = last, yaml = yaml }
end

-- Y3: line n of what pandoc read → line of the document.
---@param sel pd.Selection
---@param n integer
---@return integer
function M.map(sel, n)
  if n <= sel.yaml then
    return n
  end
  return n - sel.yaml + sel.first - 1
end

return M
