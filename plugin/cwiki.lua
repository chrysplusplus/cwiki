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

-- Find the wiki by the provided wiki name in the registered wikis of the
-- global state, or an error if the wiki could not be found
local function find_wiki_by_name(wikiname)
  local wiki_names = wikinames()
  local selection = vim.fn.matchfuzzy(wiki_names, wikiname, { limit = 1 })
  for _,w in ipairs(CwikiGlobalState.registered_wikis) do
    if w.name == selection[1] then
      return w
    end
  end
  return nil, string.format("Could not find wiki '%s'; perhaps it's not registered?", wikiname)
end

-- Lazy-load wiki select action
--
-- opts is a table provided by nvim_create_autocmd
local function ll_select_wiki(opts)
  local opts = opts or {}
  local cwiki = require("cwiki")

  local wiki
  if opts.fargs and #opts.fargs > 0 then
    local err
    wiki, err = find_wiki_by_name(opts.fargs[1])
    if err then vim.print(err); return end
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
  uri, err = cwiki.uri_from_wiki_index_page(wiki)
  if err then vim.print(string.format("Error: %s", err)); return end
  cwiki.open_uri(uri)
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
    local wiki_path = vim.fs.root(file, ".cwiki/")
    if wiki_path then
      local buffer_state = vim.b[e.buf].cwiki or {}
      buffer_state.wiki_path = wiki_path
      vim.b[e.buf].cwiki = buffer_state

      vim.o.filetype = "cwiki"
      vim.o.syntax = "markdown"
    end
  end,
})

-- User commands
vim.api.nvim_create_user_command("Cwiki", ll_select_wiki, {
  nargs = "?",
  complete = wikinames,
  desc = "Select a wiki to open from the list of registered wikis, or from provided argument",
  force = true,
})

-- Global plug map
vim.keymap.set("n", "<Plug>(CwikiSelectWiki)", ll_select_wiki, {
  desc = "Select a wiki to open from the list of registered wikis",
})

