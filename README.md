# Stoeckie Zigbee Temperature (SmartThings Edge driver)

Zigbee temperature sensors that the stock SmartThings drivers have no fingerprint for. Without a driver they join as a "Zigbee Thing" without values.

| Sensor | Zigbee manufacturer / model | Shows |
|---|---|---|
| SONOFF SNZB-02LD (temperature probe on a cable, IP65) | `SONOFF` / `SNZB-02LD` | temperature, battery |

Nothing special inside: temperature (cluster 0x0402) and battery (0x0001) through the standard handlers of the SmartThings Zigbee library. The sensor is asked to report after 0.3 °C change, at most every 30 seconds and at least every 10 minutes, which suits a probe on a heating pipe. The standard **Temperature offset** setting is there.

## Install

1. Enroll your hub in a channel that has this driver and install it.
2. Pair the sensor (Add device, Scan nearby; hold the button about 5 seconds).

A sensor that already joined as "Zigbee Thing" does not have to be paired again: open it in the app, menu, **Driver**, **Select different driver**, and choose Stoeckie Zigbee Temperature.

## Another model

On start and on pairing the driver logs the names the sensor reports: `[ztemp] <label>: manufacturer "..." model "..."`. With those two a fingerprint is one entry in `fingerprints.yaml`.

Tested 3-12-2026 with two SNZB-02LD on a SmartThings hub v2.

## Reporting settings (build 2026-12-05c)

Three settings per device:

* **Report after (degrees)**: send a value after this change (0.1 to 5, default 0.3).
* **Report at most every (seconds)**: shortest time between two values (5 to 300, default 30).
* **Report at least every (seconds)**: also send a value after this time without change (60 to 3600, default 600).

On a hot water pipe the temperature hardly changes while water flows, so with the defaults the probe may stay
silent for up to 10 minutes and the moment the flow stops is unknown. With 0.1 degrees and 60 seconds the end of a
flow shows within about a minute. Shorter intervals use more battery.

The probe is a sleepy device: it only listens for a moment after it sent a value. The driver therefore sends new
settings right after the next value of the probe and repeats that until the probe confirms them (the hub log shows
"reporting settings confirmed by the probe").
