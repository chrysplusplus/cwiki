-- Marks module for the cwiki runtime
-- Date:       2026-12-28
-- Maintainer: chrysplusplus
-- License:    Public domain

local enum = require("cwiki.util").enum

local MarkType = enum {
  "Link",
  "Heading",
}

-- Create mark object:
--  • extid (int): unique identifier, typically from nvim_buf_set_extmark
--  • type_ (MarkType): type of the mark
--  • t (table): mark data
local function mark_new(extid, type_, t)
  local t = t or {}
  t.id = extid
  t.type = type_
  return t
end

-- Create mark data storage:
--  • bufnr (int): The buffer the storage refers to
local function mark_store_new(bufnr)
  return {
    bufnr       = assert(bufnr),
    data        = {},
  }
end

local NAMESPACE_IDENTIFIER = "cwiki" -- not exported
local _ns

-- Return the nvim api namespace for the plugin
local function namespace()
  _ns = _ns or vim.api.nvim_create_namespace(NAMESPACE_IDENTIFIER) -- _ns in file scope
  return _ns
end

local PAT_LINK          = "%[[^]\n]*%]%(([^)\n]*)%)"
local PAT_LINK_AT_START = "^"..PAT_LINK

-- Link predicate
--
-- Return nil, or (match length, link text match)
local function valid_link_p(text)
  if type(text) ~= "string" then return nil end
  local success, match_len, link_text = text:find(PAT_LINK_AT_START)
  if success then return match_len, link_text end
  return nil
end

local PAT_HEADING_AT_START_1_1 = "^(#) ([^\n]+)"
local PAT_HEADING_AT_START_2_1 = "^(##) ([^\n]+)"
local PAT_HEADING_AT_START_3_1 = "^(###) ([^\n]+)"
local PAT_HEADING_AT_START_4_1 = "^(####) ([^\n]+)"
local PAT_HEADING_AT_START_5_1 = "^(#####) ([^\n]+)"
local PAT_HEADING_AT_START_6_1 = "^(######) ([^\n]+)"
local PAT_HEADING_AT_START_1_2 = "^([^\n]+)\n(%=%=%=)%=*"
local PAT_HEADING_AT_START_2_2 = "^([^\n]+)\n(%-%-%-)%=*"

