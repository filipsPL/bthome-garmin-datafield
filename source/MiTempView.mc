import Toybox.Activity;
import Toybox.Application;
import Toybox.FitContributor;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Position;
import Toybox.System;
import Toybox.WatchUi;

class MiTempView extends WatchUi.DataField {

    const STALE_MS = 60000;
    const MAX_SENSORS = 3;
    // Connect IQ gives a data field 32 bytes per record message: 8 floats.
    const MAX_RECORD_FIELDS = 8;
    hidden var _recordFields = 0;

    hidden var _scanner;
    hidden var _count;
    // Per sensor; an entry is null when that value isn't recorded.
    hidden var _fitTemp = [];
    hidden var _fitHum = [];
    hidden var _fitBatt = [];
    hidden var _fitPress = [];

    // sensorRecordN bits: humidity, pressure. Temperature and battery always.
    const REC_HUM = 1;
    const REC_PRESS = 2;
    hidden var _fitGpsAlt = null;
    hidden var _fitPressure = null;

    // Altitude from sensor pressure; _altimeter is null when it's off.
    hidden var _altimeter = null;
    hidden var _fitAlt = null;
    hidden var _altSlot = null;   // index of the sensor it follows
    hidden var _altSeen = null;   // pressureSeen of the last packet used
    hidden var _start = null;     // StartAltitude; null when that's off

    function initialize() {
        DataField.initialize();

        _count = readNumber("sensorCount", 1);
        if (_count < 1) { _count = 1; }
        if (_count > MAX_SENSORS) { _count = MAX_SENSORS; }

        var macs = new [_count];
        var wantsP = new [_count];
        for (var k = 0; k < _count; k++) {
            macs[k] = readString("sensorMac" + (k + 1));
            wantsP[k] = (readNumber("sensorRecord" + (k + 1), REC_HUM) & REC_PRESS) != 0;
        }
        if (readBool("recordSensorAltitude")) {
            _altimeter = new SensorAltimeter();
            if (readBool("startFromWatch")) { _start = new StartAltitude(); }
            preferPressure(macs, wantsP);
        }
        _scanner = new SensorScanner(_count, macs, wantsP);
        _scanner.start();

        // Field ids must match resources/fit/fitcontributions.xml:
        // sensor n (1..3) uses ids 3(n-1) temp, +1 humidity, +2 battery.
        for (var k = 0; k < _count; k++) {
            var n = (k + 1).toString();
            var rec = readNumber("sensorRecord" + n, REC_HUM);
            _fitTemp.add(recordField("temperature_" + n, 3 * k, "C"));
            _fitHum.add((rec & REC_HUM) == 0 ? null :
                recordField("humidity_" + n, 3 * k + 1, "%"));
            _fitBatt.add(createField("battery_" + n, 3 * k + 2, FitContributor.DATA_TYPE_UINT8,
                {:mesgType => FitContributor.MESG_TYPE_SESSION, :units => "%"}));
            // Sensor pressure (RuuviTag, BTHome): ids 11..13.
            _fitPress.add((rec & REC_PRESS) == 0 ? null :
                recordField("pressure_" + n, 11 + k, "hPa"));
        }

        if (_altimeter != null) {
            _fitAlt = recordField("sensor_altitude", 14, "m");
        }
        // Optional extra channels (ids 9, 10), off by default.
        if (readBool("recordGpsAltitude")) {
            _fitGpsAlt = recordField("gps_altitude", 9, "m");
        }
        if (readBool("recordPressure")) {
            _fitPressure = recordField("ambient_pressure", 10, "hPa");
        }
    }

    // A float field in the record message, or null if there's no room left.
    // Going over the limit is a fatal error that can't be caught.
    hidden function recordField(name, id, units) {
        if (_recordFields >= MAX_RECORD_FIELDS) { return null; }
        _recordFields++;
        return createField(name, id, FitContributor.DATA_TYPE_FLOAT,
            {:mesgType => FitContributor.MESG_TYPE_RECORD, :units => units});
    }

    // Altitude needs a pressure sensor: if no slot asks for one, make the
    // first slot without a MAC prefer it.
    hidden function preferPressure(macs, wantsP) {
        if (wantsP.indexOf(true) >= 0) { return; }
        for (var k = 0; k < _count; k++) {
            if (macs[k] == null || macs[k].length() == 0) {
                wantsP[k] = true;
                return;
            }
        }
    }

    hidden function readBool(key) {
        try {
            var v = Application.Properties.getValue(key);
            if (v instanceof Boolean) { return v; }
        } catch (e) {
        }
        return false;
    }

    hidden function readNumber(key, dflt) {
        try {
            var v = Application.Properties.getValue(key);
            if (v instanceof Number) { return v; }
            if (v instanceof String) {
                var n = v.toNumber();
                if (n != null) { return n; }
            }
        } catch (e) {
        }
        return dflt;
    }

    hidden function readString(key) {
        try {
            var v = Application.Properties.getValue(key);
            if (v instanceof String) { return v; }
        } catch (e) {
        }
        return null;
    }

