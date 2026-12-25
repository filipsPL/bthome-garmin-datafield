import Toybox.BluetoothLowEnergy;
import Toybox.Lang;
import Toybox.System;

// Passively listens for advertisements from a thermometer running the
// pvvx ATC_MiThermometer firmware. Nothing is paired or connected: the
// readings are taken straight from the advertising payload.
//
// Supported (unencrypted) advertising formats:
//   * pvvx "Custom"  - service data UUID 0x181A, 15 bytes, little-endian, x0.01
//   * atc1441        - service data UUID 0x181A, 13 bytes, big-endian, x0.1
//   * BTHome v2      - service data UUID 0xFCD2
// Also RuuviTag (manufacturer data, company id 0x0499), data formats 5 (RAWv2)
// and 3 (RAWv1), which add pressure.
// One tracked sensor and its latest readings.
class SensorSlot {
    var filterMac;            // uppercase hex, no separators, or null = auto
    var wantsPressure;        // slot records pressure: prefer a sensor that has it
    var locked = null;        // ScanResult of the device this slot follows
    var temperature = null;   // Float, degrees C
    var humidity = null;      // Float, %
    var pressure = null;      // Float, hPa (RuuviTag, BTHome)
    var pressureSeen = null;  // System.getTimer() of last packet with pressure
    var kind = null;          // :mi (0x181A), :bthome or :ruuvi
    var battery = null;       // Number, %
    var lastSeen = null;      // System.getTimer() of last good packet
    var mac = null;           // String from payload (null for BTHome)
    var rssi = null;

    function initialize(filter, wantsP) {
        filterMac = filter;
        wantsPressure = wantsP;
    }

    // Milliseconds since the last good packet, or null if none yet.
    function age() {
        if (lastSeen == null) {
            return null;
        }
        return System.getTimer() - lastSeen;
    }
}

class SensorScanner extends BluetoothLowEnergy.BleDelegate {

    var slots;                // Array of SensorSlot
    var scanError = false;

    hidden var _uuid181a;
    hidden var _uuidFcd2;

    const RUUVI_COMPANY_ID = 0x0499;

    // For this long after start, an auto slot only takes a sensor whose
    // pressure capability matches the slot's "record pressure" choice.
    const MATCH_GRACE_MS = 30000;
    hidden var _startTime = null;

    // macs: array of configured MAC strings (null/empty = take first unused sensor)
    // wantsP: array of Booleans, whether each slot records pressure
    function initialize(count, macs, wantsP) {
        BleDelegate.initialize();
        _uuid181a = BluetoothLowEnergy.stringToUuid("0000181a-0000-1000-8000-00805f9b34fb");
        _uuidFcd2 = BluetoothLowEnergy.stringToUuid("0000fcd2-0000-1000-8000-00805f9b34fb");
        slots = new [count];
        for (var k = 0; k < count; k++) {
            slots[k] = new SensorSlot(normaliseMac(macs[k]), wantsP[k]);
        }
    }

