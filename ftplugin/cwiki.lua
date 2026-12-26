-- Neovim filetype plugin for cwiki
-- Date:       2026-12-10
-- Maintainer: chrysplusplus
-- License:    Public domain

local bufnr = vim.api.nvim_get_current_buf()

-- Return the YAML header from the loaded buffer, or error
local function read_yaml_header_from_buffer()
  return require("cwiki").read_yaml_header(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, 0), "\n"))
end

local buffer_state = vim.b[bufnr].cwiki or {}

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

if not require("cwiki").get_config_value("inhibit_buffer_mappings") then
  vim.keymap.set("n", "<CR>", "<Plug>(CwikiSelectAction)", { buffer = true, })
  vim.keymap.set("i", "<CR>", "<Plug>(CwikiNewlineAction)", { buffer = true, })
  vim.keymap.set("n", "o", "A<Plug>(CwikiNewlineAction)", { buffer = true, })
  vim.keymap.set("n", "O", "kA<Plug>(CwikiNewlineAction)", { buffer = true, })
end

vim.b[bufnr].cwiki = buffer_state

