import Toybox.Application;
import Toybox.Application.Storage;
import Toybox.Background;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Timer;
import Toybox.Time;
import Toybox.WatchUi;

(:background)
class VaultwardenApp extends Application.AppBase {
    private var _home;
    function initialize() { AppBase.initialize(); }
    function getInitialView() { _home = new HomeView(); return [_home, new HomeInput(_home)]; }
    function onStop(state) as Void { if (_home != null) { _home.shutdown(); Vault.schedule(true); } }
    function getServiceDelegate() { return [new DailyVaultSync()]; }
}

(:background)
class DailyVaultSync extends Toybox.System.ServiceDelegate {
    private var _sync;
    function initialize() { Toybox.System.ServiceDelegate.initialize(); _sync = new VaultSync(method(:finished)); }
    function onTemporalEvent() as Void { if (!_sync.start()) { finished(0); } }
    function finished(code) { Vault.schedule(true); Background.exit(code == 200); }
}

class HomeView extends WatchUi.View {
    var screen = :message;
    var title = "Vaultwarden";
    var message = "Set up your vault";
    var status = "";
    var rows = [];
    var cursor = 0;
    private var _sync;
    private var _timer;
    private var _folders = [];
    private var _items = [];
    private var _unlocked = false;
    private var _folder = "";

    function initialize() {
        View.initialize();
        _sync = new VaultSync(method(:receiveSync));
        _timer = new Timer.Timer();
    }

    function onShow() as Void {
        _timer.start(method(:tick), 1000, true);
        reload();
    }

    function onHide() as Void { _timer.stop(); _sync.cancel(); }
    function shutdown() as Void { _timer.stop(); _sync.cancel(); }
    function tick() as Void {}

    function reload() {
        var config = Vault.settings();
        Vault.configure(config);
        if (config == null) { showMessage("Vaultwarden", "Enter URL, API key, email and master password.", "Hold MENU for settings"); return; }
        _unlocked = true;
        refresh();
    }

    function refresh() {
        showMessage("Vaultwarden", "Synchronizing vault", "");
        if (!_sync.start()) { showSavedOrError(0); }
    }

    function receiveSync(code) { showSavedOrError(code); }

    function showSavedOrError(code) {
        var saved = Vault.read(Vault.settings());
        if (saved == null) { showMessage("Sync unavailable", code == 401 ? "Check API credentials." : "Check Vaultwarden URL and network.", "START to retry"); return; }
        _folders = saved["folders"];
        _items = saved["items"];
        itemList();
    }

    function showMessage(heading, detail, footer) {
        screen = :message; title = heading; message = detail; status = footer; rows = []; cursor = 0;
        WatchUi.requestUpdate();
    }

    function itemList() {
        rows = [];
        for (var i = 0; i < _items.size(); i += 1) {
            var item = _items[i];
            if (_folder.length() == 0 || _folder.equals(item[4])) { rows.add(item); }
        }
        cursor = 0; screen = :items; title = _folder.length() == 0 ? "Vault" : "Folder";
        status = rows.size() + (rows.size() == 1 ? " item" : " items");
        WatchUi.requestUpdate();
    }

    function move(delta) {
        if (rows.size() == 0) { return; }
        cursor += delta;
        if (cursor < 0) { cursor = 0; }
        if (cursor >= rows.size()) { cursor = rows.size() - 1; }
        WatchUi.requestUpdate();
    }

    function select() {
        if (screen == :items && rows.size() > 0) {
            var item = rows[cursor];
            screen = :detail;
            title = item[1];
            message = "Username: " + item[2] + "\nPassword: " + item[3] + "\nURI: " + item[5];
            status = item[6] ? "Favourite" : "Login item";
            WatchUi.requestUpdate();
        } else if (screen == :message) {
            if (_unlocked) { refresh(); } else { reload(); }
        }
    }

    function back() {
        if (screen == :detail) { itemList(); return true; }
        if (screen == :items) {
            if (_folder.length() > 0) { _folder = ""; itemList(); return true; }
        }
        return false;
    }

    function onUpdate(dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        dc.drawText(dc.getWidth() / 2, 35, Graphics.FONT_SMALL, title,
                   Graphics.TEXT_JUSTIFY_CENTER);
        if (screen == :items) {
            var y = 100;
            for (var i = 0; i < rows.size() && i < 5; i += 1) {
                dc.setColor(i == cursor ? Graphics.COLOR_BLUE : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                dc.drawText(30, y + i * 42, Graphics.FONT_SMALL, rows[i][1], Graphics.TEXT_JUSTIFY_LEFT);
            }
        } else {
            var area = new WatchUi.TextArea({:text => message, :font => Graphics.FONT_SMALL,
                :locX => 25, :locY => 85, :width => dc.getWidth() - 50, :height => dc.getHeight() - 140,
                :justification => Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER});
            area.draw(dc);
        }
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() / 2, dc.getHeight() - 30, Graphics.FONT_XTINY, status,
                   Graphics.TEXT_JUSTIFY_CENTER);
    }
}

class HomeInput extends WatchUi.BehaviorDelegate {
    private var _home;
    function initialize(home) { BehaviorDelegate.initialize(); _home = home; }
    function onPreviousPage() as Boolean { _home.move(-1); return true; }
    function onNextPage() as Boolean { _home.move(1); return true; }
    function onSelect() as Boolean { _home.select(); return true; }
    function onBack() as Boolean { return _home.back(); }
}
