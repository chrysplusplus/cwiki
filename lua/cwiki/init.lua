-- Base module for the cwiki runtime
-- Date:       2026-12-10
-- Maintainer: chrysplusplus
-- License:    Public domain

-- Globally-defined constants
CWIKI_LINK_PATTERN          = "%[[^]]*%]%(([^)]*)%)"
CWIKI_PAGE_FILE_EXT         = ".md"
CWIKI_PAGE_TYPE_DIARY_INDEX = "diary_index"
CWIKI_PAGE_TYPE_DISALLOW    = "disallow"
CWIKI_PAGE_TYPE_INDEX       = "index"
CWIKI_PAGE_TYPE_NORMAL      = "normal"
CWIKI_PAGE_TYPE_VIRTUAL     = "virtual"
CWIKI_PROTOCOL              = "cwiki"
CWIKI_PROTOCOL_FILES        = "file"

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
  CwikiGlobalState.config = require("cwiki.config").initialise_config()
  CwikiGlobalState.namespace = vim.api.nvim_create_namespace("cwiki")
  CwikiGlobalState.buffer_states = {}
end

-- Return nvim api namespace
local function ns()
  if not is_initialised() then init() end
  return CwikiGlobalState.namespace
end

-- Setup the configuration for the plugin
--
-- TODO: write documentation for plugin configuration
local function setup(opts)
  local opts = opts or {}
  if not is_initialised() then init() end
  local err
  CwikiGlobalState.config, err = require("cwiki.config").setup(CwikiGlobalState.config, opts)
  if err then error(err) end
end

-- Return a value from the plugin configuration
local function get_config_value(value)
  if not is_initialised() then init() end
  return CwikiGlobalState.config:get(value)
end

-- Return the buffer_state for the received bufnr
local function buffer_states(bufnr, flags)
  if not is_initialised() then init() end
  local flags = flags or {}
  if flags.create then
    CwikiGlobalState.buffer_states[bufnr] = CwikiGlobalState.buffer_states[bufnr] or {}
    return CwikiGlobalState.buffer_states[bufnr]
  else
    return CwikiGlobalState.buffer_states[bufnr]
  end
end

-- Register a wiki in the current nvim session, or return an error
--
-- NOTE: this does not permanently register the wiki
--
-- The received wiki must be a table with the following structure:
--  • path (string):  Path of the wiki root directory
--  • name (string?): Name of the wiki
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

-- Expand each entry in the pages table
local function _expand_wiki_data_pages(path, data)
  local path = assert(path)
  local data = assert(data)
  local pages = {}
  for _,page in ipairs(data) do
    if page.paths then
      for _,p in ipairs(page.paths) do
        pages[util.resolve_path(vim.fs.joinpath(path, p .. CWIKI_PAGE_FILE_EXT))] = page
      end
    elseif page.path then
      pages[util.resolve_path(vim.fs.joinpath(path, page.path .. CWIKI_PAGE_FILE_EXT))] = page
    end
  end
  return pages
end

-- Load wiki datafile into wiki table and global state and return wiki; if
-- there are any errors, return the error
--
-- Errors if called without initialising the plugin's global state
local function load_wiki(wiki)
  local wiki = wiki or {}
  if wiki.loaded then return wiki end
  if not wiki or not wiki.path then return nil, "Wiki is ill-formed" end

  wiki.path = util.resolve_path(wiki.path)

  CwikiGlobalState.loaded = assert(CwikiGlobalState).loaded or {}
  local cached = CwikiGlobalState.loaded[wiki.path]
  if cached then return cached end

  local datadir, err = find_wiki_datadir(wiki)
  if err then return nil, err end

  local datafile_path = vim.fs.joinpath(datadir, "wiki.yaml")
  local stat = vim.uv.fs_stat(datafile_path)
  if not stat then return nil, string.format("Could not find file: %s", datafile_path) end

  local data, err = require("cwiki.yaml").load_file(datafile_path)
  if err then return nil, err end

  wiki.data = data
  wiki.pages = _expand_wiki_data_pages(wiki.path, data.pages)
  wiki.loaded = true
  if data.name then wiki.name = data.name end
  CwikiGlobalState.loaded[wiki.path] = wiki
  return wiki
end

-- Validate received uri
local function _make_uri(o)
  return {
    protocol = assert(o.protocol),
    root = assert(o.root),
    res = assert(o.res),
    ext = assert(o.ext),
  }
end

-- Return the URI for the index page of the received wiki, or an error
local function uri_from_wiki_index_page(wiki)
  if not wiki.loaded then return nil, "Wiki is not loaded" end
  if not wiki.data or not wiki.data.index then return "Wiki has no data/index page" end
  return _make_uri{
    protocol = CWIKI_PROTOCOL,
    root = wiki.path,
    res = wiki.data.index,
    ext = CWIKI_PAGE_FILE_EXT,
  }
end

