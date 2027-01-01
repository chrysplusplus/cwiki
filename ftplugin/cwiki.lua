-- Neovim filetype plugin for cwiki
-- Date:       2026-12-10
-- Maintainer: chrysplusplus
-- License:    Public domain

local bufnr = vim.api.nvim_get_current_buf()
local buffer_state = require("cwiki").buffer_states(bufnr, { create = true })
local ns = require("cwiki").ns()

-- Functions

-- Return the YAML header from the loaded buffer, or error
local function read_yaml_header_from_buffer()
  return require("cwiki").read_yaml_header(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, 0), "\n"))
end

local function heading_level_eq_p(store, mark, level)
  local marks = require("cwiki.marks")
  return mark.type == marks.MarkType.Heading and marks.find_heading_level_at_mark(store, mark.id) == level
end

local function heading_level_le_p(store, mark, level)
  local marks = require("cwiki.marks")
  return mark.type == marks.MarkType.Heading and marks.find_heading_level_at_mark(store, mark.id) <= level
end

local function heading_level_lt_p(store, mark, level)
  local marks = require("cwiki.marks")
  return mark.type == marks.MarkType.Heading and marks.find_heading_level_at_mark(store, mark.id) < level
end

local title_heading_p = function(store, mark) return heading_level_eq_p(store, mark, 1) end

-- Initialisation steps
do -- load wiki data and page type
  -- buffer_state.wiki_path is typically set by the bufread autocmd
  local wiki, err = require("cwiki").load_wiki{ path = buffer_state.wiki_path }
  if err then
    vim.print(err)
  else
    buffer_state.wiki = wiki
  end

  local page_type = wiki.pages[vim.api.nvim_buf_get_name(bufnr)]
  buffer_state.page_type = page_type and page_type.type or CWIKI_PAGE_TYPE_NORMAL
end

do -- read page data
  local data, err = read_yaml_header_from_buffer()
  if err then
    vim.print(err)
  elseif data then
    buffer_state.data = data
  end
end

do -- marks scan
  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
  local marks = require("cwiki.marks")
  buffer_state.marks = marks.mark_store_new(bufnr)
  marks.scan_marks_in_region(buffer_state.marks, 0, -1)
end

do -- goto title heading, if it exists
  local title_pos = {0,0}
  for pos,m in require("cwiki.marks").iter_marks(buffer_state.marks, {0,0}) do
    if title_heading_p(buffer_state.marks, m) then
      title_pos = pos
      break
    end
  end
  vim.api.nvim_win_set_cursor(0, {title_pos[1]+1,title_pos[2]})
end

-- generate buffer contents for virtual buffers
if buffer_state.page_type == CWIKI_PAGE_TYPE_VIRTUAL then
  vim.bo[bufnr].buftype = "nowrite"
  vim.cmd("%delete_")

  buffer_state.generate_cmd = buffer_state.wiki.pages[vim.api.nvim_buf_get_name(bufnr)].generate
end

-- Autocommands
local augroup = vim.api.nvim_create_augroup("cwiki", { clear = false })

-- Keymaps
vim.keymap.set("n", "<Plug>(CwikiFollowLinkAction)", function ()
  local cwiki = require("cwiki")
  local link_text = vim.w.cwiki_link_under_cursor or cwiki.find_cursor_link_text()
  vim.w.cwiki_link_under_cursor = nil
  local uri = cwiki.uri_from_link_text(link_text, buffer_state.wiki_path)
  if uri then
    cwiki.open_uri(uri)
  end
end, { buffer = true, desc = "Follow link under cursor", })

-- eventually move to a configuration option
CWIKI_MAX_LOOKBACK = 20

