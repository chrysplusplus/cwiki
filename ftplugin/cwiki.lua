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

-- Initialisation steps
do -- load wiki data
  -- buffer_state.wiki_path is typically set by the bufread autocmd
  local wiki, err = require("cwiki").load_wiki{ path = buffer_state.wiki_path }
  if err then
    vim.print(err)
  else
    buffer_state.wiki = wiki
  end
end

do -- page type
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

do -- marks scans
  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
  local marks = require("cwiki.marks")
  buffer_state.marks = marks.mark_store_new(bufnr)
  local discovered = marks.scan_marks_in_region(buffer_state.marks, 0, -1)
end

do -- goto title heading, if it exists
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

-- vim.keymap.set("n", "<Plug>(CwikiGotoTitle)", goto_title_header, { buffer = true, desc = "Move cursor to title" })

-- vim.keymap.set("n", "<Plug>(CwikiGotoNextLink)", function ()
--   local linenr, colnrz = unpack(vim.api.nvim_win_get_cursor(0))
--   local next_ext_tpls = vim.api.nvim_buf_get_extmarks(bufnr, ns, {linenr - 1, colnrz + 1}, -1, { details = true })
--   for tpl in require("cwiki.util").elements_of(next_ext_tpls) do
--     local extmark = expand_extmark(unpack(tpl))
--     if extmark.type == "link" and is_link_extmark_valid(extmark) then
--       vim.api.nvim_win_set_cursor(0, { extmark.row + 1, extmark.col })
--       break
--     elseif extmark.type == "link" then remove_extmark(extmark) end
--   end
-- end, { buffer = true, desc = "Move cursor to next link" })

-- vim.keymap.set("n", "<Plug>(CwikiGotoPrevLink)", function ()
--   local linenr, colnrz = unpack(vim.api.nvim_win_get_cursor(0))
--   -- step back to the last col of previous row if col is 0
--   local prev_ext_tpls = vim.api.nvim_buf_get_extmarks(bufnr, ns, colnrz ~= 0 and { linenr - 1, colnrz - 1 } or { linenr - 2, -1 }, 0, { details = true })
--   for tpl in require("cwiki.util").elements_of(prev_ext_tpls) do
--     local extmark = expand_extmark(unpack(tpl))
--     if extmark.type == "link" and is_link_extmark_valid(extmark) then
--       vim.api.nvim_win_set_cursor(0, {extmark.row + 1, extmark.col })
--       break
--     elseif extmark.type == "link" then remove_extmark(extmark) end
--   end
-- end, { buffer = true, desc = "Move cursor to prev link" })

-- vim.keymap.set("n", "<Plug>(CwikiGotoNextHeader)", function()
--   local linenr, colnrz = unpack(vim.api.nvim_win_get_cursor(0))
--   local next_ext_tpls = vim.api.nvim_buf_get_extmarks(bufnr, ns, {linenr - 1, colnrz + 1}, -1, { details = true })
--   for tpl in require("cwiki.util").elements_of(next_ext_tpls) do
--     local extmark = expand_extmark(unpack(tpl))
--     if extmark.type == "header" and is_header_extmark_valid(extmark) then
--       vim.api.nvim_win_set_cursor(0, { extmark.row + 1, extmark.col })
--       break
--     elseif extmark.type == "header" then remove_extmark(extmark)
--     elseif extmark.type == "header_underline" and is_header_underline_extmark_valid(extmark) then
--       vim.api.nvim_win_set_cursor(0, { extmark.row + 1, extmark.col })
--       break
--     elseif extmark.type == "header_underline" then remove_extmark(extmark) end
--   end
-- end, { buffer = true, desc = "Move cursor to next header" })

-- vim.keymap.set("n", "<Plug>(CwikiGotoPrevHeader)", function ()
--   local linenr, colnrz = unpack(vim.api.nvim_win_get_cursor(0))
--   -- step back to the last col of previous row if col is 0
--   local prev_ext_tpls = vim.api.nvim_buf_get_extmarks(bufnr, ns, colnrz ~= 0 and { linenr - 1, colnrz - 1 } or { linenr - 2, -1 }, 0, { details = true })
--   for tpl in require("cwiki.util").elements_of(prev_ext_tpls) do
--     local extmark = expand_extmark(unpack(tpl))
--     if extmark.type == "header" and is_header_extmark_valid(extmark) then
--       vim.api.nvim_win_set_cursor(0, { extmark.row + 1, extmark.col })
--       break
--     elseif extmark.type == "header" then remove_extmark(extmark)
--     elseif extmark.type == "header_underline" and is_header_underline_extmark_valid(extmark) then
--       vim.api.nvim_win_set_cursor(0, { extmark.row + 1, extmark.col })
--       break
--     elseif extmark.type == "header_underline" then remove_extmark(extmark) end
--   end
-- end, { buffer = true, desc = "Move cursor to prev header" })

if not require("cwiki").get_config_value("inhibit_buffer_mappings") then
  vim.keymap.set("n", "<CR>", "<Plug>(CwikiSelectAction)", { buffer = true, })
  vim.keymap.set("i", "<CR>", "<Plug>(CwikiNewlineAction)", { buffer = true, })
  vim.keymap.set("n", "o", "A<Plug>(CwikiNewlineAction)", { buffer = true, })
  vim.keymap.set("n", "O", "kA<Plug>(CwikiNewlineAction)", { buffer = true, })

  -- vim.keymap.set("n", "gg", "<Plug>(CwikiGotoTitle)", { buffer = true, })
  -- vim.keymap.set("n", "]#", "<Plug>(CwikiGotoNextLink)", { buffer = true, })
  -- vim.keymap.set("n", "[#", "<Plug>(CwikiGotoPrevLink)", { buffer = true, })
  -- vim.keymap.set("n", "]]", "<Plug>(CwikiGotoNextHeader)", { buffer = true, })
  -- vim.keymap.set("n", "[[", "<Plug>(CwikiGotoPrevHeader)", { buffer = true, })
end

