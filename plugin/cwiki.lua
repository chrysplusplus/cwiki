-- Neovim global plugin for cwiki
-- Date:       2026-11-09
-- Maintainer: chrysplusplus
-- License:    Public domain

-- Return a list of registered wiki names
local function wikinames()
  local cwiki = require("cwiki")
  local util = require("cwiki.util")
  return util.transform(
    function () return util.elements_of(cwiki.get_registered_wikis()) end,
    function (wiki) return wiki.name end
  )
end

-- Lazy-load wiki select action
--
-- Opts is a table provided by nvim_create_autocmd
local function ll_select_wiki(opts)
  local opts = opts or {}

  local cwiki = require("cwiki")

  local wiki
  if opts.fargs and #opts.fargs > 0 then
    local wiki_names = wikinames()
    local selection = vim.fn.matchfuzzy(wiki_names, opts.fargs[1], { limit = 1 })
    for _,w in ipairs(CwikiGlobalState.registered_wikis) do
      if w.name == selection[1] then
        wiki = w
        break
      end
    end

    if not wiki then
      vim.print(string.format("Could not find wiki '%s'; perhaps it's not registered?", opts.fargs[1]))
      return
    end
  else
    vim.ui.select(cwiki.get_registered_wikis(), {
      prompt = "Select wiki:",
      format_item = function (wiki)
        return wiki.name
      end,
    }, function (_, idx)
      wiki = CwikiGlobalState.registered_wikis[idx]
    end)

    if not wiki then return end
  end

  local err
  wiki, err = cwiki.load_wiki(wiki)
  if err then vim.print(string.format("Error: %s", err)); return end
  if not wiki.data or not wiki.data.index then vim.print("Wiki has no data/index page"); return end
  local index_path = vim.fs.joinpath(wiki.path, wiki.data.index .. ".md")
  vim.cmd.edit(index_path)
end

-- Autocommands
local cwiki_autogrp = vim.api.nvim_create_augroup("cwiki", { clear = true })

vim.api.nvim_create_autocmd({ "BufNewFile", "BufRead" }, {
  group = cwiki_autogrp,
  desc = "Detect cwiki pages",
  pattern = "*.md",
  callback = function (e)
    local file = vim.api.nvim_buf_get_name(e.buf)
    if file == "" then return end
    if vim.fs.root(file, ".cwiki/") then
      vim.o.filetype = "cwiki"
      vim.o.syntax = "markdown"
    end
  end,
})

-- User commands
vim.api.nvim_create_user_command("Cwiki", ll_select_wiki, {
  nargs = "?",
  complete = wikinames,
  desc = "Select a wiki to open from the list of registered wikis",
  force = true,
})

-- Global plug map
vim.keymap.set("n", "<Plug>(CwikiSelectWiki)", ll_select_wiki, {
  desc = "Select a wiki to open from the list of registered wikis",
})