vim.keymap.set("i", "<Plug>(CwikiNewlineAction)", function ()
  local linenr, _ = unpack(vim.api.nvim_win_get_cursor(0))
  local first_linenrz = math.max(0, linenr - CWIKI_MAX_LOOKBACK - 1)
  local lines = vim.api.nvim_buf_get_lines(bufnr, first_linenrz, linenr, 0)

  local line = lines[#lines]
  local indent = ""
  if line:match("^%s+[-*+]%s*$") then
    return "<C-D>"
  elseif line:match("^[-*+]%s*$") then
    return "<C-U>"
  elseif line:match("^%s+%d+%.%s*$") then
    return "<C-D>"
  elseif line:match("^%d+%.%s*$") then
    return "<C-U>"
  elseif line:match("^%s+- %[[ x]%]%s*$") then
    return "<C-D>"
  elseif line:match("^%- %[[ x]%]%s*$") then
    return "<C-U>"
  elseif line:match(":$") then
    indent = "<C-T>"
  end

  for i = #lines, 1, -1 do
    local line = lines[i]

    if line:match("^$") then
      return "<CR>"
    end

    local tasklist_marker = line:match("^%s*%- %[[ x]%]%s")
    if tasklist_marker then
      return "<CR> <C-U>"..tasklist_marker..indent
    end

    local unordered_marker = line:match("^%s*[-*+]%s")
    if unordered_marker then
      return "<CR> <C-U>"..unordered_marker..indent
    end

    local ordered_marker = line:match("^%s*%d+%.%s")
    if ordered_marker then
      return "<CR> <C-U>"..ordered_marker..indent
    end

    if line:match("^%S") then
      return "<CR>"
    end
  end
  return "<CR>"
end, { buffer = true, expr = true, desc = "Auto-formatting for the next line in Insert mode", })

vim.keymap.set("n", "<Plug>(CwikiSelectAction)", function ()
  local linenr, colnrz = unpack(vim.api.nvim_win_get_cursor(0))
  local line = vim.api.nvim_buf_get_lines(bufnr, linenr - 1, linenr, 0)[1]
  if not line then return "" end

  local link_text = require("cwiki").find_cursor_link_text()
  if link_text then
    vim.w.cwiki_link_under_cursor = link_text
    return "<Plug>(CwikiFollowLinkAction)"
  end

  local _, tasklist_end, tasklist_value = line:find("^%s*%- %[([ x])%] ")
  if tasklist_end then
    local value = tasklist_value == "x" and " " or "x"
    return tostring(tasklist_end - 2).."|r"..value
  end
end, { buffer = true, expr = true, desc = "Context-sensitive selection mapping" })

vim.keymap.set("n", "<Plug>(CwikiGotoTitle)", function ()
  local marks = require("cwiki.marks")
  local store = buffer_state.marks

  marks.remove_used_marks(store)

  local title_mark, title_pos
  for pos,m in marks.iter_marks(store, {0,0}) do
    if title_heading_p(store, m) then
      title_mark = m
      title_pos = pos
      break
    end
  end

  local rescan_end_row = title_pos and title_pos[1] or -1
  for _,pos_m in ipairs(marks.scan_marks_in_region(store, 0, rescan_end_row)) do
    local pos, m = unpack(pos_m)
    if title_heading_p(store, m) then
      title_mark = m
      title_pos = pos
      break
    end
  end

  if not title_mark then
    return vim.api.nvim_win_set_cursor(0, {1,0})
  else
    local row, col = unpack(title_pos)
    return vim.api.nvim_win_set_cursor(0, {row+1,col})
  end
end, { buffer = true, desc = "Move cursor to title" })

vim.keymap.set("n", "<Plug>(CwikiGotoNextLink)", function()
  local marks = require("cwiki.marks")
  local store = buffer_state.marks
  local linenr, col = unpack(vim.api.nvim_win_get_cursor(0))
  local row = linenr - 1

  marks.remove_used_marks(store)

  local link_pos
  for pos,m in marks.iter_marks(store, {row,col}) do
    if m.type == marks.MarkType.Link then
      link_pos = pos
      break
    end
  end

  local rescan_end_row = link_pos and link_pos[1] or -1
  for _,pos_m in ipairs(marks.scan_marks_in_region(store, row, rescan_end_row)) do
    local pos, m = unpack(pos_m)
    if m.type == marks.MarkType.Link then
      link_pos = pos
      break
    end
  end

  if link_pos then
    vim.api.nvim_win_set_cursor(0, {link_pos[1]+1,link_pos[2]})
  end
end, { buffer = true, desc = "Move cursor to next link" })

vim.keymap.set("n", "<Plug>(CwikiGotoPrevLink)", function()
  local marks = require("cwiki.marks")
  local store = buffer_state.marks
  local linenr, col = unpack(vim.api.nvim_win_get_cursor(0))
  local row = linenr - 1

  marks.remove_used_marks(store)

  local link_pos
  for pos,m in marks.iter_marks_reverse(store, {row,col}) do
    if m.type == marks.MarkType.Link then
      link_pos = pos
      break
    end
  end

  local rescan_start_row  = link_pos and link_pos[1] or 0
  for _,pos_m in require("cwiki.util").ipairs_reverse(marks.scan_marks_in_region(store, rescan_start_row, row)) do
    local pos, m = unpack(pos_m)
    if m.type == marks.MarkType.Link then
      link_pos = pos
      break
    end
  end

  if link_pos then
    vim.api.nvim_win_set_cursor(0, {link_pos[1]+1,link_pos[2]})
  end
end, { buffer = true, desc = "Move cursor to previous link" })

vim.keymap.set("n", "<Plug>(CwikiGotoNextHeading)", function ()
  local marks = require("cwiki.marks")
  local store = buffer_state.marks
  local linenr, col = unpack(vim.api.nvim_win_get_cursor(0))
  local row = linenr - 1

  marks.remove_used_marks(store)

  local heading_pos
  for pos,m in marks.iter_marks(store, {row,col}) do
    if m.type == marks.MarkType.Heading then
      heading_pos = pos
      break
    end
  end

  local rescan_end_row = heading_pos and heading_pos[1] or -1
  for _,pos_m in ipairs(marks.scan_marks_in_region(store, row, rescan_end_row)) do
    local pos, m = unpack(pos_m)
    if m.type == marks.MarkType.Heading then
      heading_pos = pos
      break
    end
  end

  if heading_pos then
    vim.api.nvim_win_set_cursor(0, {heading_pos[1]+1,heading_pos[2]})
  end
end, { buffer = true, desc = "Move cursor to next heading" })

vim.keymap.set("n", "<Plug>(CwikiGotoPrevHeading)", function ()
  local marks = require("cwiki.marks")
  local store = buffer_state.marks
  local linenr, col = unpack(vim.api.nvim_win_get_cursor(0))
  local row = linenr - 1

  marks.remove_used_marks(store)

  local heading_pos
  for pos,m in marks.iter_marks_reverse(store, {row,col}) do
    if m.type == marks.MarkType.Heading then
      heading_pos = pos
      break
    end
  end

  local rescan_start_row = heading_pos and heading_pos[1] or 0
  for _,pos_m in require("cwiki.util").ipairs_reverse(marks.scan_marks_in_region(store, rescan_start_row, row)) do
    local pos, m = unpack(pos_m)
    if m.type == marks.MarkType.Heading then
      heading_pos = pos
      break
    end
  end

  if heading_pos then
    vim.api.nvim_win_set_cursor(0, {heading_pos[1]+1,heading_pos[2]})
  end
end, { buffer = true, desc = "Move cursor to previous heading" })

vim.keymap.set("n", "<Plug>(CwikiGotoNextSibling)", function ()
  local marks = require("cwiki.marks")
  local store = buffer_state.marks
  local linenr, col = unpack(vim.api.nvim_win_get_cursor(0))
  local row = linenr - 1

  marks.remove_used_marks(store)

  local first, second = unpack(vim.api.nvim_buf_get_lines(bufnr, row, row + 2, 0))
  if not first or not second then return end

  local match_len, marker = marks.valid_heading_p(first .. "\n" .. second)
  if not match_len then return end
  local heading_level = marks.heading_level_from_marker(marker)

  local heading_pos
  for pos,m in marks.iter_marks(store, {row,col}) do
    if heading_level_le_p(store, m, heading_level) then
      heading_pos = pos
      break
    end
  end

  local rescan_end_row = heading_pos and heading_pos[1] or -1
  for _,pos_m in ipairs(marks.scan_marks_in_region(store, row, rescan_end_row)) do
    local pos, m = unpack(pos_m)
    if heading_level_le_p(store, m, heading_level) then
      heading_pos = pos
      break
    end
  end

  if heading_pos then
    vim.api.nvim_win_set_cursor(0, {heading_pos[1]+1,heading_pos[2]})
  end
end, { buffer = true, desc = "Move cursor to next sibling heading" })

vim.keymap.set("n", "<Plug>(CwikiGotoPrevSibling)", function ()
  local marks = require("cwiki.marks")
  local store = buffer_state.marks
  local linenr, col = unpack(vim.api.nvim_win_get_cursor(0))
  local row = linenr - 1

  marks.remove_used_marks(store)

  local first, second = unpack(vim.api.nvim_buf_get_lines(bufnr, row, row + 2, 0))
  if not first or not second then return end

  local match_len, marker = marks.valid_heading_p(first .. "\n" .. second)
  if not match_len then return end
  local heading_level = marks.heading_level_from_marker(marker)

  local heading_pos
  for pos,m in marks.iter_marks_reverse(store, {row,col}) do
    if heading_level_le_p(store, m, heading_level) then
      heading_pos = pos
      break
    end
  end

  local rescan_start_row = heading_pos and heading_pos[1] or 0
  for _,pos_m in require("cwiki.util").ipairs_reverse(marks.scan_marks_in_region(store, rescan_start_row, row)) do
    local pos, m = unpack(pos_m)
    if heading_level_le_p(store, m, heading_level) then
      heading_pos = pos
      break
    end
  end

  if heading_pos then
    vim.api.nvim_win_set_cursor(0, {heading_pos[1]+1,heading_pos[2]})
  end
end, { buffer = true, desc = "move cursor to previous sibling heading" })

vim.keymap.set("n", "<Plug>(CwikiGotoNextParent)", function ()
  local marks = require("cwiki.marks")
  local store = buffer_state.marks
  local linenr, col = unpack(vim.api.nvim_win_get_cursor(0))
  local row = linenr - 1

  marks.remove_used_marks(store)

  local first, second = unpack(vim.api.nvim_buf_get_lines(bufnr, row, row + 2, 0))
  if not first or not second then return end

  local match_len, marker = marks.valid_heading_p(first .. "\n" .. second)
  if not match_len then return end
  local heading_level = marks.heading_level_from_marker(marker)

  local heading_pos
  for pos,m in marks.iter_marks(store, {row,col}) do
    if heading_level_lt_p(store, m, heading_level) then
      heading_pos = pos
      break
    end
  end

  local rescan_end_row = heading_pos and heading_pos[1] or -1
  for _,pos_m in ipairs(marks.scan_marks_in_region(store, row, rescan_end_row)) do
    local pos, m = unpack(pos_m)
    if heading_level_lt_p(store, m, heading_level) then
      heading_pos = pos
      break
    end
  end

  if heading_pos then
    vim.api.nvim_win_set_cursor(0, {heading_pos[1]+1,heading_pos[2]})
  end
end, { buffer = true, desc = "Move cursor to next parent heading" })

vim.keymap.set("n", "<Plug>(CwikiGotoPrevParent)", function ()
  local marks = require("cwiki.marks")
  local store = buffer_state.marks
  local linenr, col = unpack(vim.api.nvim_win_get_cursor(0))
  local row = linenr - 1

  marks.remove_used_marks(store)

  local first, second = unpack(vim.api.nvim_buf_get_lines(bufnr, row, row + 2, 0))
  if not first or not second then return end

  local match_len, marker = marks.valid_heading_p(first .. "\n" .. second)
  if not match_len then return end
  local heading_level = marks.heading_level_from_marker(marker)

  local heading_pos
  for pos,m in marks.iter_marks_reverse(store, {row,col}) do
    if heading_level_lt_p(store, m, heading_level) then
      heading_pos = pos
      break
    end
  end

  local rescan_start_row = heading_pos and heading_pos[1] or 0
  for _,pos_m in require("cwiki.util").ipairs_reverse(marks.scan_marks_in_region(store, rescan_start_row, row)) do
    local pos, m = unpack(pos_m)
    if heading_level_lt_p(store, m, heading_level) then
      heading_pos = pos
      break
    end
  end

  if heading_pos then
    vim.api.nvim_win_set_cursor(0, {heading_pos[1]+1,heading_pos[2]})
  end
end, { buffer = true, desc = "move cursor to previous parent heading" })

if not require("cwiki").get_config_value("inhibit_buffer_mappings") then
  vim.keymap.set("n", "<CR>", "<Plug>(CwikiSelectAction)", { buffer = true, })
  vim.keymap.set("i", "<CR>", "<Plug>(CwikiNewlineAction)", { buffer = true, })
  vim.keymap.set("n", "o", "A<Plug>(CwikiNewlineAction)", { buffer = true, })
  vim.keymap.set("n", "O", "kA<Plug>(CwikiNewlineAction)", { buffer = true, }) -- technically won't work for the first line in the buffer

  vim.keymap.set("n", "]#", "<Plug>(CwikiGotoNextLink)", { buffer = true, })
  vim.keymap.set("n", "[#", "<Plug>(CwikiGotoPrevLink)", { buffer = true, })

  vim.keymap.set("n", "gg", "<Plug>(CwikiGotoTitle)", { buffer = true, })
  vim.keymap.set("n", "]]", "<Plug>(CwikiGotoNextHeading)", { buffer = true, })
  vim.keymap.set("n", "[[", "<Plug>(CwikiGotoPrevHeading)", { buffer = true, })
  vim.keymap.set("n", "]=", "<Plug>(CwikiGotoNextSibling)", { buffer = true, })
  vim.keymap.set("n", "[=", "<Plug>(CwikiGotoPrevSibling)", { buffer = true, })
  vim.keymap.set("n", "]u", "<Plug>(CwikiGotoNextParent)", { buffer = true, })
  vim.keymap.set("n", "[u", "<Plug>(CwikiGotoPrevParent)", { buffer = true, })
end

