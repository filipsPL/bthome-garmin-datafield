# Xiaomi/ruuvitag/BTHome v2 Thermometer Data Field (Garmin Connect IQ data field)

A Garmin Connect IQ data field that reads up to three Xiaomi Smart Temperature and Humidity Monitor 3 Mini (LYWSD03MMCor compatible) Bluetooth thermometers flashed with the [pvvx ATC_MiThermometer](https://github.com/pvvx/ATC_MiThermometer) firmware, or [RuuviTag](https://ruuvi.com/) sensors. It passively listens to BLE advertisements (no connection is made), shows temperature, humidity and sensor battery on the watch, and records temperature, humidity and, where the sensor reports it (RuuviTag, BTHome), pressure to FIT record messages (graphed in Garmin Connect) and each sensor's last battery % to the session.

> [!NOTE]
> For Xiaomi Thermometers it **will not** work out of the box. First, you need to flash it with a new firmware. But this is *relatively simple* - no need to solder or open the box, 100% computational. See: [pvvx ATC_MiThermometer](https://github.com/pvvx/ATC_MiThermometer).

|                                    |                                     |
| ---------------------------------- | ----------------------------------- |
| ![foto](obrazki/Imagepipe_166.jpg) | ![foto](obrazki/Imagepipe_165.jpg)  |
| ![foto](obrazki/plot1.png)         | ![foto](obrazki/plot2.png) |

## Motivation and use cases

- Cheap sensors, such as Xiaomi Smart Temperature and Humidity Monitor 3 Mini (~8 EUR, ~8 USD, ~32 PLN) are small and cheap, and can be taken for a trip to measure environmental parameters in the backpack, in the pocket etc.
- Those can be used to monitor multiple comparmtents during a single activity: outside, in the pocket, near the body (not sure, however, what is the accuracy of measurements in this case)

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
- **Watch sensors** group:
  - **Record GPS altitude** (default off): also record the GPS-derived altitude (m) to the activity, alongside the watch's own altitude. Useful on watches with a barometric altimeter, whose recorded altitude is barometric. Recorded only while the GPS fix is at least "usable".
  - **Record barometric pressure** (default off): also record the ambient (station, not sea-level) pressure from the watch's barometer, in hPa. Only on watches with a barometer.

## Display

- **1 sensor**: big temperature; below it humidity, pressure (if the sensor reports it) and, for RuuviTag, battery. Items that don't fit are dropped, battery first.
- **2-3 sensors**: a large field shows one row per sensor, e.g. `1: 21.5°  47%  B77%`. If a row is too narrow, battery is dropped first, then humidity.
- **Small field**: temperatures only, e.g. `21.5° | 19.8° | 22.0°`.
- A row shows "searching" until its sensor is found. A "?" after a temperature means no data for 60 s.

## Recorded to the activity file

- Per sensor, temperature in record messages, graphed in Garmin Connect as "S1 Temperature", etc. Humidity is recorded as "S1 Humidity", etc., only if chosen in "Record to activity".
- Per sensor, pressure (hPa) in record messages as "S1 Pressure", etc., only if chosen in "Record to activity", and only from sensors that report it (RuuviTag, BTHome).
- Per sensor, battery in the session summary as "S1 Battery", etc.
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
- The app asks for the Positioning permission, used only for GPS altitude.