    function stopScan() {
        _scanner.stop();
    }

    hidden function isFresh(slot) {
        var a = slot.age();
        return a != null && a < STALE_MS;
    }

    // Resuming from a pause calls onTimerResume, not this; restarting after a
    // stop does call this, and StartAltitude ignores it. Also called right
    // away if the field is loaded while the timer runs.
    function onTimerStart() {
        if (_start == null) { return; }
        var info = Activity.getActivityInfo();
        var elapsed = (info != null && info.elapsedTime != null) ? info.elapsedTime : 0;
        _start.timerStarted(System.getTimer(), elapsed);
    }

    function onTimerReset() {
        if (_start != null) { _start.timerReset(); }
    }

    // Called once a second; values written here go into the FIT record.
    function compute(info) {
        for (var k = 0; k < _count; k++) {
            var s = _scanner.slots[k];
            if (!isFresh(s)) {
                continue;
            }
            if (s.temperature != null) { _fitTemp[k].setData(s.temperature); }
            if (s.humidity != null && _fitHum[k] != null) { _fitHum[k].setData(s.humidity); }
            if (s.battery != null) { _fitBatt[k].setData(s.battery); }
            if (s.pressure != null && _fitPress[k] != null) { _fitPress[k].setData(s.pressure); }
        }

        if (_fitGpsAlt != null) {
            // Position.Info.altitude comes from GPS only, unlike info.altitude,
            // which is barometric on watches with a barometer.
            var p = Position.getInfo();
            if (p.altitude != null && p.accuracy >= Position.QUALITY_USABLE) {
                _fitGpsAlt.setData(p.altitude);
            }
        }
        if (_fitPressure != null && info has :ambientPressure && info.ambientPressure != null) {
            _fitPressure.setData(info.ambientPressure / 100.0);
        }
        if (_altimeter != null) { updateAltitude(info); }
    }

    // Feeds each new pressure packet to the altimeter. Follows the first
    // sensor that reports pressure and stays with it.
    hidden function updateAltitude(info) {
        for (var k = 0; k < _count && _altSlot == null; k++) {
            if (_scanner.slots[k].pressureSeen != null) { _altSlot = k; }
        }
        if (_altSlot == null) { return; }
        var s = _scanner.slots[_altSlot];
        if (s.pressureSeen != _altSeen) { feedAltimeter(s); }
        if (_start != null && isFresh(s)) {
            var baro = info has :ambientPressure && info.ambientPressure != null;
            var a = _start.take(System.getTimer(), info.altitude, baro);
            if (a != null) { _altimeter.setAltitude(a); }
        }
        if (_altimeter.ready && _fitAlt != null) { _fitAlt.setData(_altimeter.altitude); }
    }

    hidden function feedAltimeter(s) {
        var dt = (_altSeen == null) ? 0 : (s.pressureSeen - _altSeen) / 1000.0;
        _altSeen = s.pressureSeen;

        // GPS altitude, not info.altitude: that one comes from the watch's
        // barometer, whose errors this feature is meant to avoid. Only the
        // starting altitude may come from the watch.
        var pos = Position.getInfo();
        var gps = (pos.accuracy == Position.QUALITY_GOOD) ? pos.altitude : null;
        _altimeter.update(s.pressure, s.temperature, s.humidity, gps, dt);
    }

    // ---- formatting ------------------------------------------------------

    hidden function tempText(s, withUnit) {
        if (s.temperature == null) {
            return "--";
        }
        var t = s.temperature;
        var unit = "C";
        if (System.getDeviceSettings().temperatureUnits == System.UNIT_STATUTE) {
            t = t * 9.0 / 5.0 + 32.0;
            unit = "F";
        }
        var str = t.format("%.1f") + "°" + (withUnit ? unit : "");
        if (!isFresh(s)) {
            str += "?";
        }
        return str;
    }

    hidden function humText(s) {
        return (s.humidity != null) ? s.humidity.format("%.0f") + "%" : "--";
    }

    hidden function pressText(s) {
        return (s.pressure != null) ? s.pressure.format("%.0f") + "hPa" : null;
    }

    // Altitude for sensor k, null if it isn't the altitude sensor. "~" while
    // still calibrating, "--" before the first good GPS fix.
    hidden function altText(k) {
        if (_altimeter == null || (_altSlot == null ? _count > 1 : _altSlot != k)) {
            return null;
        }
        var feet = System.getDeviceSettings().elevationUnits == System.UNIT_STATUTE;
        var a = _altimeter.altitude;
        var unit = feet ? "ft" : "m";
        if (a == null) { return "--" + unit; }
        if (feet) { a = a / 0.3048; }
        return (_altimeter.ready ? "" : "~") + a.format("%.0f") + unit;
    }

    hidden function battText(s) {
        return (s.battery != null) ? s.battery.format("%d") + "%" : "--";
    }

