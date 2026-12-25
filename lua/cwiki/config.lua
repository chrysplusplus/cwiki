-- Cwiki default configuration
-- Date:       2026-12-10
-- Maintainer: chrysplusplus
-- License:    Public domain

local common = require "cwiki.common"

local util = require "cwiki.util"
local transform = util.transform
local defer = util.defer

-- Each configuration entry has the following table structure:
--    default: the default value
--    desc: description of configuration entry
--    pre: function that runs before setting value (which may modify the value,
--      but should not alter global state)
--    validation: function that returns errors for invalid values
--    post: function that runs after setting value (which does not receive the
--      value)
--
-- Any missing values are substituted with sane results (i.e. functions that do
-- nothing or return the received input only), but the default value will
-- always be provided. This table is also checked as a source of truth for
-- whether a configuration key is recognised.
local CONFIG_DEFAULTS = {
  inhibit_buffer_mappings = {
    default = false,
    desc = "Boolean controlling whether plugin should NOT create buffer mappings",
    validation = function (v) if type(v) ~= "boolean" then return "Value must be boolean" end end,
  },
  registered_wikis = {
    default = {},
    desc = [[
List of registered wikis for the wiki list.

The value must be a table with the following structure:
  • name (string): Name of wiki to show in list
  • path (string): Path to the root directory of the wiki]],
    validation = function (wikis)
      local errors = transform(defer(util.elements_of, wikis), common.validate_wiki)
      if #errors > 0 then
        return table.concat(errors, "\n")
      end
    end,
    post = function ()
      util.foreach(CwikiGlobalState.config.registered_wikis or {}, common.register_wiki)
    end,
  },
}

-- Return plugin config defaults
local function initialise_config()
  local config = {}
  for k,v in pairs(CONFIG_DEFAULTS) do
    config[k] = v.default
  end
  function config:get(key) return self[key] end
  return config
end

-- Call configuration hooks and set configuration value, assuming that the
-- value has been validated; error on unrecognised keys
local function set_cfg_val(config, key, value)
  local cfentry = assert(CONFIG_DEFAULTS[key])
  local value = cfentry.pre and cfentry.pre(value) or value
  config[key] = value
  if cfentry.post then cfentry.post() end
end

-- Overwrite the config table with the specified options; if there are any
-- errors, such as an unrecognised configuration key or a received value does
-- not pass validation checks, then the config table is not modified and an
-- error is returned
local function setup(config, opts)
  local config = config or {}
  local opts = opts and transform(defer(pairs, opts), function (k)
    local v = opts[k]
    local cfentry = CONFIG_DEFAULTS[k]
    if not cfentry then return string.format("Unrecognised config key: '%s'", k) end
    local validation_err = cfentry.validation and cfentry.validation(v)
    if validation_err then return string.format("Invalid value for '%s': %s", k, validation_err) end
    return { k, v }
  end) or {}

  local errors = transform(defer(util.elements_of, opts), util.stringp)
  if #errors > 0 then
    return nil, string.format("Errors found in configuration:\n%s", table.concat(errors, "\n"))
  end

  for k, v in util.collect_pairs(opts) do
    set_cfg_val(config, k, v)
  end

  return config
end

local M = {}

M.initialise_config = initialise_config
M.setup             = setup

return M

