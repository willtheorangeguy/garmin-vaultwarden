import Toybox.Application;
import Toybox.Application.Storage;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Timer;
import Toybox.WatchUi;

(:background)
class VaultwardenApp extends Application.AppBase {
    private var _home;
    function initialize() { AppBase.initialize(); }
    function getInitialView() { _home = new HomeView(); return [_home, new HomeInput(_home)]; }
    function onSettingsChanged() as Void { if (_home != null) { _home.reload(); } }
}

class VaultNameOrder {
    function compare(left as Object, right as Object) as Number {
        var a = left as Array;
        var b = right as Array;
        var order = a[1].toLower().compareTo(b[1].toLower());
        return order == 0 ? a[0].compareTo(b[0]) : order;
    }
}

class HomeView extends WatchUi.View {
    private var _screen = :locked;
    private var _title = "Vaultwarden";
    private var _message = "";
    private var _status = "";
    private var _rows = [];
    private var _cursor = 0;
    private var _sync;
    private var _service;
    private var _useService = false;
    private var _timer;
    private var _snapshot;
    private var _filter = :all;
    private var _filterTitle = "All logins";
    private var _item;
    private var _detailLines = [];
    private var _detailLastStart = 0;
    private var _detailIndex = 0;
    private var _detailStatus = "";
    private var _lockSeconds = 60;
    private var _syncError = "";

    function initialize() {
        View.initialize();
        _sync = new VaultSync(method(:receiveSync));
        _service = new PagedVault(method(:receiveSync), method(:serviceProgress));
        _timer = new Timer.Timer();
    }

    function onShow() as Void { reload(); }
    function onHide() as Void { lock(); }

    function reload() {
        Config.clearLegacyCredentials();
        var config = Vault.settings();
        _useService = Config.useService();
        if (!_useService) { Vault.configure(config); }
        // Clear the periodic event registered by older versions.
        if (Background.getTemporalEventRegisteredTime() != null) { Background.deleteTemporalEvent(); }
        var timeout = Application.Properties.getValue("lockSeconds");
        _lockSeconds = timeout instanceof Number && timeout >= 0 && timeout <= 600 ? timeout : 60;
        lock();
    }

    function lock() {
        _timer.stop();
        _sync.cancel();
        _service.cancel();
        _snapshot = null;
        _item = null;
        _detailLines = [];
        _filter = :all;
        _filterTitle = "All logins";
        _syncError = "";
        var missing = Config.missingSetup();
        if (missing.length() > 0) {
            showMessage(:setup, "Setup incomplete", "Missing " + missing, "START to check again");
        } else {
            showMessage(:locked, "Vaultwarden", "Vault locked", "START to open");
        }
    }

    private function touch() {
        _timer.stop();
        if (_lockSeconds > 0) { _timer.start(method(:lock), _lockSeconds * 1000, false); }
    }

    private function open() {
        touch();
        loadSaved();
        if (_snapshot == null) { refresh(); } else { showHome(); }
    }

    private function refresh() {
        touch();
        showMessage(:syncing, "Vaultwarden", "Synchronizing vault", "BACK to cancel");
        if (_useService) {
            _service.start();
        } else if (!_sync.start()) {
            receiveSync(0);
        }
    }

    function receiveSync(code) {
        if (code == Vault.SETTINGS_CHANGED) { reload(); return; }
        loadSaved();
        if (code == 200 && _snapshot == null) { code = Vault.SAVE_FAILED; }
        if (code == 200) {
            _syncError = "";
        } else if (code == Vault.AUTH_FAILED || code == 401 || code == 403) {
            _syncError = "Check the API key.";
        } else if (code == Vault.UNLOCK_FAILED || (_useService && code == 422)) {
            _syncError = "Unlock failed. Recreate the SET file.";
        } else if (code == Vault.INVALID_RESPONSE || code == Communications.INVALID_HTTP_BODY_IN_NETWORK_RESPONSE) {
            _syncError = "Vault response unavailable or invalid.";
        } else if (code == Communications.NETWORK_RESPONSE_TOO_LARGE ||
                   code == Communications.NETWORK_RESPONSE_OUT_OF_MEMORY) {
            _syncError = "Vault too large. Set up favourites on your PC.";
        } else if (code == Vault.SAVE_FAILED) {
            _syncError = "Watch storage could not save the full vault.";
        } else if (_useService && code == 410) {
            _syncError = "The sync session expired.";
        } else if (_useService && code == 413) {
            _syncError = "Vault exceeds the sync service size limit.";
        } else if (_useService && code == 503) {
            _syncError = "The sync service is busy.";
        } else if (_useService) {
            _syncError = "Check the sync service URL and phone connection.";
        } else {
            _syncError = "Check the vault URL and phone connection.";
        }
        if (_syncError.length() == 0 && _snapshot != null) {
            showHome();
        } else {
            showMessage(:error, "Sync unavailable", _syncError,
                _snapshot == null ? "START to retry" : "START for saved logins");
        }
    }