    function start() {
        _startTime = System.getTimer();
        BluetoothLowEnergy.setDelegate(self);
        BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_SCANNING);
    }

    function stop() {
        BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_OFF);
    }

    function onScanStateChange(scanState, status) {
        scanError = (status != BluetoothLowEnergy.STATUS_SUCCESS);
    }

    function onScanResults(scanResults) {
        for (var r = scanResults.next(); r != null; r = scanResults.next()) {
            handleResult(r);
        }
    }

    hidden function handleResult(r) {
        var reading = null;
        var data = r.getServiceData(_uuid181a);
        if (data != null) {
            reading = parse181a(data);
        } else {
            data = r.getServiceData(_uuidFcd2);
            if (data != null) {
                reading = parseBtHome(data);
            } else {
                data = r.getManufacturerSpecificData(RUUVI_COMPANY_ID);
                if (data != null) {
                    reading = parseRuuvi(data);
                }
            }
        }
        if (reading == null) {
            return;
        }
        var pMac = reading[:mac];

        // 1. A slot already following this device.
        var slot = null;
        for (var k = 0; k < slots.size() && slot == null; k++) {
            var s = slots[k];
            if (s.locked != null &&
                (r.isSameDevice(s.locked) || (pMac != null && pMac.equals(s.mac)))) {
                slot = s;
            }
        }

        if (slot == null) {
            // 2. A free slot configured with this device's MAC.
            var reserved = false;
            for (var k = 0; k < slots.size(); k++) {
                var s = slots[k];
                if (s.filterMac != null && matchesFilter(r, pMac, s.filterMac)) {
                    reserved = true;
                    if (s.locked == null && slot == null) {
                        slot = s;
                    }
                }
            }
            // 3. A free auto slot, unless the device belongs to a configured slot.
            if (slot == null && !reserved) {
                var inGrace = _startTime != null && System.getTimer() - _startTime < MATCH_GRACE_MS;
                slot = pickAutoSlot(reading[:p] != null, inGrace);
            }
            if (slot == null) {
                return;
            }
            slot.locked = r;
        }

        if (reading[:t] != null) { slot.temperature = reading[:t]; }
        if (reading[:h] != null) { slot.humidity = reading[:h]; }
        if (reading[:b] != null) { slot.battery = reading[:b]; }
        if (reading[:p] != null) {
            slot.pressure = reading[:p];
            slot.pressureSeen = System.getTimer();
        }
        slot.kind = reading[:k];
        if (pMac != null) { slot.mac = pMac; }
        slot.rssi = r.getRssi();
        slot.lastSeen = System.getTimer();
    }

    // First free auto slot whose "record pressure" choice matches whether the
    // sensor reports pressure. Outside the grace period, falls back to the
    // first free auto slot, so a mismatched setup still gets its sensors.
    function pickAutoSlot(hasPressure, inGrace) {
        var fallback = null;
        for (var k = 0; k < slots.size(); k++) {
            var s = slots[k];
            if (s.locked != null || s.filterMac != null) {
                continue;
            }
            if (s.wantsPressure == hasPressure) {
                return s;
            }
            if (fallback == null) {
                fallback = s;
            }
        }
        return inGrace ? null : fallback;
    }

    // Uses the MAC in the payload when there is one (0x181A formats).
    // BTHome has none: ask the watch for the advertiser address, then fall
    // back to the pvvx default name, which ends in the last 3 MAC bytes.
    hidden function matchesFilter(r, payloadMac, filter) {
        if (payloadMac != null) {
            return payloadMac.equals(filter);
        }
        if (r has :hasAddress) {
            var colon = "";
            var fwd = new [6]b;
            var rev = new [6]b;
            for (var k = 0; k < 6; k++) {
                var hx = filter.substring(k * 2, k * 2 + 2);
                colon += (k == 0 ? "" : ":") + hx;
                var v = hx.toNumberWithBase(16);
                fwd[k] = v;
                rev[5 - k] = v;
            }
            try {
                if (r.hasAddress(colon) || r.hasAddress(colon.toLower()) ||
                    r.hasAddress(fwd) || r.hasAddress(rev)) {
                    return true;
                }
            } catch (e) {
                // unsupported address form on this device: use the name
            }
        }
        var name = r.getDeviceName();
        if (name != null) {
            if (name.toUpper().find(filter.substring(6, 12)) != null) {
                return true;
            }
        }
        return false;
    }

    // ---- 0x181A: pvvx custom / atc1441 ---------------------------------

    function parse181a(d) {
        var o = 0;
        var n = d.size();
        // Some stacks return the AD header (len, 0x16, UUID) too: skip it.
        if (n >= 17 && d[1] == 0x16 && d[2] == 0x1A && d[3] == 0x18) {
            o = 4;
            n -= 4;
        }
        if (n >= 15) {
            // pvvx custom: MAC[6] (LSB first), int16 t x0.01, uint16 h x0.01,
            // uint16 mV, uint8 %, uint8 counter, uint8 flags
            return {
                :mac => hexBytes(d, o, 6, true),
                :t => d.decodeNumber(Lang.NUMBER_FORMAT_SINT16, {:offset => o + 6, :endianness => Lang.ENDIAN_LITTLE}) / 100.0,
                :h => d.decodeNumber(Lang.NUMBER_FORMAT_UINT16, {:offset => o + 8, :endianness => Lang.ENDIAN_LITTLE}) / 100.0,
                :b => d[o + 12],
                :k => :mi
            };
        }
        if (n == 13) {
            // atc1441: MAC[6] (MSB first), int16 t x0.1 BE, uint8 h, uint8 %,
            // uint16 mV BE, uint8 counter
            return {
                :mac => hexBytes(d, o, 6, false),
                :t => d.decodeNumber(Lang.NUMBER_FORMAT_SINT16, {:offset => o + 6, :endianness => Lang.ENDIAN_BIG}) / 10.0,
                :h => d[o + 8].toFloat(),
                :b => d[o + 9],
                :k => :mi
            };
        }
        return null;
    }

    // ---- 0xFCD2: BTHome v2 ----------------------------------------------

    function parseBtHome(d) {
        var n = d.size();
        if (n < 2) {
            return null;
        }
        var info = d[0];
        if ((info & 0x01) != 0 || ((info >> 5) & 0x07) != 2) {
            return null; // encrypted, or not v2
        }
        var t = null;
        var h = null;
        var b = null;
        var p = null;
        var i = 1;
        while (i < n) {
            var id = d[i];
            i += 1;
            var len = btHomeLen(id);
            if (len < 0 || i + len > n) {
                break; // unknown object: rest of packet can't be parsed
            }
            if (id == 0x01) {
                b = d[i];
            } else if (id == 0x02) {
                t = d.decodeNumber(Lang.NUMBER_FORMAT_SINT16, {:offset => i, :endianness => Lang.ENDIAN_LITTLE}) / 100.0;
            } else if (id == 0x45) {
                t = d.decodeNumber(Lang.NUMBER_FORMAT_SINT16, {:offset => i, :endianness => Lang.ENDIAN_LITTLE}) / 10.0;
            } else if (id == 0x03) {
                h = d.decodeNumber(Lang.NUMBER_FORMAT_UINT16, {:offset => i, :endianness => Lang.ENDIAN_LITTLE}) / 100.0;
            } else if (id == 0x2E) {
                h = d[i].toFloat();
            } else if (id == 0x04) {
                p = (d[i] | (d[i + 1] << 8) | (d[i + 2] << 16)) / 100.0;
            }
            i += len;
        }
        if (t == null && h == null && b == null && p == null) {
            return null;
        }
        return {:mac => null, :t => t, :h => h, :b => b, :p => p, :k => :bthome};
    }

    // Payload size of a BTHome v2 object id, -1 if unknown.
    hidden function btHomeLen(id) {
        if (id <= 0x01) { return 1; }                       // packet id, battery
        if (id <= 0x03) { return 2; }                       // temp, humidity
        if (id <= 0x05) { return 3; }                       // pressure, illuminance
        if (id <= 0x08) { return 2; }                       // mass kg/lb, dewpoint
        if (id == 0x09) { return 1; }                       // count
        if (id <= 0x0B) { return 3; }                       // energy, power
        if (id <= 0x0E) { return 2; }                       // voltage, pm2.5, pm10
        if (id <= 0x11) { return 1; }                       // binary
        if (id <= 0x14) { return 2; }                       // co2, voc, moisture
        if (id <= 0x2F) { return 1; }                       // binary sensors, hum8, moist8
        if (id == 0x3A) { return 1; }                       // button
        if (id <= 0x3D && id >= 0x3C) { return 2; }         // dimmer, count16
        if (id == 0x3E) { return 4; }                       // count32
        if (id >= 0x3F && id <= 0x41) { return 2; }         // rotation, distance
        if (id == 0x42) { return 3; }                       // duration
        if (id >= 0x43 && id <= 0x45) { return 2; }         // current, speed, temp x0.1
        if (id == 0x46) { return 1; }                       // uv index
        if (id >= 0x47 && id <= 0x4A) { return 2; }         // volume, voltage x0.1
        if (id == 0x4B) { return 3; }                       // gas
        if (id >= 0x4C && id <= 0x50) { return 4; }         // gas32, energy32, ...
        if (id >= 0x51 && id <= 0x52) { return 2; }         // acceleration, gyro
        if (id == 0xF0) { return 2; }                       // device type id
        if (id == 0xF1) { return 4; }                       // firmware version
        if (id == 0xF2) { return 3; }                       // firmware version
        return -1;
    }

    // ---- 0x0499: RuuviTag -----------------------------------------------

    function parseRuuvi(d) {
        var o = 0;
        var n = d.size();
        // Some stacks may include the company id (LSB first): skip it.
        if (n >= 2 && d[0] == 0x99 && d[1] == 0x04 && (n == 26 || n == 16)) {
            o = 2;
            n -= 2;
        }
        if (n >= 24 && d[o] == 0x05) {
            // RAWv2, big-endian: int16 t x0.005, uint16 h x0.0025,
            // uint16 p +50000 Pa, accel[3], uint16 power (11 bits mV-1600,
            // 5 bits tx), movement, uint16 seq, MAC[6]. All-ones = invalid.
            var ti = d.decodeNumber(Lang.NUMBER_FORMAT_SINT16, {:offset => o + 1, :endianness => Lang.ENDIAN_BIG});
            var hi = d.decodeNumber(Lang.NUMBER_FORMAT_UINT16, {:offset => o + 3, :endianness => Lang.ENDIAN_BIG});
            var pi = d.decodeNumber(Lang.NUMBER_FORMAT_UINT16, {:offset => o + 5, :endianness => Lang.ENDIAN_BIG});
            var pw = d.decodeNumber(Lang.NUMBER_FORMAT_UINT16, {:offset => o + 13, :endianness => Lang.ENDIAN_BIG});
            var mv = pw >> 5;
            return {
                :mac => hexBytes(d, o + 18, 6, false),
                :t => (ti == -32768) ? null : ti * 0.005,
                :h => (hi == 0xFFFF) ? null : hi * 0.0025,
                :p => (pi == 0xFFFF) ? null : (pi + 50000) / 100.0,
                :b => (mv == 0x7FF) ? null : ruuviBatteryPct(mv + 1600),
                :k => :ruuvi
            };
        }
        if (n >= 14 && d[o] == 0x03) {
            // RAWv1: uint8 h x0.5, temp sign+7-bit integer, uint8 fraction
            // x0.01, uint16 p +50000 Pa BE, accel[3], uint16 mV BE. No MAC.
            var tInt = d[o + 2];
            var t = (tInt & 0x7F) + d[o + 3] / 100.0;
            if ((tInt & 0x80) != 0) { t = -t; }
            return {
                :mac => null,
                :t => t,
                :h => d[o + 1] * 0.5,
                :p => (d.decodeNumber(Lang.NUMBER_FORMAT_UINT16, {:offset => o + 4, :endianness => Lang.ENDIAN_BIG}) + 50000) / 100.0,
                :b => ruuviBatteryPct(d.decodeNumber(Lang.NUMBER_FORMAT_UINT16, {:offset => o + 12, :endianness => Lang.ENDIAN_BIG})),
                :k => :ruuvi
            };
        }
        return null;
    }

    // RuuviTag reports battery voltage only. Rough CR2477 mapping:
    // 2.5 V or less = 0 %, 3.0 V or more = 100 %, linear in between.
    hidden function ruuviBatteryPct(mv) {
        var pct = (mv - 2500) / 5;
        if (pct < 0) { pct = 0; }
        if (pct > 100) { pct = 100; }
        return pct;
    }

    // ---- helpers -------------------------------------------------------

    hidden function hexBytes(d, offset, count, reversed) {
        var s = "";
        for (var k = 0; k < count; k++) {
            var idx = reversed ? offset + count - 1 - k : offset + k;
            s += d[idx].format("%02X");
        }
        return s;
    }

    hidden function normaliseMac(m) {
        if (m == null || !(m instanceof String)) {
            return null;
        }
        var chars = m.toUpper().toCharArray();
        var out = "";
        for (var k = 0; k < chars.size(); k++) {
            var c = chars[k];
            if ((c >= '0' && c <= '9') || (c >= 'A' && c <= 'F')) {
                out += c.toString();
            }
        }
        return out.length() == 12 ? out : null;
    }
}
