-- Stoeckie Zigbee Temperature: a plain Zigbee temperature sensor the stock drivers have no fingerprint for.
--
-- SONOFF SNZB-02LD (temperature probe on a cable, 3-12-2026): the stock Zigbee Humidity Sensor driver knows the
-- SNZB-02P, 02B, 02M, 02DR2 and 02UL but not this one, so it would join as a "Zigbee Thing" without values.
-- Nothing special here: temperature (cluster 0x0402) and battery (0x0001) through the standard handlers.
local capabilities = require "st.capabilities"
local ZigbeeDriver = require "st.zigbee"
local defaults = require "st.zigbee.defaults"
local data_types = require "st.zigbee.data_types"
local log = require "log"

local BUILD = "2026-12-03a"

-- A probe on a heating pipe changes fast: report after 0.3 degrees, at most every 30 s, at least every 10 minutes.
local TEMPERATURE = { cluster = 0x0402, attribute = 0x0000, minimum_interval = 30, maximum_interval = 600,
  data_type = data_types.Int16, reportable_change = 30 }

-- which sensor is this: needed to give another model its own fingerprint
local function who(device)
  local ok, text = pcall(function()
    return string.format("manufacturer %q model %q", tostring(device:get_manufacturer()), tostring(device:get_model()))
  end)
  log.info("[ztemp] " .. tostring(device.label) .. ": " .. (ok and text or "manufacturer and model unknown"))
end

local function init(_, device)
  who(device)
  pcall(function() device:add_configured_attribute(TEMPERATURE) end)
  pcall(function() device:add_monitored_attribute(TEMPERATURE) end)
end

local function fresh(_, device)
  who(device)
  pcall(function() device:configure() end)
  pcall(function() device:refresh() end)
end

local template = {
  supported_capabilities = { capabilities.temperatureMeasurement, capabilities.battery, capabilities.refresh },
  lifecycle_handlers = { init = init, added = fresh, doConfigure = fresh, driverSwitched = fresh },
}
defaults.register_for_default_handlers(template, template.supported_capabilities)

log.info("[ztemp] Stoeckie Zigbee Temperature driver starting, build " .. BUILD)
ZigbeeDriver("stoeckie-zigbee-temp", template):run()
