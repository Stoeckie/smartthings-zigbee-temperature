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

local BUILD = "2026-12-05b"

local zcl_clusters = require "st.zigbee.zcl.clusters"

-- A probe on a heating pipe changes fast: report after 0.3 degrees, at most every 30 s, at least every 10 minutes.
-- Both can be changed per device (settings reportChange and maxInterval): a probe on a hot water pipe that must
-- show when the water stops needs a report on a plateau too (e.g. 0.1 degrees and 60 s), at some battery cost.
local function reporting(device)
  local prefs = device.preferences or {}
  local change = tonumber(prefs.reportChange) or 0.3
  local max = math.floor(tonumber(prefs.maxInterval) or 600)
  if change < 0.1 then change = 0.1 elseif change > 5 then change = 5 end
  if max < 60 then max = 60 elseif max > 3600 then max = 3600 end
  return { cluster = 0x0402, attribute = 0x0000, minimum_interval = 30, maximum_interval = max,
    data_type = data_types.Int16, reportable_change = math.floor(change * 100 + 0.5) }
end

-- which sensor is this: needed to give another model its own fingerprint
local function who(device)
  local ok, text = pcall(function()
    return string.format("manufacturer %q model %q", tostring(device:get_manufacturer()), tostring(device:get_model()))
  end)
  log.info("[ztemp] " .. tostring(device.label) .. ": " .. (ok and text or "manufacturer and model unknown"))
end

local send_reporting

local function init(_, device)
  who(device)
  local r = reporting(device)
  pcall(function() device:add_configured_attribute(r) end)
  pcall(function() device:add_monitored_attribute(r) end)
  -- settings other than the defaults: make sure the probe has them (it may have missed an earlier change)
  if r.reportable_change ~= 30 or r.maximum_interval ~= 600 then send_reporting(device, "start") end
end

-- send the reporting settings to the probe (it takes them at its next check-in with the hub)
send_reporting = function(device, why)
  local r = reporting(device)
  pcall(function() device:add_configured_attribute(r) end)
  pcall(function() device:add_monitored_attribute(r) end)
  local ok, err = pcall(function()
    device:send(zcl_clusters.TemperatureMeasurement.attributes.MeasuredValue:configure_reporting(device,
      r.minimum_interval, r.maximum_interval, r.reportable_change))
  end)
  log.info(string.format("[ztemp] %s: report after %.1f degrees, at least every %d s (%s)%s", tostring(device.label),
    r.reportable_change / 100, r.maximum_interval, why, ok and "" or (" failed: " .. tostring(err))))
end

local function info_changed(_, device, _, args)
  local old = args and args.old_st_store and args.old_st_store.preferences or {}
  local prefs = device.preferences or {}
  if old.reportChange == prefs.reportChange and old.maxInterval == prefs.maxInterval then return end
  send_reporting(device, "settings changed")
end

-- refresh: read the temperature and battery, and send the reporting settings again (also after a driver update)
local function refresh(_, device)
  pcall(function() device:send(zcl_clusters.TemperatureMeasurement.attributes.MeasuredValue:read(device)) end)
  pcall(function() device:send(zcl_clusters.PowerConfiguration.attributes.BatteryPercentageRemaining:read(device)) end)
  send_reporting(device, "refresh")
end

local function fresh(_, device)
  who(device)
  pcall(function() device:configure() end)
  pcall(function() device:refresh() end)
end

local template = {
  supported_capabilities = { capabilities.temperatureMeasurement, capabilities.battery, capabilities.refresh },
  lifecycle_handlers = { init = init, added = fresh, doConfigure = fresh, driverSwitched = fresh,
    infoChanged = info_changed },
  capability_handlers = { [capabilities.refresh.ID] = { [capabilities.refresh.commands.refresh.NAME] = refresh } },
}
defaults.register_for_default_handlers(template, template.supported_capabilities)

log.info("[ztemp] Stoeckie Zigbee Temperature driver starting, build " .. BUILD)
ZigbeeDriver("stoeckie-zigbee-temp", template):run()
