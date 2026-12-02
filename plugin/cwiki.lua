-- Neovim global plugin for cwiki
-- Date:       2026-11-09
-- Maintainer: chrysplusplus
-- License:    Public domain

-- Detect whether the current buffer is a cwiki page, i.e. that it is contained
-- within a directory, no matter how deep, that also contains a .cwiki data
-- directory
local function detect_cwiki_page(e)
  local file = vim.fn.fnamemodify(assert(e.file), ":p")

  local last_path, this_path
  this_path = vim.fs.dirname(file)

  while last_path ~= this_path do
    for name, type in vim.fs.dir(this_path) do
      if name == ".cwiki" and type == "directory" then
        vim.o.filetype = "cwiki"
        vim.o.syntax = "markdown"
        return nil
      end
    end

    last_path = this_path
    this_path = vim.fs.dirname(this_path)

    -- allow user to interrupt this search
    local _, code = vim.wait(0, nil, 0)
    if code == -2 then break end
  end
end

-- Autocommands
local cwiki_autogrp = vim.api.nvim_create_augroup("cwiki", { clear = true })
vim.api.nvim_create_autocmd({ "BufNewFile", "BufRead" }, {
  group = cwiki_autogrp,
  desc = "Detect cwiki pages",
  pattern = "*.md",
  callback = detect_cwiki_page,
})
