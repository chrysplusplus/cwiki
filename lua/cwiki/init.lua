-- Base module for the cwiki runtime
-- Date:       2026-12-10
-- Maintainer: chrysplusplus
-- License:    Public domain

local common = require("cwiki.common")
local util = require("cwiki.util")

-- Return true if the plugin is initialised
local function is_initialised()
  return CwikiGlobalState ~= nil
end

-- Initialise the plugin state
local function init()
  if is_initialised() then return end
  CwikiGlobalState = {}
  CwikiGlobalState.config = require "cwiki.config".initialise_config()
end

-- Setup the configuration for the plugin
--
-- TODO: write documentation for plugin configuration
local function setup(opts)
  local opts = opts or {}
  if not is_initialised() then init() end
  local err
  CwikiGlobalState.config, err = require "cwiki.config".setup(CwikiGlobalState.config, opts)
  if err then error(err) end
end

-- Register a wiki in the current nvim session, or return an error
--
-- NOTE: this does not permanently register the wiki
--
-- The received wiki must be a table with the following structure:
--  • name (string): Name of the wiki
--  • path (string): Path of the wiki root directory
local function register_wiki(wiki)
  local err = common.validate_wiki(wiki)
  if err then return err end
  common.register_wiki(wiki)
end

-- Return an array of registered wikis
local function get_registered_wikis()
  if not is_initialised() then init() end
  return CwikiGlobalState.registered_wikis or {}
end

-- Find a wiki's data directory; return its path or error
local function find_wiki_datadir(wiki)
  local wiki = wiki or {}
  local path = wiki.path
  if not path then return nil, "Wiki is ill-formed: no path" end

  local stat = vim.uv.fs_stat(vim.fs.abspath(path))
  if not stat then return nil, string.format("'%s' does not exist", path) end
  if stat.type ~= "directory" then return nil, string.format("'%s' is not a directory", path) end

  local datadir_path = vim.fs.joinpath(vim.fs.abspath(path), "/.cwiki/")
  stat = vim.uv.fs_stat(datadir_path)
  if not stat then return nil, string.format("'%s' is not a wiki; it does not contain a .cwiki data directory", path) end
  if stat.type ~= "directory" then return nil, "Expected to find a data directory, got a file" end
  return datadir_path
end

-- Load wiki datafile into wiki table and global state and return wiki; if
-- there are any errors, return the error
--
-- Errors if called without initialising the plugin's global state
local function load_wiki(wiki)
  local wiki = wiki or {}
  if wiki.loaded then return wiki end
  if not wiki or not wiki.name then return nil, "Wiki is ill-formed" end

  CwikiGlobalState.loaded = assert(CwikiGlobalState).loaded or {}
  local cached = CwikiGlobalState.loaded[wiki.name]
  if cached then return cached end

  local datadir, err = find_wiki_datadir(wiki)
  if err then return nil, err end

  local datafile_path = vim.fs.joinpath(datadir, "wiki.yaml")
  local stat = vim.uv.fs_stat(datafile_path)
  if not stat then return nil, string.format("Could not find file: %s", datafile_path) end

  local data, err = require("cwiki.yaml").load_file(datafile_path)
  if err then return nil, err end

  wiki.data = data
  wiki.loaded = true
  CwikiGlobalState.loaded[wiki.name] = wiki
  return wiki
end

local function open_wiki_index(wiki, opts)
  local opts = opts or {}
  if not wiki or not wiki.loaded or not wiki.data or not wiki.path then return nil, "Wiki is not loaded" end
  local index_page_name = wiki.data.index or "index"
  local index_path = vim.fs.joinpath(wiki.path, index_page_name .. ".md")
end

local M = {}

M.find_wiki_datadir    = find_wiki_datadir
M.get_registered_wikis = get_registered_wikis
M.init                 = init
M.is_initialised       = is_initialised
M.load_wiki            = load_wiki
M.register_wiki        = register_wiki
M.setup                = setup

return M