    private function loadSaved() {
        var config = Vault.settings();
        _snapshot = null;
        if (config == null) { return; }
        _snapshot = _useService ? ServiceVaultCache.read(Vault.accountOwner(config)) : Vault.read(config);
        if (_snapshot == null) { return; }
        var comparator = new VaultNameOrder();
        _snapshot["folders"].sort(comparator);
        _snapshot["items"].sort(comparator);
    }

    function serviceProgress(count) {
        touch();
        _message = count == 0 ? "Synchronizing vault" : count + " logins downloaded";
        WatchUi.requestUpdate();
    }

    private function showMessage(screen, heading, detail, footer) {
        _screen = screen; _title = heading; _message = detail; _status = footer; _rows = []; _cursor = 0;
        WatchUi.requestUpdate();
    }

    private function showList(screen, heading, rows, footer) {
        _screen = screen; _title = heading; _rows = rows; _status = footer; _cursor = 0;
        WatchUi.requestUpdate();
    }

    private function showHome() {
        var instance = Config.trim(Config.stringSetting("instanceName"));
        var status = _syncError.length() > 0 ? "Showing saved logins" : "START to select";
        if (_syncError.length() == 0 && _snapshot["skipped"] > 0) {
            status = _snapshot["skipped"] + " logins skipped";
        }
        showList(:home, instance.length() == 0 ? "Vaultwarden" : instance,
            [["All logins", :all], ["Favourites", :favourites], ["Folders", :folders],
             ["Sync now", :sync], ["Lock vault", :lock],
             ["Remove vault", :remove], ["Sync mode", :mode]], status);
    }

    private function showFolders() {
        var folders = [];
        var savedFolders = _snapshot["folders"];
        for (var i = 0; i < savedFolders.size(); i += 1) {
            var folder = savedFolders[i];
            folders.add([folder[1], folder[0]]);
        }
        folders.add(["No folder", ""]);
        showList(:folders, "Folders", folders, "START to open");
    }

    private function showItems(filter, heading) {
        _filter = filter; _filterTitle = heading;
        var rows = [];
        var savedItems = _snapshot["items"];
        for (var i = 0; i < savedItems.size(); i += 1) {
            var item = savedItems[i];
            var favourite = _useService ? item[4] : item[6];
            var folderId = _useService ? item[3] : item[4];
            if (filter == :all || (filter == :favourites && favourite) ||
                (filter instanceof String && filter.equals(folderId))) {
                rows.add([item[1], item]);
            }
        }
        showList(:items, heading, rows, rows.size() == 1 ? "1 login" : rows.size() + " logins");
    }

    function move(delta) {
        var count = _screen == :detail ? _detailLastStart + 1 : _rows.size();
        if (count <= 0) { return; }
        touch();
        _cursor += delta;
        if (_cursor < 0) { _cursor = 0; }
        if (_cursor >= count) { _cursor = count - 1; }
        WatchUi.requestUpdate();
    }

    function select() {
        if (_screen == :setup) { reload(); return; }
        if (_screen == :locked) { open(); return; }
        touch();
        if (_screen == :mode) {
            Application.Properties.setValue("syncMode", _rows[_cursor][1]);
            reload();
        } else if (_screen == :error) {
            if (_snapshot == null) { refresh(); } else { showHome(); }
        } else if (_screen == :home) {
            var action = _rows[_cursor][1];
            if (action == :all) { showItems(:all, "All logins"); }
            else if (action == :favourites) { showItems(:favourites, "Favourites"); }
            else if (action == :folders) { showFolders(); }
            else if (action == :sync) { refresh(); }
            else if (action == :lock) { lock(); }
            else if (action == :mode) { showMode(); }
            else if (action == :remove) {
                showMessage(:remove, "Remove vault?", "Delete saved logins and vault settings from this watch.",
                    "START to remove");
            }
        } else if (_screen == :folders && _rows.size() > 0) {
            showItems(_rows[_cursor][1], _rows[_cursor][0]);
        } else if (_screen == :items && _rows.size() > 0) {
            _detailIndex = _cursor;
            _detailStatus = _status;
            var selected = _rows[_cursor][1];
            var item = _useService ? ServiceVaultCache.readLogin(_snapshot, selected) : selected;
            if (item == null) {
                _status = "Saved login unavailable";
                WatchUi.requestUpdate();
            } else {
                openLogin(item);
            }
        } else if (_screen == :remove) {
            _sync.cancel();
            _service.cancel();
            Storage.clearValues();
            Config.clearCredentials();
            lock();
        }
    }

    private function openLogin(item) {
        _item = item;
        touch();
        _screen = :detail;
        _title = item[1];
        _detailLines = [];
        _detailLastStart = 0;
        _cursor = 0;
        _status = item[6] ? "Favourite" : "";
        WatchUi.requestUpdate();
    }

    private function showMode() {
        lock();
        touch();
        showList(:mode, "Sync mode", [["Direct", Config.DIRECT], ["Sync service", Config.SERVICE]], "START to select");
        _cursor = _useService ? 1 : 0;
    }

    function menu() {
        if (_screen == :locked || _screen == :setup || _screen == :error) {
            showMode();
        } else {
            lock();
        }
    }

