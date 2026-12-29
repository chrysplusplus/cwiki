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
--  • type_ (MarkType): type of the mark
--  • t (table): mark data
local function mark_new(type_, t)
  local t = t or {}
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
local PAT_HEADING_AT_START_1_2 = "^([^\n]+)\n(%=)%=%=+"
local PAT_HEADING_AT_START_2_2 = "^([^\n]+)\n(%-)%-%-+"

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
    ["#"]      = 1, ["="]      = 1,
    ["##"]     = 2, ["-"]      = 2,
    ["###"]    = 3, ["####"]   = 4,
    ["#####"]  = 5, ["######"] = 6,
  })[marker]
end

-- Scan region for marks and add any untracked marks to the store; return an
-- array of new mark ids, or error string
--
-- Parameters:
--  • store (mark store): see mark_store_new()
--  • reg_start_row (int): start row of region, 0-indexed
--  • reg_end_row (int): end row of region, 0-indexed, exclusive
local function scan_marks_in_region(store, reg_start_row, reg_end_row)
  local bufnr = store and store.bufnr
  if not bufnr or not vim.api.nvim_buf_is_loaded(bufnr) then return nil, "buffer is not loaded" end

  local ns = namespace()
  local discovered_marks = {}

  local lines = vim.api.nvim_buf_get_lines(bufnr, reg_start_row, reg_end_row, 0)
  for i,line in ipairs(lines) do
    local row = reg_start_row + i - 1
    do -- discover heading marks
      local next_line = lines[i + 1]
      local line_pair = next_line and (line .. "\n" .. next_line) or line
      local match_len = valid_heading_p(line_pair)
      local existing_extids = vim.api.nvim_buf_get_extmarks(bufnr, ns, {row,0}, {row,0}, {})
      if match_len and #existing_extids == 0 then
        local extid = vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, { end_row = row + match_len[1], end_col = match_len[2] })
        store.data[extid] = mark_new(MarkType.Heading)
        discovered_marks[#discovered_marks + 1] = extid
      end
    end

    do -- discovering link marks
      local first, last = line:find(PAT_LINK)
      while first do
        local existing_extids = vim.api.nvim_buf_get_extmarks(bufnr, ns, {row, first - 1}, {row, first - 1}, {})
        if #existing_extids == 0 then
          local extid = vim.api.nvim_buf_set_extmark(bufnr, ns, row, first - 1, { end_row = row, end_col = last - 1, })
          store.data[extid] = mark_new(MarkType.Link)
          discovered_marks[#discovered_marks + 1] = extid
        end
        first, last = line:find(PAT_LINK, last)
      end
    end
  end

  return discovered_marks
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

M.heading_level_from_marker = heading_level_from_marker
M.mark_new                  = mark_new
M.mark_store_new            = mark_store_new
M.namespace                 = namespace
M.scan_marks_in_region      = scan_marks_in_region
M.valid_heading_p           = valid_heading_p
M.valid_link_p              = valid_link_p

return M

