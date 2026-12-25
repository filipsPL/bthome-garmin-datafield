import Toybox.Lang;
import Toybox.Math;

// Altitude from a sensor's pressure, calibrated against a known starting
// altitude (setAltitude) and GPS.
//
// Height changes are summed packet by packet with the hypsometric equation,
// using the sensor's own temperature and humidity (warm or humid air is
// lighter, so the same pressure step is a bigger height step). That gives a
// smooth relative height. The offset to true altitude comes from the
// starting altitude, or without one from a plain average of (GPS - relative).
// After that a slow filter follows GPS, and with it weather drift.
class SensorAltimeter {

    const DRIFT_S = 900.0;    // time constant of the slow calibration
    const SCATTER_S = 60.0;   // window for judging GPS altitude noise
    const GOOD_DEV_M = 5.0;   // GPS noisier than this counts for less
    const READY_S = 30;       // calibration time needed before recording
    const READY_N = 5;        // and calibration samples

    var altitude = null;      // Float, m; null until the first GPS sample
    var ready = false;        // calibrated well enough to record

    hidden var _p = null;     // previous pressure, hPa
    hidden var _rel = 0.0;    // height above the first packet, m
    hidden var _offset = 0.0;
    hidden var _known = false; // starting altitude given, not from GPS
    hidden var _n = 0;        // calibration samples so far
    hidden var _secs = 0.0;   // calibration time so far
    hidden var _mean = 0.0;   // short-term mean of (GPS - relative)
    hidden var _dev = 0.0;    // mean absolute deviation from it

    // Call once per new pressure packet. p: hPa, t: C or null, h: % or null,
    // gps: GPS altitude in m, or null when the fix isn't good enough,
    // dt: seconds since the previous packet.
    function update(p, t, h, gps, dt) {
        if (p <= 0) { return; }
        if (_p != null) {
            // 29.271 = R_dry / g, in m per K
            _rel += 29.271 * virtualTemp(p, t, h) * Math.ln(_p / p);
        }
        _p = p;
        if (gps != null) {
            calibrate(gps - _rel, (dt > 60) ? 60.0 : dt.toFloat());
        }
        if (_n > 0 || _known) { altitude = _rel + _offset; }
    }

    // Sets the altitude now, e.g. from a watch calibrated just before the
    // start. From here on GPS only corrects it slowly (DRIFT_S): averaging
    // GPS from scratch would let a poor first few minutes set the level.
    // Needs a pressure packet first; returns false without one.
    function setAltitude(a) {
        if (_p == null) { return false; }
        _offset = a.toFloat() - _rel;
        _known = true;
        altitude = a.toFloat();
        ready = true;
        return true;
    }

    hidden function calibrate(x, dt) {
        _n++;
        if (_n == 1) {
            _mean = x;
            if (!_known) { _offset = x; }
            return;
        }
        _secs += dt;
        var first = 1.0 / _n;
        var a = larger(first, dt / SCATTER_S);
        var d = x - _mean;
        _dev += a * (d.abs() - _dev);
        _mean += a * d;

        // A jump well outside the usual scatter is a GPS glitch: limit it.
        var lim = 3 * larger(_dev, 2.0);
        if (x > _mean + lim) { x = _mean + lim; }
        if (x < _mean - lim) { x = _mean - lim; }

        var w = 1.0;
        if (_dev > GOOD_DEV_M) {
            w = GOOD_DEV_M / _dev;
            w = w * w;
        }
        var g = w * dt / DRIFT_S;
        if (!_known) { g = larger(first, g); }
        _offset += g * (x - _offset);
        if (_n >= READY_N && _secs >= READY_S) { ready = true; }
    }

    // Temperature (K) at which dry air would be as dense as this humid air.
    // 15 C if the sensor reports no temperature, dry if no humidity.
    function virtualTemp(p, t, h) {
        if (t == null) { t = 15.0; }
        var k = t + 273.15;
        if (h == null) { return k; }
        var e = h / 100.0 * 6.112 * Math.pow(Math.E, 17.62 * t / (243.12 + t));
        return k / (1.0 - 0.378 * e / p);
    }

    hidden function larger(a, b) {
        return (a > b) ? a : b;
    }
}