    // Largest font in the list for which text fits in (w, h); null if none.
    hidden function fitFont(dc, text, fonts, w, h) {
        for (var i = 0; i < fonts.size(); i++) {
            if (dc.getFontHeight(fonts[i]) <= h && dc.getTextWidthInPixels(text, fonts[i]) <= w) {
                return fonts[i];
            }
        }
        return null;
    }

    // ---- drawing ---------------------------------------------------------

    function onUpdate(dc) {
        var bg = getBackgroundColor();
        var fg = (bg == Graphics.COLOR_BLACK) ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK;
        dc.setColor(fg, bg);
        dc.clear();

        if (_scanner.scanError) {
            dc.drawText(dc.getWidth() / 2, dc.getHeight() / 2, Graphics.FONT_SMALL, "BLE err",
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }
        if (_count == 1) {
            drawSingle(dc, fg, _scanner.slots[0]);
        } else {
            drawMulti(dc, fg);
        }
    }

    hidden function drawSingle(dc, fg, s) {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var j = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var searching = (s.lastSeen == null);
        var tStr = searching ? "Searching" : tempText(s, true);
        var dim = !searching && !isFresh(s);

        // Detail items, most important first: altitude (if on), humidity, pressure (if the
        // sensor reports it), battery (RuuviTag only). Dropped from the end
        // until the line fits.
        var items = [searching ? "--" : humText(s)];
        var alt = altText(0);
        if (alt != null && !searching) { items = [alt, items[0]]; }
        var p = pressText(s);
        if (p != null) { items.add(p); }
        if (s.kind == :ruuvi) { items.add("B" + battText(s)); }
        var small = [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY];

        if (h < 70) {
            drawFitted(dc, cx, h / 2, w * 0.95, h, [tStr], items, small);
            return;
        }

        var bigFont = (h >= 110) ? Graphics.FONT_NUMBER_MEDIUM : Graphics.FONT_MEDIUM;
        if (searching) {
            bigFont = Graphics.FONT_SMALL;
        }

        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.15, Graphics.FONT_XTINY, "SENSOR", j);

        dc.setColor(dim ? Graphics.COLOR_LT_GRAY : fg, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.47, bigFont, tStr, j);
        drawFitted(dc, cx, h * 0.80, w * 0.9, h * 0.3, [], items, small);
    }

    // Draws prefix + items joined by spaces, dropping trailing items until
    // the text fits in (maxW, maxH) with one of the fonts.
    hidden function drawFitted(dc, x, y, maxW, maxH, prefix, items, fonts) {
        var j = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var text = "";
        for (var n = items.size(); n >= 1; n--) {
            var parts = prefix.slice(0, null).addAll(items.slice(0, n));
            text = "";
            for (var i = 0; i < parts.size(); i++) {
                text += (i == 0 ? "" : "  ") + parts[i];
            }
            var f = fitFont(dc, text, fonts, maxW, maxH);
            if (f != null) {
                dc.drawText(x, y, f, text, j);
                return;
            }
        }
        dc.drawText(x, y, fonts[fonts.size() - 1], text, j);
    }

    // 2-3 sensors. Large field: one row per sensor, dropping battery and then
    // humidity if a row doesn't fit. Small field: all temperatures on one line.
    hidden function drawMulti(dc, fg) {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var maxW = w * 0.9;
        var j = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var rowFonts = [Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY];
        var allFonts = [Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY];
        var rowH = h / _count;

        if (rowH >= dc.getFontHeight(Graphics.FONT_XTINY)) {
            for (var k = 0; k < _count; k++) {
                var s = _scanner.slots[k];
                var label = (k + 1) + ": ";
                var texts;
                if (s.lastSeen == null) {
                    texts = [label + "searching", label + "--"];
                } else {
                    var t = tempText(s, false);
                    var alt = altText(k);
                    if (alt != null) { t += "  " + alt; }
                    texts = [
                        label + t + "  " + humText(s) + "  B" + battText(s),
                        label + t + "  " + humText(s),
                        label + t
                    ];
                    if (alt != null) { texts.add(label + tempText(s, false)); }
                }
                var text = null;
                var font = null;
                for (var i = 0; i < texts.size() && font == null; i++) {
                    var fonts = (i == texts.size() - 1) ? allFonts : rowFonts;
                    font = fitFont(dc, texts[i], fonts, maxW, rowH);
                    text = texts[i];
                }
                if (font == null) {
                    font = Graphics.FONT_XTINY;
                }
                var dim = s.lastSeen != null && !isFresh(s);
                dc.setColor(dim ? Graphics.COLOR_LT_GRAY : fg, Graphics.COLOR_TRANSPARENT);
                dc.drawText(w / 2, rowH * k + rowH / 2, font, text, j);
            }
            return;
        }

        // Too short for rows: temperatures only.
        var line = "";
        for (var k = 0; k < _count; k++) {
            var s = _scanner.slots[k];
            line += (k == 0 ? "" : " | ") + (s.lastSeen == null ? "--" : tempText(s, false));
        }
        var f = fitFont(dc, line, allFonts, maxW, h);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, h / 2, (f != null) ? f : Graphics.FONT_XTINY, line, j);
    }
}
