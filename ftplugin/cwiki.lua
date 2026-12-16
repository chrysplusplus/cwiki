-- Neovim filetype plugin for cwiki
-- Date:       2026-12-10
-- Maintainer: chrysplusplus
-- License:    Public domain

local bufnr = vim.api.nvim_get_current_buf()

if vim.b[bufnr].cwiki then
  return
end

local function read_yaml_header(bufnr)
  local yaml = require("cwiki.yaml")
  local buf_text = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1 , 0), "\n")
  local yaml_text = yaml.find_document_in_text(buf_text)
  if not yaml_text then return nil end
  local data, err = yaml.load_from_text(yaml_text)
  if err then return nil, string.format("Error loading YAML header: %s", err) end
  return data
end

local buffer_state = {}

do
  local data, err = read_yaml_header(bufrn)
  if err then
    vim.print(err)
  elseif data then
    buffer_state.data = data
  end
end

vim.keymap.set("n", "<Plug>(CwikiTestAction)", function ()
  vim.print("Hello World!")
end, { buffer = bufnr, })

vim.b[bufnr].cwiki = buffer_state

