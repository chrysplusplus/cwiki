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
  buffer_state.page_type = page_type.type or CWIKI_PAGE_TYPE_NORMAL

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
end, { buffer = true, desc = "Check for link under cursor and follow it", })

if not require("cwiki").get_config_value("inhibit_buffer_mappings") then
  vim.keymap.set("n", "<CR>", "<Plug>(CwikiFollowLinkAction)", { buffer = true, })
end

vim.b[bufnr].cwiki = buffer_state

