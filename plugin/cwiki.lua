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

-- Lazy-load wiki select complete
local function ll_select_wiki_complete()
  local util = require("cwiki.util")
  return util.transform(util.defer(util.elements_of, require("cwiki").get_registered_wikis()), function (wiki)
    return wiki.name
  end)
end

-- Lazy-load wiki select action
local function ll_select_wiki(opts)
  local opts = opts or {}

  local wiki
  if opts.fargs and #opts.fargs > 0 then
    local wiki_names = ll_select_wiki_complete()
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
    vim.ui.select(require("cwiki").get_registered_wikis(), {
      prompt = "Select wiki:",
      format_item = function (wiki)
        return wiki.name
      end,
    }, function (_, idx)
      wiki = CwikiGlobalState.registered_wikis[idx]
    end)

    if not wiki then return end
  end

  if not wiki.loaded then
    local err
    wiki, err = require("cwiki").load_wiki(wiki)
    if err then
      vim.print(err)
      return
    end
  end

  vim.print(wiki)
end

-- Autocommands
local cwiki_autogrp = vim.api.nvim_create_augroup("cwiki", { clear = true })
vim.api.nvim_create_autocmd({ "BufNewFile", "BufRead" }, {
  group = cwiki_autogrp,
  desc = "Detect cwiki pages",
  pattern = "*.md",
  callback = detect_cwiki_page,
})

-- User commands
vim.api.nvim_create_user_command("Cwiki", ll_select_wiki, {
  nargs = "?",
  complete = ll_select_wiki_complete,
  desc = "Select a wiki to open from the list of registered wikis",
  force = true,
})

-- Global plug map
vim.keymap.set("n", "<Plug>(CwikiSelectWiki)", ll_select_wiki, {
  desc = "Select a wiki to open from the list of registered wikis",
})

