import Toybox.Lang;

// Decides when to take the watch's altitude as the starting altitude: once
// per activity, right after the timer first starts. Never again after that,
// because the watch's barometer drifts, often by more than 10 m in an hour.
class StartAltitude {

    // The sensor may be heard only after the start. Up to this long the watch
    // altitude is still the better start; later, GPS is.
    const WINDOW_MS = 120000;

    hidden var _startedAt = null;   // System.getTimer() at the first start
    hidden var _pending = false;

    // The timer started. Also called when it restarts after a stop: only the
    // first start of an activity counts. elapsed: ms since the activity began,
    // above 0 when the field is loaded in the middle of one.
    function timerStarted(now, elapsed) {
        if (_startedAt != null) { return; }
        _startedAt = now - elapsed;
        _pending = true;
    }

    // The activity was saved or discarded.
    function timerReset() {
        _startedAt = null;
        _pending = false;
    }

    // Call when the sensor altitude can be set. Returns the watch altitude
    // the first time it is available, otherwise null.
    // hasBarometer: without one the watch altitude is just GPS.
    function take(now, watchAltitude, hasBarometer) {
        if (!_pending) { return null; }
        if (now - _startedAt > WINDOW_MS) {
            _pending = false;
            return null;
        }
        if (!hasBarometer || watchAltitude == null) { return null; }
        _pending = false;
        return watchAltitude;
    }
}
