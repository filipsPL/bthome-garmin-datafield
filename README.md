# Xiaomi/ruuvitag/BTHome v2 Thermometer Data Field (Garmin Connect IQ data field)

A Garmin Connect IQ data field that reads up to three Xiaomi Smart Temperature and Humidity Monitor 3 Mini (LYWSD03MMCor compatible) Bluetooth thermometers flashed with the [pvvx ATC_MiThermometer](https://github.com/pvvx/ATC_MiThermometer) firmware, or [RuuviTag](https://ruuvi.com/) sensors. It passively listens to BLE advertisements (no connection is made), shows temperature, humidity and sensor battery on the watch, and records temperature, humidity and, where the sensor reports it (RuuviTag, BTHome), pressure to FIT record messages (graphed in Garmin Connect) and each sensor's last battery % to the session.

> [!NOTE]
> For Xiaomi Thermometers it **will not** work out of the box. First, you need to flash it with a new firmware. But this is *relatively simple* - no need to solder or open the box, 100% computational. See: [pvvx ATC_MiThermometer](https://github.com/pvvx/ATC_MiThermometer). It works with RuuviTag out of the box.

|                                    |                                    |
| ---------------------------------- | ---------------------------------- |
| ![foto](obrazki/Imagepipe_166.jpg) | ![foto](obrazki/Imagepipe_165.jpg) |
| ![foto](obrazki/plot1.png)         | ![foto](obrazki/plot2.png)         |

## Motivation and use cases

- Cheap sensors, such as Xiaomi Smart Temperature and Humidity Monitor 3 Mini (~8 EUR, ~8 USD, ~32 PLN) are small and cheap, and can be taken for a trip to measure environmental parameters in the backpack, in the pocket etc.
- Those can be used to monitor multiple comparmtents during a single activity: outside, in the pocket, near the body (not sure, however, what is the accuracy of measurements in this case)

## Features

- Reading environmental data from up to three sensors
- User defined set of variables: temperature / humidity / pressure (if all of these are avalable)
- Optional:
  - barometric pressure from Garmin device (if there is a baro sensor)
  - altitude from the GPS signal
  - accurate altitude calculated based on the pressure from the external sensor (RuuviTag) [see below](#altitude-from-sensor-pressure)

## Sensor setup

In TelinkMiFlasher, set **Advertising Type** to one of:

- **Custom** (pvvx format), or
- **ATC1441**, or
- **BTHome v2, UNENCRYPTED**

Encrypted formats and the Mi format are not supported. A shorter advertising interval means faster updates. Other brands' BTHome v2 sensors can also be selected by MAC (untested).

### RuuviTag

Stock Ruuvi firmware works as is: data format 5 (RAWv2, the default) and the older format 3 (RAWv1) are supported. The MAC setting works with format 5, which includes the MAC in the packet. RuuviTag reports battery voltage only; it is shown as a rough percentage (2.5 V = 0 %, 3.0 V = 100 %).

## Build

1. Install the Connect IQ SDK via the SDK Manager.
2. Generate a developer key (once):

   ```sh
   openssl genrsa -out developer_key.pem 4096
   openssl pkcs8 -topk8 -inform PEM -outform DER -in developer_key.pem -out developer_key.der -nocrypt
   ```

3. Build for a device:

   ```sh
   monkeyc -d fr945 -f monkey.jungle -o bin/MiTemp.prg -y developer_key.der
   ```

The simulator cannot see real BLE advertisements, so test on a real watch.

## Install

Install from the Connect IQ Store.

## Settings

- **Number of sensors**: 1, 2 or 3 (default 1).
- **Sensor 1/2/3** group:
  - **MAC address** (optional): 12 hex characters, e.g. `A4C138AABBCC`. Colons are allowed. A slot without a MAC takes the first compatible sensor heard that isn't assigned to another slot. For the first 30 s, a slot that records pressure only takes a sensor that reports pressure (RuuviTag), and the other slots only take sensors that don't; after that, any free slot takes any sensor. This sorts one Mi sensor and one RuuviTag into the right slots, but not two sensors of the same type: set the MAC whenever more than one compatible sensor is in range.
  - **Record to activity**: temperature only, + humidity (default), + pressure, or all three. Temperature is always recorded; battery always goes to the session summary. Fewer recorded fields means fewer graphs, and keeps the app within Garmin's limit on recorded data.
- **Altitude from sensor pressure** (default off): calculate, show and record altitude from the first sensor heard that reports pressure (RuuviTag, BTHome). Meant for watches with a poor barometer or none. See [Altitude from sensor pressure](#altitude-from-sensor-pressure).
- **Start altitude from watch** (default on; only used with the setting above): when you press Start, take the watch's altitude as the starting altitude. Calibrate the watch's altimeter just before. Only for watches with a barometer.
- **Watch sensors** group:
  - **Record GPS altitude** (default off): also record the GPS-derived altitude (m) to the activity, alongside the watch's own altitude. Useful on watches with a barometric altimeter, whose recorded altitude is barometric. Recorded only while the GPS fix is at least "usable".
  - **Record barometric pressure** (default off): also record the ambient (station, not sea-level) pressure from the watch's barometer, in hPa. Only on watches with a barometer.

## Display

- **1 sensor**: big temperature; below it humidity, pressure (if the sensor reports it) and, for RuuviTag, battery. Items that don't fit are dropped, battery first.
- **2-3 sensors**: a large field shows one row per sensor, e.g. `1: 21.5°  47%  B77%`. If a row is too narrow, battery is dropped first, then humidity.
- **Altitude** (if on) is shown next to the readings of the sensor it comes from, in m or ft following the watch settings. `~` means still calibrating, `--` no good GPS fix yet. The one-line view for 2-3 sensors leaves it out.
- **Small field**: temperatures only, e.g. `21.5° | 19.8° | 22.0°`.
- A row shows "searching" until its sensor is found. A "?" after a temperature means no data for 60 s.

## Altitude from sensor pressure

This will give you the ~accurate altitude based on the external pressure sensor, such as RuuviTag. Why? Some watches (eg my FR 945) have very poor barometric sensor resulting in high error in altitude...

Data from a sample ~10km run, with three intervals, on relativellt flat area (Warsaw DC). The most accurate altitude sensor is the one with stryd (still, it is barometer), next is the RuuviTag. The watch sensors (FR945) are completley off!

![altitude plot 1](obrazki/altitude1.png)

Errors against the LiDAR terrain model (Polish national 1 m model), same run:

| Method                              | Mean offset | Typical error (SD) | 95 % of the run within | Total ascent |
| ----------------------------------- | ----------: | -----------------: | ---------------------: | -----------: |
| LiDAR (reference)                   |           – |                  – |                      – |         50 m |
| Stryd (barometer in the foot pod) ¹ |      +0.9 m |              1.0 m |                  2.5 m |         46 m |
| **This data field (RuuviTag)** ²    |      +1.5 m |              2.4 m |                  6.0 m |         52 m |
| GPS, Polar M400                     |      +4.2 m |              5.9 m |                 14.9 m |         96 m |
| GPS, Forerunner 945                 |      +1.5 m |              8.2 m |                 20.4 m |        225 m |
| Forerunner 945 altitude             |      +0.7 m |             12.7 m |                 18.3 m |         77 m |
| Forerunner 945 barometer ¹          |      −2.3 m |             12.7 m |                 20.5 m |         74 m |

¹ Gives relative height only, so it was set to the LiDAR altitude at the start. The others are as recorded.<br>
² Recorded with the earlier version, which took its starting level from GPS and not from the watch.

*Mean offset* is how much too high or low the method reads on average, *SD* is how much the error varies around that. Total ascent is calculated from altitude smoothed over 30 s. This is one run, so treat the numbers as an example.

**Before you start, calibrate the watch's altimeter** to the known altitude of the place (see the altimeter section of the watch's manual). The rest is automatic.

- Height changes come from the sensor's pressure, corrected for air density with the sensor's own temperature and humidity.
- The starting level is the watch's altitude, read once when you first press Start (not after a pause or a stop and restart). The watch isn't used after that, because its barometer can drift.
- After the start, the level follows GPS altitude slowly (about 15 min), so weather changes and a wrong starting altitude are gradually corrected while GPS noise is smoothed out.
- The level comes from GPS alone, averaged at first, if the setting is off, the watch has no barometer, or the sensor is first heard more than 2 min after the start.
- Only a "good" GPS fix is used. When GPS altitude is noisy it counts for less, and sudden jumps are limited. Without a good fix, the last calibration is kept.
- The altitude is shown with a `~` until it has a starting level: at Start from the watch, or after at least 30 s of GPS calibration. It is recorded only after that. If the level comes from GPS alone, turn GPS on and wait a few minutes before starting.
- The temperature correction assumes the sensor measures the outside air. In a pocket, next to the body or in the sun it reads too warm, and climbs come out about 0.35 % too large per °C. The GPS calibration gradually removes this error.
- Wind on an exposed sensor changes the pressure slightly. Sheltered from wind but at air temperature is best.
- It is an extra graph. It doesn't replace the activity's own elevation or total ascent in Garmin Connect.

## Recorded to the activity file

- Per sensor, temperature in record messages, graphed in Garmin Connect as "S1 Temperature", etc. Humidity is recorded as "S1 Humidity", etc., only if chosen in "Record to activity".
- Per sensor, pressure (hPa) in record messages as "S1 Pressure", etc., only if chosen in "Record to activity", and only from sensors that report it (RuuviTag, BTHome).
- Per sensor, battery in the session summary as "S1 Battery", etc.
- Garmin limits a data field to 8 graphed values. Beyond that, the extras are left out, in this order of priority: sensor 1, 2, 3, sensor altitude, GPS altitude, watch pressure.
- Optional (see Settings): "Sensor Altitude" (m) in record messages, once calibrated.
- Optional (see Settings): "GPS Altitude" (m) and "Watch Pressure" (hPa) in record messages.

## Works with

Garmin devices:

- Forerunner 945
- Edge Explore 2

Sensors:

- Xiaomi Smart Temperature and Humidity Monitor 3 Mini
- Ruuvitag

## Limitations

- Continuous BLE scanning costs watch battery.
- If no packet arrives for 60 s, the value goes stale and a `?` marker is shown. The FIT record keeps the last value while stale.
- The app asks for the Positioning permission, used only for GPS altitude (recording it, and calibrating the sensor altitude).
