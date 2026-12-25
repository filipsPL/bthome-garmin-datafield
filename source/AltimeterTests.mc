import Toybox.Lang;
import Toybox.Math;
import Toybox.Test;

(:test)
function altColdClimb(logger as Logger) as Boolean {
    // 1000 m climb in 0 C air must read 1000 m, not the ~1055 m that a
    // standard-atmosphere (15 C) formula would give.
    var a = new SensorAltimeter();
    for (var i = 0; i <= 1000; i++) {
        a.update(pressureAt(i, 0.0), 0.0, null, (i == 0) ? 200.0 : null, 1);
    }
    logger.debug(a.altitude.toString());
    return (a.altitude - 1200.0).abs() < 1.5;
}

(:test)
function altHumidity(logger as Logger) as Boolean {
    // 30 C, 100 %, 1000 hPa: e = 42.4 hPa, so Tv is about 4.94 K higher.
    var a = new SensorAltimeter();
    var d = a.virtualTemp(1000.0, 30.0, 100.0) - a.virtualTemp(1000.0, 30.0, null);
    logger.debug(d.toString());
    return (d - 4.94).abs() < 0.1;
}

(:test)
function altNoGpsNoAltitude(logger as Logger) as Boolean {
    var a = new SensorAltimeter();
    for (var i = 0; i < 100; i++) { a.update(1000.0, 15.0, 50.0, null, 1); }
    return a.altitude == null && !a.ready;
}

(:test)
function altReadyAfter30s(logger as Logger) as Boolean {
    var a = new SensorAltimeter();
    for (var i = 0; i < 30; i++) { a.update(1000.0, 15.0, 50.0, 300.0, 1); }
    var early = a.ready;
    a.update(1000.0, 15.0, 50.0, 300.0, 1);
    return !early && a.ready && (a.altitude - 300.0).abs() < 0.01;
}

// Noisy GPS (+-10 m), steady climb and 1 hPa/h weather drift for 2 h.
(:test)
function altNoiseAndDrift(logger as Logger) as Boolean {
    var a = new SensorAltimeter();
    var worst = 0.0;
    Math.srand(1);
    for (var i = 0; i < 7200; i++) {
        var z = i * 0.1;
        var gps = 100.0 + z + (Math.rand() % 2001) / 100.0 - 10.0;
        a.update(pressureAt(z, 10.0) - i / 3600.0, 10.0, null, gps, 1);
        var err = (a.altitude - 100.0 - z).abs();
        if (i > 1800 && err > worst) { worst = err; }
    }
    logger.debug("worst error " + worst);
    return worst < 5.0;
}

// A 200 m GPS glitch lasting 10 s barely moves the result.
(:test)
function altGlitch(logger as Logger) as Boolean {
    var a = new SensorAltimeter();
    for (var i = 0; i < 1200; i++) {
        a.update(1000.0, 15.0, null, (i >= 1190) ? 500.0 : 300.0, 1);
    }
    logger.debug(a.altitude.toString());
    return (a.altitude - 300.0).abs() < 2.0;
}

// Start altitude known; GPS 15 m low for 10 min must pull it only a little.
(:test)
function altSeedGoodStart(logger as Logger) as Boolean {
    var a = new SensorAltimeter();
    var worst = 0.0;
    a.update(1000.0, 15.0, null, null, 0);
    if (!a.setAltitude(106.0) || !a.ready) { return false; }
    for (var i = 1; i <= 3600; i++) {
        a.update(1000.0, 15.0, null, (i < 600) ? 91.0 : 106.0, 1);
        var err = (a.altitude - 106.0).abs();
        if (err > worst) { worst = err; }
    }
    logger.debug("worst " + worst + ", end " + a.altitude);
    return worst < 8.0 && (a.altitude - 106.0).abs() < 1.0;
}

// Start altitude 12 m too high: kept at first, corrected by GPS within 1 h.
(:test)
function altSeedBadStart(logger as Logger) as Boolean {
    var a = new SensorAltimeter();
    a.update(1000.0, 15.0, null, null, 0);
    a.setAltitude(118.0);
    a.update(1000.0, 15.0, null, 106.0, 1);
    a.update(1000.0, 15.0, null, 106.0, 1);
    var early = a.altitude;
    for (var i = 0; i < 3600; i++) { a.update(1000.0, 15.0, null, 106.0, 1); }
    logger.debug("early " + early + ", end " + a.altitude);
    return early > 117.9 && (a.altitude - 106.0).abs() < 0.5;
}

// The start replaces a GPS calibration already under way, and the height
// climbed since the first packet doesn't leak into it.
(:test)
function altSeedReplacesGps(logger as Logger) as Boolean {
    var a = new SensorAltimeter();
    for (var i = 0; i < 100; i++) { a.update(pressureAt(i, 15.0), 15.0, null, 80.0 + i, 1); }
    a.setAltitude(150.0);
    a.update(pressureAt(109.0, 15.0), 15.0, null, null, 1);
    logger.debug(a.altitude.toString());
    return (a.altitude - 160.0).abs() < 0.1;
}

(:test)
function altSeedNeedsPressure(logger as Logger) as Boolean {
    var a = new SensorAltimeter();
    return !a.setAltitude(100.0) && a.altitude == null && !a.ready;
}

// Taken once at the first start; stop and restart must not take it again.
(:test)
function startOncePerActivity(logger as Logger) as Boolean {
    var s = new StartAltitude();
    if (s.take(0, 100.0, true) != null) { return false; }      // not started
    s.timerStarted(1000, 0);
    if (s.take(1000, 100.0, true) != 100.0) { return false; }
    if (s.take(2000, 101.0, true) != null) { return false; }
    s.timerStarted(60000, 0);                                     // restart
    if (s.take(60000, 120.0, true) != null) { return false; }
    s.timerReset();                                            // new activity
    s.timerStarted(90000, 0);
    return s.take(90000, 130.0, true) == 130.0;
}

// Sensor heard late: fine within 2 min, after that GPS sets the level.
(:test)
function startLateSensor(logger as Logger) as Boolean {
    var s = new StartAltitude();
    s.timerStarted(0, 0);
    if (s.take(90000, 105.0, true) != 105.0) { return false; }
    s = new StartAltitude();
    s.timerStarted(0, 0);
    return s.take(120001, 105.0, true) == null && s.take(120002, 105.0, true) == null;
}

// Field loaded 20 min into an activity: the watch has drifted, use GPS.
(:test)
function startLoadedMidActivity(logger as Logger) as Boolean {
    var s = new StartAltitude();
    s.timerStarted(5000, 1200000);
    return s.take(5000, 105.0, true) == null;
}

(:test)
function startNeedsBarometer(logger as Logger) as Boolean {
    var s = new StartAltitude();
    s.timerStarted(0, 0);
    return s.take(1000, 105.0, false) == null && s.take(1000, null, true) == null;
}

// Pressure (hPa) at height z above a 1000 hPa level, dry air at t C.
(:debug)
function pressureAt(z, t) {
    return 1000.0 * Math.pow(Math.E, -z / (29.271 * (t + 273.15)));
}
