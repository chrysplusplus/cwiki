-- Neovim filetype plugin for cwiki
-- Date:       2026-12-10
-- Maintainer: chrysplusplus
-- License:    Public domain

local bufnr = vim.api.nvim_get_current_buf()
-- eventually move to plugin storage; buffer storage is easier to read for now
local buffer_state = vim.b[bufnr].cwiki or {}
local ns = require("cwiki").ns()

-- Functions

-- Return the YAML header from the loaded buffer, or error
local function read_yaml_header_from_buffer()
  return require("cwiki").read_yaml_header(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, 0), "\n"))
end

-- Add buffer extmarks for any special document object on the received line
local function add_extmarks_on_line(line, i, lines)
  local header_marker = line:match("^(#+)%s%a")
  if header_marker then
    local header_level = #header_marker
    if header_level > 6 then return end
    local extid = vim.api.nvim_buf_set_extmark(bufnr, ns, i - 1, 0, { end_row = i - 1, end_col = header_level, })
    local detail = { type = "header", level = header_level, extid = extid, }
    buffer_state.extmarks[extid] = detail
    return
  end

  local next_line = lines[i + 1]
  if next_line and next_line:match("^%=%=%=+$") then
    local extid = vim.api.nvim_buf_set_extmark(bufnr, ns, i - 1, 0, { end_row = i, end_col = #next_line, })
    local detail = { type = "header_underline", level = 1, extid = extid, }
    buffer_state.extmarks[extid] = detail
    return

  elseif next_line and next_line:match("^%-%-%-+$") then
    local extid = vim.api.nvim_buf_set_extmark(bufnr, ns, i - 1, 0, { end_row = i, end_col = #next_line, })
    local detail = { type = "header_underline", level = 2, extid = extid, }
    buffer_state.extmarks[extid] = detail
    return
  end

  local first, last = line:find(CWIKI_LINK_PATTERN)
  while first do
    local extid = vim.api.nvim_buf_set_extmark(bufnr, ns, i - 1, first - 1, { end_row = i - 1, end_col = last, })
    local detail = { type = "link", extid = extid, }
    buffer_state.extmarks[extid] = detail
    first, last = line:find(CWIKI_LINK_PATTERN, last)
  end
end

-- Return a complete table of extmark information
local function expand_extmark(extid, row, col, details)
  local ret = details or {}
  ret.extid, ret.row, ret.col = extid, row, col
  if ret.end_row and ret.end_col then
    ret.lines = vim.api.nvim_buf_get_text(bufnr, ret.row, ret.col, ret.end_row, ret.end_col, {})
  end

  local extmark = buffer_state.extmarks[extid]
  if not extmark then return ret end
  for k,v in pairs(extmark) do
    ret[k] = v
  end
  return ret
end

-- Find the extmark of the first level 1 header (i.e. the page title) if it exists
local function find_title_extmark()
  for _,extmark in pairs(buffer_state.extmarks) do
    if extmark.type == "header" or extmark.type == "header_underline" then
      if extmark.level == 1 then
        return expand_extmark(extmark.extid, unpack(vim.api.nvim_buf_get_extmark_by_id(bufnr, ns, extmark.extid, {details = true, })))
      end
    end
  end
end

-- Predicate for an empty extmark region
local function is_extmark_empty(extmark)
  return extmark.row == extmark.end_row and extmark.col == extmark.end_col
end

-- Predicate for valid link extmark
local function is_link_extmark_valid(extmark)
  if is_extmark_empty(extmark) then return false end
  local link_candidate = extmark.lines and #extmark.lines ~= 0 and extmark.lines[1] or nil
  return link_candidate and link_candidate:match("^"..CWIKI_LINK_PATTERN.."$")
end

-- Predicate for valid header extmark
local function is_header_extmark_valid(extmark)
  if is_extmark_empty(extmark) then return false end
  return #extmark.lines == 1 and extmark.level and extmark.lines[1] == string.rep("#", extmark.level)
end

-- Predicate for valid header_underline extmark
local function is_header_underline_extmark_valid(extmark)
  if is_extmark_empty(extmark) then return false end
  if #extmark.lines == 2 and extmark.level == 1 and string.match(extmark.lines[2], "^%=%=%=+") then
    return extmark
  elseif #extmark.lines == 2 and extmark.level == 2 and string.match(extmark.lines[2], "^%-%-%-+") then
    return extmark
  else
    return false
  end
end

-- Remove extmark from storage and stop tracking it
local function remove_extmark(extmark)
  vim.api.nvim_buf_del_extmark(bufnr, ns, extmark.extid)
  buffer_state.extmarks[extmark.extid] = nil
  -- unnecessary when changing to plugin storage; quirk of vim.b
  vim.b[bufnr].cwiki = buffer_state
  buffer = vim.b[bufnr].cwiki
end

-- Find the next valid header extmark in a traversal table, removing any
-- invalid extmarks when they are traversed
local function traverse_to_valid_header_extmark(traversal)
  for tpl in require("cwiki.util").elements_of(traversal) do
    local extmark = expand_extmark_tpl(tpl)
    if extmark.type == "header" and is_header_extmark_valid(extmark) then
      return extmark

    elseif extmark.type == "header" then
      remove_extmark(extmark)

    elseif extmark.type == "header_underline" and is_header_underline_extmark_valid(extmark) then
      return extmark

    elseif extmark.type == "header_underline" then
      remove_extmark(extmark)
    end
  end
end

-- Move cursor to title header
local function goto_title_header()
  local extmark = find_title_extmark()
  if extmark and extmark.type == "header" and is_header_extmark_valid(extmark) then
    vim.api.nvim_win_set_cursor(0, {extmark.row + 1, extmark.col})
  elseif extmark and extmark.type == "header" then
    remove_extmark(extmark)
    goto_title_header()
  elseif extmark and extmark.type == "header_underline" and is_header_underline_extmark_valid(extmark) then
    vim.api.nvim_win_set_cursor(0, {extmark.row + 1, extmark.col})
  elseif extmark and extmark.type == "header_underline" then
    remove_extmark(extmark)
    goto_title_header()
  else
    vim.api.nvim_win_set_cursor(0, {1, 0})
  end
end

-- Initialisation step
do
  -- buffer_state.wiki_path is typically set by the bufread autocmd
  local wiki, err = require("cwiki").load_wiki{ path = buffer_state.wiki_path }
  if err then
    vim.print(err)
  else
    buffer_state.wiki = wiki
  end

  local page_type = wiki.pages[vim.api.nvim_buf_get_name(bufnr)]
  buffer_state.page_type = page_type and page_type.type or CWIKI_PAGE_TYPE_NORMAL

  local data, err = read_yaml_header_from_buffer()
  if err then
    vim.print(err)
  elseif data then
    buffer_state.data = data
  end

  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, 0)
  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
  buffer_state.extmarks = {}
  for i,line in ipairs(lines) do
    add_extmarks_on_line(line, i, lines)
  end

  goto_title_header()

end

-- Autocommands

-- Keymaps
vim.keymap.set("n", "<Plug>(CwikiFollowLinkAction)", function ()
  local cwiki = require("cwiki")
  local link_text = vim.w.cwiki_link_under_cursor or cwiki.find_cursor_link_text()
  vim.w.cwiki_link_under_cursor = nil
  local buffer_state = vim.b[bufnr].cwiki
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

vim.keymap.set("n", "<Plug>(CwikiGotoTitle)", goto_title_header, { buffer = true, desc = "Move cursor to title" })

vim.keymap.set("n", "<Plug>(CwikiGotoNextLink)", function ()
  local linenr, colnrz = unpack(vim.api.nvim_win_get_cursor(0))
  local next_ext_tpls = vim.api.nvim_buf_get_extmarks(bufnr, ns, {linenr - 1, colnrz + 1}, -1, { details = true })
  for tpl in require("cwiki.util").elements_of(next_ext_tpls) do
    local extmark = expand_extmark(unpack(tpl))
    if extmark.type == "link" and is_link_extmark_valid(extmark) then
      vim.api.nvim_win_set_cursor(0, { extmark.row + 1, extmark.col })
      break
    elseif extmark.type == "link" then remove_extmark(extmark) end
  end
end, { buffer = true, desc = "Move cursor to next link" })

vim.keymap.set("n", "<Plug>(CwikiGotoPrevLink)", function ()
  local linenr, colnrz = unpack(vim.api.nvim_win_get_cursor(0))
  -- step back to the last col of previous row if col is 0
  local prev_ext_tpls = vim.api.nvim_buf_get_extmarks(bufnr, ns, colnrz ~= 0 and { linenr - 1, colnrz - 1 } or { linenr - 2, -1 }, 0, { details = true })
  for tpl in require("cwiki.util").elements_of(prev_ext_tpls) do
    local extmark = expand_extmark(unpack(tpl))
    if extmark.type == "link" and is_link_extmark_valid(extmark) then
      vim.api.nvim_win_set_cursor(0, {extmark.row + 1, extmark.col })
      break
    elseif extmark.type == "link" then remove_extmark(extmark) end
  end
end, { buffer = true, desc = "Move cursor to prev link" })

vim.keymap.set("n", "<Plug>(CwikiGotoNextHeader)", function()
  local linenr, colnrz = unpack(vim.api.nvim_win_get_cursor(0))
  local next_ext_tpls = vim.api.nvim_buf_get_extmarks(bufnr, ns, {linenr - 1, colnrz + 1}, -1, { details = true })
  for tpl in require("cwiki.util").elements_of(next_ext_tpls) do
    local extmark = expand_extmark(unpack(tpl))
    if extmark.type == "header" and is_header_extmark_valid(extmark) then
      vim.api.nvim_win_set_cursor(0, { extmark.row + 1, extmark.col })
      break
    elseif extmark.type == "header" then remove_extmark(extmark)
    elseif extmark.type == "header_underline" and is_header_underline_extmark_valid(extmark) then
      vim.api.nvim_win_set_cursor(0, { extmark.row + 1, extmark.col })
      break
    elseif extmark.type == "header_underline" then remove_extmark(extmark) end
  end
end, { buffer = true, desc = "Move cursor to next header" })

vim.keymap.set("n", "<Plug>(CwikiGotoPrevHeader)", function ()
  local linenr, colnrz = unpack(vim.api.nvim_win_get_cursor(0))
  -- step back to the last col of previous row if col is 0
  local prev_ext_tpls = vim.api.nvim_buf_get_extmarks(bufnr, ns, colnrz ~= 0 and { linenr - 1, colnrz - 1 } or { linenr - 2, -1 }, 0, { details = true })
  for tpl in require("cwiki.util").elements_of(prev_ext_tpls) do
    local extmark = expand_extmark(unpack(tpl))
    if extmark.type == "header" and is_header_extmark_valid(extmark) then
      vim.api.nvim_win_set_cursor(0, { extmark.row + 1, extmark.col })
      break
    elseif extmark.type == "header" then remove_extmark(extmark)
    elseif extmark.type == "header_underline" and is_header_underline_extmark_valid(extmark) then
      vim.api.nvim_win_set_cursor(0, { extmark.row + 1, extmark.col })
      break
    elseif extmark.type == "header_underline" then remove_extmark(extmark) end
  end
end, { buffer = true, desc = "Move cursor to prev header" })

if not require("cwiki").get_config_value("inhibit_buffer_mappings") then
  vim.keymap.set("n", "<CR>", "<Plug>(CwikiSelectAction)", { buffer = true, })
  vim.keymap.set("i", "<CR>", "<Plug>(CwikiNewlineAction)", { buffer = true, })
  vim.keymap.set("n", "o", "A<Plug>(CwikiNewlineAction)", { buffer = true, })
  vim.keymap.set("n", "O", "kA<Plug>(CwikiNewlineAction)", { buffer = true, })

  vim.keymap.set("n", "gg", "<Plug>(CwikiGotoTitle)", { buffer = true, })
  vim.keymap.set("n", "]#", "<Plug>(CwikiGotoNextLink)", { buffer = true, })
  vim.keymap.set("n", "[#", "<Plug>(CwikiGotoPrevLink)", { buffer = true, })
  vim.keymap.set("n", "]]", "<Plug>(CwikiGotoNextHeader)", { buffer = true, })
  vim.keymap.set("n", "[[", "<Plug>(CwikiGotoPrevHeader)", { buffer = true, })
end

vim.b[bufnr].cwiki = buffer_state