    function back() {
        if (_screen == :locked || _screen == :setup) { return false; }
        touch();
        if (_screen == :detail) {
            _item = null;
            _detailLines = [];
            showList(:items, _filterTitle, _rows, _detailStatus);
            _cursor = _detailIndex;
        } else if (_screen == :items && _filter instanceof String) {
            showFolders();
        } else if (_screen == :mode) {
            lock();
        } else if (_screen == :syncing || _screen == :error) {
            _sync.cancel();
            _service.cancel();
            if (_snapshot == null) { lock(); } else { showHome(); }
        } else if (_screen == :home) {
            lock();
        } else {
            showHome();
        }
        return true;
    }

    private function fit(dc, value, font, width) {
        if (dc.getTextWidthInPixels(value, font) <= width) { return value; }
        var end = value.length();
        while (end > 0 && dc.getTextWidthInPixels(value.substring(0, end) + "…", font) > width) { end -= 1; }
        return value.substring(0, end) + "…";
    }

    private function addDetailLine(text, heading, gap) {
        var count = _detailLines.size();
        var top = count == 0 ? 0 : _detailLines[count - 1][3] + gap;
        var font = heading ? Graphics.FONT_XTINY : Graphics.FONT_SMALL;
        _detailLines.add([text, heading, top, top + Graphics.getFontHeight(font)]);
    }

    private function addField(dc, label, value, width) {
        addDetailLine(label, true, 14);
        if (value.length() == 0) { addDetailLine("—", false, 2); return; }
        var start = 0;
        while (start < value.length()) {
            var end = start;
            while (end < value.length() && !value.substring(end, end + 1).equals("\n") &&
                dc.getTextWidthInPixels(value.substring(start, end + 1), Graphics.FONT_SMALL) <= width) {
                end += 1;
            }
            if (end == start && !value.substring(start, start + 1).equals("\n")) { end += 1; }
            addDetailLine(value.substring(start, end), false, start == 0 ? 2 : 3);
            if (end < value.length() && value.substring(end, end + 1).equals("\n")) {
                end += 1;
            }
            start = end;
        }
    }

    private function drawDetails(dc, center, width) {
        var top = 88;
        var height = dc.getHeight() - 72 - top;
        if (_detailLines.size() == 0) {
            addField(dc, "Username", _item[2], width);
            addField(dc, "Password", _item[3], width);
            addField(dc, "URI", _item[5], width);
            var lastLine = _detailLines.size() - 1;
            var bottom = _detailLines[lastLine][3];
            while (_detailLastStart < lastLine && bottom - _detailLines[_detailLastStart][2] > height) {
                _detailLastStart += 1;
            }
        }

        var offset = _detailLines[_cursor][2];
        for (var i = _cursor; i < _detailLines.size(); i += 1) {
            var line = _detailLines[i];
            // A heading is visible only when its first value line fits underneath it.
            var bottom = line[1] ? _detailLines[i + 1][3] : line[3];
            if (bottom - offset > height) { break; }
            dc.setColor(line[1] ? Graphics.COLOR_LT_GRAY : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(center, top + line[2] - offset, line[1] ? Graphics.FONT_XTINY : Graphics.FONT_SMALL,
                line[0], Graphics.TEXT_JUSTIFY_CENTER);
        }
    }

    function onUpdate(dc) as Void {
        var center = dc.getWidth() / 2;
        var width = dc.getWidth() - 104;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        dc.drawText(center, 38, Graphics.FONT_SMALL, fit(dc, _title, Graphics.FONT_SMALL, width - 48),
            Graphics.TEXT_JUSTIFY_CENTER);
        if (_screen == :detail) {
            drawDetails(dc, center, width);
        } else if (_rows.size() > 0) {
            var first = (_cursor / 5) * 5;
            for (var i = first; i < _rows.size() && i < first + 5; i += 1) {
                dc.setColor(i == _cursor ? Graphics.COLOR_YELLOW : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                dc.drawText(center, 90 + (i - first) * 43, Graphics.FONT_SMALL,
                    fit(dc, _rows[i][0], Graphics.FONT_SMALL, width), Graphics.TEXT_JUSTIFY_CENTER);
            }
        } else {
            var area = new WatchUi.TextArea({:text => _screen == :items ? "No logins" : _message,
                :font => Graphics.FONT_SMALL, :locX => 52, :locY => 85, :width => width,
                :height => dc.getHeight() - 170,
                :justification => Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER});
            area.draw(dc);
        }
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        var footer = _screen == :detail && _detailLastStart > 0 ? "UP / DOWN to scroll" : _status;
        dc.drawText(center, dc.getHeight() - 57, Graphics.FONT_XTINY, footer, Graphics.TEXT_JUSTIFY_CENTER);
    }
}

class HomeInput extends WatchUi.BehaviorDelegate {
    private var _home;
    function initialize(home) { BehaviorDelegate.initialize(); _home = home; }
    function onPreviousPage() as Boolean { _home.move(-1); return true; }
    function onNextPage() as Boolean { _home.move(1); return true; }
    function onSelect() as Boolean { _home.select(); return true; }
    function onBack() as Boolean { return _home.back(); }
    function onMenu() as Boolean { _home.menu(); return true; }
}
