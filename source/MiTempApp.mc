import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class MiTempApp extends Application.AppBase {

    hidden var _view = null;

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state) {
    }

    function onStop(state) {
        if (_view != null) {
            _view.stopScan();
        }
    }

    function getInitialView() {
        _view = new MiTempView();
        return [_view];
    }
}