-- Heading predicate
--
-- Return nil, or (match length (2-tuple), marker match, text match)
local function valid_heading_p(text)
  if type(text) ~= "string" then return nil end
  local success, match_len, marker, heading_text = text:find(PAT_HEADING_AT_START_1_1)
  if success then return {0, match_len}, marker, heading_text end
  local success, match_len, marker, heading_text = text:find(PAT_HEADING_AT_START_2_1)
  if success then return {0, match_len}, marker, heading_text end
  local success, match_len, marker, heading_text = text:find(PAT_HEADING_AT_START_3_1)
  if success then return {0, match_len}, marker, heading_text end
  local success, match_len, marker, heading_text = text:find(PAT_HEADING_AT_START_4_1)
  if success then return {0, match_len}, marker, heading_text end
  local success, match_len, marker, heading_text = text:find(PAT_HEADING_AT_START_5_1)
  if success then return {0, match_len}, marker, heading_text end
  local success, match_len, marker, heading_text = text:find(PAT_HEADING_AT_START_6_1)
  if success then return {0, match_len}, marker, heading_text end
  local success, _, heading_text, marker = text:find(PAT_HEADING_AT_START_1_2)
  if success then return {1, #marker}, marker, heading_text end
  local success, _, heading_text, marker = text:find(PAT_HEADING_AT_START_2_2)
  if success then return {1, #marker}, marker, heading_text end
  return nil
end

-- Return the heading level corresponding to the received marker
local function heading_level_from_marker(marker)
  return ({
    ["#"]      = 1, ["==="]    = 1,
    ["##"]     = 2, ["---"]    = 2,
    ["###"]    = 3, ["####"]   = 4,
    ["#####"]  = 5, ["######"] = 6,
  })[marker]
end

-- Scan region for marks and add any untracked marks to the store; return an
-- array of {position, mark}
--
-- Parameters:
--  • store (mark store): see mark_store_new()
--  • reg_start_row (int): start row of region, 0-indexed
--  • reg_end_row (int): end row of region, 0-indexed, exclusive
local function scan_marks_in_region(store, reg_start_row, reg_end_row)
  local bufnr = store and store.bufnr
  if not bufnr or not vim.api.nvim_buf_is_loaded(bufnr) then return {} end

  local ns = namespace()
  local discovered_marks = {}

  local lines = vim.api.nvim_buf_get_lines(bufnr, reg_start_row, reg_end_row, 0)
  for i,line in ipairs(lines) do
    local row = reg_start_row + i - 1
    do -- discover heading marks
      local next_line = lines[i + 1]
      local line_pair = next_line and (line .. "\n" .. next_line) or line
      local is_valid_heading = valid_heading_p(line_pair)
      local existing_extids = vim.api.nvim_buf_get_extmarks(bufnr, ns, {row,0}, {row,0}, {})
      if is_valid_heading and #existing_extids == 0 then
        local extid = vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, {})
        local mark = mark_new(extid, MarkType.Heading)
        store.data[extid] = mark
        discovered_marks[#discovered_marks + 1] = { {row,0}, mark }
      end
    end

    do -- discovering link marks
      local first, last = line:find(PAT_LINK)
      while first do
        local existing_extids = vim.api.nvim_buf_get_extmarks(bufnr, ns, {row, first - 1}, {row, first - 1}, {})
        if #existing_extids == 0 then
          local col = first - 1
          local extid = vim.api.nvim_buf_set_extmark(bufnr, ns, row, col, { end_row = row, end_col = last - 1, })
          local mark = mark_new(extid, MarkType.Link)
          store.data[extid] = mark
          discovered_marks[#discovered_marks + 1] = { {row,col}, mark }
        end
        first, last = line:find(PAT_LINK, last)
      end
    end
  end

  return discovered_marks
end

-- Find the next mark AFTER the received position; return (pos, mark)
--
-- Parameters:
--  • store (mark store): see mark_store_new()
--  • pos {int, int}: row and col in an array, both 0-indexed
--  • flags (table?):
--    • reverse (bool): Reverse search direction; default false
local function next_mark(store, pos, flags)
  local flags = flags or {}
  local search_end = flags.reverse and {0,0} or {-1,-1}

  local bufnr = store and store.bufnr
  if not bufnr or not vim.api.nvim_buf_is_loaded(bufnr) then return nil end

  local ns = namespace()
  local first, second = unpack(vim.api.nvim_buf_get_extmarks(bufnr, ns, pos, search_end, { limit = 2 }))
  if not first then return nil end

  local id
  local extid, testrow, testcol = unpack(first)
  local row, col = unpack(pos)
  if testrow ~= row or testcol ~= col then
    id = extid
  else
    id = second and second[1]
  end

  if not id then return nil end

  local pos = vim.api.nvim_buf_get_extmark_by_id(bufnr, ns, id, {})
  if not pos then return nil end

  local mark = store.data[id]

  if not mark then return nil end
  return pos, mark
end

-- Iterator: on each step, return the result of next_mark
local function iter_marks(store, start_pos)
  return next_mark, store, start_pos
end

-- Iterator: on each step, return the result of next_mark with the reverse flag
-- set
local function iter_marks_reverse(store, start_pos)
  return function(store, start_pos) return next_mark(store, start_pos, { reverse = true }) end, store, start_pos
end

-- Return heading text pointed to by the mark with the received id
local function find_heading_text_at_mark(store, id)
  local bufnr = store and store.bufnr
  if not bufnr or not vim.api.nvim_buf_is_loaded(bufnr) then return nil end

  local mark = store.data[id]
  if not mark or mark.type ~= MarkType.Heading then return nil end

  local row, _, details = unpack(vim.api.nvim_buf_get_extmark_by_id(bufnr, namespace(), id, { details = true }))
  if not row then return nil end
  local lines = vim.api.nvim_buf_get_lines(bufnr, row, row + 2, 0)
  return table.concat(lines, "\n", 1, 2)
end

-- Return the heading level at the mark with the received id
local function find_heading_level_at_mark(store, id)
  local text = find_heading_text_at_mark(store, id)
  local _, marker = valid_heading_p(text)
  return heading_level_from_marker(marker)
end

-- Return link text pointed to by the mark with the received id
local function find_link_text_at_mark(store, id)
  local bufnr = store and store.bufnr
  if not bufnr or not vim.api.nvim_buf_is_loaded(bufnr) then return nil end

  local mark = store.data[id]
  if not mark or mark.type ~= MarkType.Link then return nil end

  local row, col, details = unpack(vim.api.nvim_buf_get_extmark_by_id(bufnr, namespace(), id, { details = true }))
  if not row then return nil end
  local line = unpack(vim.api.nvim_buf_get_lines(bufnr, row, row + 1, 0))
  if not line then return nil end
  return line:sub(col + 1, details.end_col and details.end_col + 1 or -1)
end

-- Find marks that no longer point to valid syntax and remove them, both from
-- the received store and through the api; return an array of removed marks, or
-- an error
local function remove_used_marks(store)
  local bufnr = store and store.bufnr
  if not bufnr or not vim.api.nvim_buf_is_loaded(bufnr) then return nil, "buffer is not loaded" end

  local removed_marks = {}
  for _,m in pairs(store.data) do
    if m.type == MarkType.Heading and not valid_heading_p(find_heading_text_at_mark(store, m.id)) then
      removed_marks[#removed_marks + 1] = m
    elseif m.type == MarkType.Link and not valid_link_p(find_link_text_at_mark(store, m.id)) then
      removed_marks[#removed_marks + 1] = m
    end

    -- technically there should be some code here that removes duplicate
    -- extmarks at a position, which could happen if a lot of links and
    -- headings are written and deleted without anything resetting the buffer
    -- state; it would be a very gradual leak of mark ids, and therefore
    -- memory, but it's such a remote possibility that I'm writing this comment
    -- to explain the scenario rather than writing code to handle the scenario
  end

  local ns = namespace()
  for _,m in ipairs(removed_marks) do
    vim.api.nvim_buf_del_extmark(bufnr, ns, m.id)
    store.data[m.id] = nil
  end

  return removed_marks
end

-- Exports
local M = {}

M.PAT_HEADING_AT_START_1_1 = PAT_HEADING_AT_START_1_1
M.PAT_HEADING_AT_START_1_2 = PAT_HEADING_AT_START_1_2
M.PAT_HEADING_AT_START_2_1 = PAT_HEADING_AT_START_2_1
M.PAT_HEADING_AT_START_2_2 = PAT_HEADING_AT_START_2_2
M.PAT_HEADING_AT_START_3_1 = PAT_HEADING_AT_START_3_1
M.PAT_HEADING_AT_START_4_1 = PAT_HEADING_AT_START_4_1
M.PAT_HEADING_AT_START_5_1 = PAT_HEADING_AT_START_5_1
M.PAT_HEADING_AT_START_6_1 = PAT_HEADING_AT_START_6_1
M.PAT_LINK                 = PAT_LINK
M.PAT_LINK_AT_START        = PAT_LINK_AT_START

M.MarkType = MarkType

M.find_heading_level_at_mark = find_heading_level_at_mark
M.find_heading_text_at_mark  = find_heading_text_at_mark
M.find_link_text_at_mark     = find_link_text_at_mark
M.heading_level_from_marker  = heading_level_from_marker
M.iter_marks                 = iter_marks
M.iter_marks_reverse         = iter_marks_reverse
M.mark_new                   = mark_new
M.mark_store_new             = mark_store_new
M.namespace                  = namespace
M.next_mark                  = next_mark
M.remove_used_marks          = remove_used_marks
M.scan_marks_in_region       = scan_marks_in_region
M.valid_heading_p            = valid_heading_p
M.valid_link_p               = valid_link_p

return M

