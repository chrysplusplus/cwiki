-- Utility features to extend the language
-- author: chrysplusplus

local M = {}

-- Collect an array of key-value pairs into an iterator
function M.collect_pairs(arr)
  local i = 0
  return function ()
    i = i + 1
    while arr[i] and type(arr[i]) ~= "table" do
      i = i + 1
    end
    if arr[i] then return unpack(arr[i])
    else return end
  end
end

-- Collect an array of key-value pairs into a table
function M.collect_table(arr)
  local ret = {}
  for k, v in M.collect_pairs(arr) do
    ret[k] = v
  end
  return ret
end

-- Return linenr, colnr, line for the cursor in the window of the received
-- win_id
function M.cursor_line(winid)
  local winid = winid or 0
  local _, linenr, colnr = unpack(vim.fn.getcurpos(winid))
  local bufnr = vim.fn.winbufnr(winid)
  local line = vim.api.nvim_buf_get_lines(bufnr, linenr - 1, linenr, 0)[1]
  return linenr, colnr, line
end

-- Debug assert
if DEBUG then
  M.dassert = assert
else
  M.dassert = function (...) return ... end
end

-- Return a function that calls the received function with the received arguments
function M.defer(fn, ...)
  local fargs = { ... }
  return function ()
    return fn(unpack(fargs))
  end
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

-- Iterate over the elements of an array
function M.elements_of(arr)
  local i = 0
  return function ()
    i = i + 1
    return arr[i]
  end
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

-- Return a table of index-element pairs from array
function M.enumerate_array(arr)
  local ret = {}
  for i = 1, #arr do
    ret[i] = { i, arr[i] }
  end
  return ret
end

-- Accumulatively apply fn for each element of the received iterator, starting
-- with a seed value
function M.fold(iter, fn, seed)
  local acc = seed
  for _,e in iter() do
    acc = fn(e, acc)
  end
  return acc
end

-- Apply fn on each element of the received array
--  • NOTE: I may be removing this one
function M.foreach(arr, fn)
  for _,e in ipairs(arr) do
    fn(e)
  end
end

local function _ipairs_reverse_next(t, i)
  local i = i - 1
  if i <= 0 then return nil end
  return i, t[i]
end

-- Iterator: ipairs in reverse
function M.ipairs_reverse(arr)
  return _ipairs_reverse_next, arr, #arr + 1
end

-- Return resolved, absolute path
function M.resolve_path(path)
  return vim.fs.abspath(vim.fs.normalize(path))
end

-- Yield transformed iteration as an array
function M.transform(iter, trans)
  local ret = {}
  for o in iter() do
    ret[#ret + 1] = trans(o)
  end
  return ret
end

-- Yield transformed array
function M.transform_array(arr, trans)
  return M.transform(M.defer(M.elements_of, arr), trans)
end

-- Return a predicate function that tests against the received type
function M.typep(t)
  return function (o)
    return type(o) == t and o or nil
  end
end

-- Type predicates
M.stringp    = M.typep "string"
M.numberp    = M.typep "number"
M.tablep     = M.typep "table"
M.functionp  = M.typep "function"

return M

