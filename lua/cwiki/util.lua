-- Utility features to extend the language
-- author: chrysplusplus

local M = {}

-- Debug assert
if DEBUG then
  M.dassert = assert
else
  M.dassert = function (...) return ... end
end

-- Dump a table to a string
function M.dump_table(t, depth_limit)
  local depth_limit = depth_limit or -1
  local dump
  dump = function (n, depth, lines)
    for k, v in pairs(n) do
      local key_string
      if type(k) == "string" then
        key_string = k
      else
        key_string = string.format("[%s]", tostring(k))
      end

      if type(v) == "table" and depth == depth_limit then
        table.insert(lines, string.rep(" ", depth) .. key_string .. " = { ... }")
      elseif type(v) == "table" then
        table.insert(lines, string.rep(" ", depth) .. key_string .. " = {")
        lines = dump(v, depth + 2, lines)
        table.insert(lines, string.rep(" ", depth) .. "},")
      elseif type(v) == "string" then
        table.insert(lines, string.format("%s%s = \"%s\",", string.rep(" ", depth), key_string, v))
      else
        table.insert(lines, string.format("%s%s = %s,", string.rep(" ", depth), key_string, tostring(v)))
      end
    end
    return lines
  end

  local lines = {}
  table.insert(lines, "{")
  lines = dump(t, 2, lines)
  table.insert(lines, "}")
  return table.concat(lines, "\n")
end

-- Create an enum-like table, whose keys are the elements of the received array
--
-- Note: sets _val key to received array; sets _max key to the maximum value
-- for the purposes of iteration
function M.enum(t)
  local ret = {}
  local max = 0
  for i,v in ipairs(t) do
    ret[v] = i
    max = i
  end
  ret._val = t
  ret._max = max
  return ret
end

-- Return readable string of value in enum
function M.enum_to_string(enum, value)
  return enum._val[value]
end

-- Return the maximum value that can be represented by the received enum
function M.enum_max(enum)
  return enum._max
end

return M

