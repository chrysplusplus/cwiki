-- Neovim filetype plugin for cwiki
-- Date:       2026-12-10
-- Maintainer: chrysplusplus
-- License:    Public domain

local bufnr = vim.api.nvim_get_current_buf()
vim.keymap.set("n", "<Plug>(CwikiTestAction)", function ()
  vim.print("Hello World!")
end, { buffer = bufnr, })

