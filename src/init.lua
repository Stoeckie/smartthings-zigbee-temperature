-- Stoeckie Zigbee Temperature: a plain Zigbee temperature sensor the stock drivers have no fingerprint for.
--
-- SONOFF SNZB-02LD (temperature probe on a cable, 3-12-2026): the stock Zigbee Humidity Sensor driver knows the
-- SNZB-02P, 02B, 02M, 02DR2 and 02UL but not this one, so it would join as a "Zigbee Thing" without values.
-- Temperature (cluster 0x0402) and battery (0x0001).
--
-- Reporting settings (build 2026-12-05c): the probe is a sleepy end device. It only listens for a few seconds after
-- it sent something, so a ConfigureReporting sent at another moment is lost (seen 5-12: settings 0.15 degrees and
-- 60 s were sent, the probe kept reporting in whole degrees). The driver therefore sends the wanted settings right
-- after each temperature report until the probe confirms them (ConfigureReportingResponse, status success).
local capabilities = require "st.capabilities"
local ZigbeeDriver = require "st.zigbee"
local defaults = require "st.zigbee.defaults"
local data_types = require "st.zigbee.data_types"
local zcl_clusters = require "st.zigbee.zcl.clusters"
local log = require "log"

local BUILD = "2026-12-05c"

local TempMeasurement = zcl_clusters.TemperatureMeasurement
local CONFIGURE_REPORTING_RESPONSE = 0x07

-- default: report after 0.3 degrees, at most every 30 s, at least every 10 minutes; per device in the settings
local function reporting(device)
  local prefs = device.preferences or {}
  local change = tonumber(prefs.reportChange) or 0.3
  local min = math.floor(tonumber(prefs.minInterval) or 30)
  local max = math.floor(tonumber(prefs.maxInterval) or 600)
  if change < 0.1 then change = 0.1 elseif change > 5 then change = 5 end
  if min < 5 then min = 5 elseif min > 300 then min = 300 end
  if max < 60 then max = 60 elseif max > 3600 then max = 3600 end
  if max <= min then max = min + 60 end
  return { cluster = 0x0402, attribute = 0x0000, minimum_interval = min, maximum_interval = max,
    data_type = data_types.Int16, reportable_change = math.floor(change * 100 + 0.5) }
end

local function key(r)
  return string.format("%d/%d/%d", r.minimum_interval, r.maximum_interval, r.reportable_change)
end

-- which sensor is this: needed to give another model its own fingerprint
local function who(device)
  local ok, text = pcall(function()
    return string.format("manufacturer %q model %q", tostring(device:get_manufacturer()), tostring(device:get_model()))
  end)
  log.info("[ztemp] " .. tostring(device.label) .. ": " .. (ok and text or "manufacturer and model unknown"))
end

-- send the wanted settings (only useful while the probe is awake: right after it reported)
local function send_reporting(device, why)
  local r = reporting(device)
  pcall(function() device:add_configured_attribute(r) end)
  pcall(function() device:add_monitored_attribute(r) end)
  device:set_field("rep_sent", key(r))
  local ok, err = pcall(function()
    device:send(TempMeasurement.attributes.MeasuredValue:configure_reporting(device,
      r.minimum_interval, r.maximum_interval, r.reportable_change))
  end)
  log.info(string.format("[ztemp] %s: asking to report after %.2f degrees, every %d to %d s (%s)%s",
    tostring(device.label), r.reportable_change / 100, r.minimum_interval, r.maximum_interval, why,
    ok and "" or (" failed: " .. tostring(err))))
end

local function pending(device)
  return device:get_field("rep_ok") ~= key(reporting(device))
end

local function temperature_report(_, device, value, _)
  local offset = tonumber((device.preferences or {}).tempOffset) or 0
  local c = value.value / 100 + offset
  device:emit_event(capabilities.temperatureMeasurement.temperature({ value = math.floor(c * 100 + 0.5) / 100, unit = "C" }))
  -- the probe is awake now: this is the moment to give it settings it has not confirmed yet (at most every 60 s)
  local last = device:get_field("rep_try") or 0
  if pending(device) and os.time() - last >= 60 then
    device:set_field("rep_try", os.time())
    send_reporting(device, "probe awake")
  end
end

local function configure_response(_, device, zb_rx)
  local ok = false
  pcall(function()
    local recs = zb_rx.body.zcl_body.config_records or {}
    if #recs == 0 then
      ok = zb_rx.body.zcl_body.global_status and zb_rx.body.zcl_body.global_status.value == 0
    else
      ok = true
      for _, rec in ipairs(recs) do
        if rec.status.value ~= 0 then ok = false end
      end
    end
  end)
  if ok and device:get_field("rep_sent") then
    device:set_field("rep_ok", device:get_field("rep_sent"), { persist = true })
  end
  log.info(string.format("[ztemp] %s: reporting settings %s", tostring(device.label), ok and "confirmed by the probe" or "refused by the probe"))
end

local function init(_, device)
  who(device)
  local r = reporting(device)
  pcall(function() device:add_configured_attribute(r) end)
  pcall(function() device:add_monitored_attribute(r) end)
end

local function info_changed(_, device, _, args)
  local old = args and args.old_st_store and args.old_st_store.preferences or {}
  local prefs = device.preferences or {}
  if old.reportChange == prefs.reportChange and old.maxInterval == prefs.maxInterval
    and old.minInterval == prefs.minInterval then return end
  device:set_field("rep_try", 0)
  log.info("[ztemp] " .. tostring(device.label) .. ": new reporting settings, sent at the next report of the probe")
end

local function refresh(_, device)
  pcall(function() device:send(TempMeasurement.attributes.MeasuredValue:read(device)) end)
  pcall(function() device:send(zcl_clusters.PowerConfiguration.attributes.BatteryPercentageRemaining:read(device)) end)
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
  zigbee_handlers = {
    attr = { [TempMeasurement.ID] = { [TempMeasurement.attributes.MeasuredValue.ID] = temperature_report } },
    global = { [TempMeasurement.ID] = { [CONFIGURE_REPORTING_RESPONSE] = configure_response } },
  },
}
defaults.register_for_default_handlers(template, template.supported_capabilities)

log.info("[ztemp] Stoeckie Zigbee Temperature driver starting, build " .. BUILD)
ZigbeeDriver("stoeckie-zigbee-temp", template):run()