-- Return the URI for a cwiki buffer, or an error if the buffer is not a cwiki
-- buffer
local function uri_from_cwiki_buffer(bufnr)
  local buffer_state = vim.b[bufnr].cwiki
  if not buffer_state then return nil, "Buffer is not a cwiki buffer" end
  local wiki_path = buffer_state.wiki_path
  return _make_uri{
    protocol = CWIKI_PROTOCOL,
    root = wiki_path,
    res = vim.fn.fnamemodify(vim.fs.relpath(wiki_path, vim.api.nvim_buf_get_name(bufnr)), ":r"),
    ext = CWIKI_PAGE_FILE_EXT,
  }
end

-- Interpret the received text as a resource location referenced by a link and
-- return the URI for that resource; if the text is invalid, return nil
local function uri_from_link_text(link_text, current_wiki_path)
  if type(link_text) ~= "string" then return nil end

  local file_protocol_match = link_text:match("^file://(.*)")
  if file_protocol_match then
    local ext = vim.fn.fnamemodify(file_protocol_match, ":e")
    return _make_uri{
      protocol = CWIKI_PROTOCOL_FILES,
      root = vim.fn.fnamemodify(file_protocol_match, ":h"),
      res = vim.fn.fnamemodify(file_protocol_match, ":t:r"),
      ext = #ext > 0 and "." .. ext or "",
    }
  end

  local unk_protocol_match = link_text:match("^(%a+)://")
  if unk_protocol_match then
    vim.print(string.format("Unknown protocol: %s", unk_protocol_match))
    return
  end

  local wikiname, wiki_page = link_text:match("^([^:]+):(.*)")
  if wikiname then
    local wiki
    for _,w in ipairs(CwikiGlobalState.registered_wikis) do
      if w.name == wikiname then
        wiki = w
        break
      end
    end

    if not wiki then
      vim.print(string.format("Can't find wiki '%s'; perhaps it is misspelt or not registered", wikiname))
      return
    end

    return _make_uri{
      protocol = CWIKI_PROTOCOL,
      root = wiki.path,
      res = wiki_page or wiki.data.index or "",
      ext = CWIKI_PAGE_FILE_EXT,
    }
  end

  return _make_uri{
    protocol = CWIKI_PROTOCOL,
    root = current_wiki_path,
    res = link_text,
    ext = CWIKI_PAGE_FILE_EXT,
  }
end

-- Convert URI to filesystem path
local function path_from_uri(uri)
  return vim.fs.joinpath(uri.root, uri.res .. uri.ext)
end

-- Convert URI to string representation
local function string_from_uri(uri)
  return uri.protocol .. "://" .. path_from_uri(uri)
end

-- Open/Edit the resource indicated by the recevied URI
--
-- Parameters:
--  • uri (table):   must be a valid URI table
--  • mods (table?): window modifiers for opening the resultant buffer
local function open_uri(uri, mods)
  -- eventually I want to change this to look for uri handlers listed in the global state
  if uri.protocol == CWIKI_PROTOCOL then
    local path = path_from_uri(uri)
    vim.cmd.edit(path)
  else
    vim.print(string.format("cwiki.open_uri: '%s' is currently unsupported", uri.protocol))
  end
end

-- Return the YAML document specified in the header of the received buffer
-- text, or an error if there was a parsing error, or nil if the buffer text
-- does not contain a YAML header
local function read_yaml_header(buf_text)
  assert(type(buf_text) == "string")
  local yaml = require("cwiki.yaml")
  local yaml_text = yaml.find_document_in_text(buf_text)
  if not yaml_text then return nil end
  local data, err = yaml.load_from_text(yaml_text)
  if err then return nil, string.format("Error loading YAML header: %s", err) end
  return data
end

-- Return the link text at the cursor in the window with the received
-- window_id, or nil if the cursor is not at a link
local function find_cursor_link_text(winid)
  local winid = winid or 0
  local linenr, colnr, line = util.cursor_line()
  local first, last = line:find(CWIKI_LINK_PATTERN)
  if not first then return nil end
  while last < colnr do
    first, last = line:find(CWIKI_LINK_PATTERN, last)
    if not first or first > colnr then return nil end
  end
  return line:sub(first, last):match(CWIKI_LINK_PATTERN)
end

local M = {}

M.buffer_states            = buffer_states
M.find_cursor_link_text    = find_cursor_link_text
M.find_wiki_datadir        = find_wiki_datadir
M.get_config_value         = get_config_value
M.get_registered_wikis     = get_registered_wikis
M.init                     = init
M.is_initialised           = is_initialised
M.load_wiki                = load_wiki
M.ns                       = ns
M.open_uri                 = open_uri
M.path_from_uri            = path_from_uri
M.read_yaml_header         = read_yaml_header
M.register_wiki            = register_wiki
M.setup                    = setup
M.string_from_uri          = string_from_uri
M.uri_from_cwiki_buffer    = uri_from_cwiki_buffer
M.uri_from_link_text       = uri_from_link_text
M.uri_from_wiki_index_page = uri_from_wiki_index_page

return M
