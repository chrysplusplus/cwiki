-- Cwiki common functions
-- Date:       2026-12-11
-- Maintainer: chrysplusplus
-- License:    Public domain

-- Register a wiki
local function register_wiki(wiki)
  CwikiGlobalState.registered_wikis = CwikiGlobalState.registered_wikis or {}
  local register = CwikiGlobalState.registered_wikis
  local name = wiki.name or (#register + 1)
  local path = wiki.path and tostring(wiki.path) or ""
  register[#register + 1] = {
    name = name,
    path = path,
    loaded = false,
  }
end

-- Return error if wiki is invalid; otherwise nil
local function validate_wiki(wiki)
  if type(wiki) ~= "table" then return "Value must be a table" end
  if not wiki.name or type(wiki.name) ~= "string" then return "name must be a string" end
  if not wiki.path or type(wiki.path) ~= "string" then return "path must be a string" end
end

local M = {}

M.register_wiki = register_wiki
M.validate_wiki = validate_wiki

return M

