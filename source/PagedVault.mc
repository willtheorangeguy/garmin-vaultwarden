import Toybox.Communications;
import Toybox.Lang;

class PagedVault {
    private var _complete;
    private var _progress;
    private var _serial = 0;
    private var _pending = false;
    private var _url;
    private var _owner;
    private var _master;
    private var _token;
    private var _snapshot;
    private var _keys;
    private var _writer;
    private var _count;
    private var _skipped;
    private var _loadingFolders;
    private var _offset;

    function initialize(complete, progress) {
        _complete = complete;
        _progress = progress;
    }

    function cancel() {
        _serial += 1;
        if (_pending) { Communications.cancelAllRequests(); }
        _pending = false;
        _url = null;
        _owner = null;
        _master = null;
        _token = null;
        _snapshot = null;
        _keys = null;
        if (_writer != null) {
            _writer = null;
            try { ServiceVaultCache.recover(); } catch (err) {}
        }
    }

    function start() {
        cancel();
        var config = Vault.settings();
        _url = Config.serviceUrl();
        if (config == null || _url == null) { finish(Vault.INVALID_RESPONSE); return; }
        _owner = Vault.accountOwner(config);
        _master = VaultCrypto.decodeMasterKey(config[3]);
        _pending = true;
        _serial += 1;
        try {
            Vault.requestToken(config, _serial, method(:receiveToken));
        } catch (err) {
            finish(Vault.INVALID_RESPONSE);
        }
    }

    function receiveToken(code, data, serial) {
        if (!accept(serial)) { return; }
        if (code != 200) {
            finish(code == 400 || code == 401 || code == 403 ? Vault.AUTH_FAILED : code);
            return;
        }
        _token = Vault.responseToken(data);
        if (_token == null || !request("/v1/vault", method(:receiveSnapshot))) {
            finish(Vault.INVALID_RESPONSE);
        }
    }

    function receiveSnapshot(code, data, serial) {
        if (!accept(serial)) { return; }
        if (code != 200) { finish(code); return; }
        if (!(data instanceof Dictionary) || !validSnapshot(data["snapshot"])) {
            finish(Vault.INVALID_RESPONSE); return;
        }
        try {
            _keys = VaultCrypto.unwrapUserKey(data["key"], _master);
        } catch (err) {
            finish(Vault.INVALID_RESPONSE); return;
        }
        _master = null;
        if (_keys == null) { finish(Vault.UNLOCK_FAILED); return; }
        _snapshot = data["snapshot"];
        try {
            _writer = new ServiceVaultWriter(_owner);
        } catch (err) {
            finish(Vault.SAVE_FAILED); return;
        }
        _count = 0;
        _skipped = 0;
        _loadingFolders = true;
        loadPage(0);
    }

    private function loadPage(offset) {
        _offset = offset;
        var route = _loadingFolders ? "folders" : "items";
        if (!request("/v1/vault/" + _snapshot + "/" + route + "?offset=" + offset, method(:receivePage))) {
            finish(Vault.INVALID_RESPONSE);
        }
    }

    function receivePage(code, data, serial) {
        if (!accept(serial)) { return; }
        if (code != 200 || !validPage(data)) {
            finish(code == 200 ? Vault.INVALID_RESPONSE : code); return;
        }

        var rows = [];
        var records = data["rows"];
        for (var i = 0; i < records.size(); i += 1) {
            var row = null;
            try {
                row = _loadingFolders ? VaultCrypto.decryptFolder(records[i], _keys) :
                    VaultCrypto.decryptLogin(records[i], _keys);
            } catch (err) {}
            if (row != null) { rows.add(row); }
        }
        if (!_loadingFolders) {
            _count += rows.size();
            _skipped += data["skipped"] + records.size() - rows.size();
        }

        try {
            _writer.append(_loadingFolders, rows);
        } catch (err) {
            finish(Vault.SAVE_FAILED); return;
        }

        _progress.invoke(_count);
        if (data["next"] != null) {
            loadPage(data["next"]);
        } else if (_loadingFolders) {
            _loadingFolders = false;
            loadPage(0);
        } else {
            commit();
        }
    }

    private function commit() {
        var config = Vault.settings();
        if (!Config.useService() || config == null || !_owner.equals(Vault.accountOwner(config)) ||
            !_url.equals(Config.serviceUrl())) {
            finish(Vault.SETTINGS_CHANGED); return;
        }
        try {
            _writer.commit(_skipped);
        } catch (err) {
            finish(Vault.SAVE_FAILED); return;
        }
        _writer = null;
        finish(200);
    }

    private function validPage(data) {
        if (!(data instanceof Dictionary) || !(data["rows"] instanceof Array) || data["rows"].size() > 12 ||
            !(data["skipped"] instanceof Number) || data["skipped"] < 0 || data["skipped"] > 12) { return false; }
        var next = data["next"];
        return next == null || (next instanceof Number && next > _offset && next <= _offset + 12);
    }

    private function request(path, callback) {
        _serial += 1;
        _pending = true;
        try {
            Vault.requestJson(_url + path, _token, _serial, callback);
        } catch (err) {
            _pending = false;
            return false;
        }
        return true;
    }

    private function accept(serial) {
        if (!_pending || serial != _serial) { return false; }
        _pending = false;
        return true;
    }

    private function finish(code) {
        cancel();
        _complete.invoke(code);
    }

    private function validSnapshot(value) {
        if (!(value instanceof String) || value.length() != 32) { return false; }
        for (var i = 0; i < value.length(); i += 1) {
            if ("0123456789abcdef".find(value.substring(i, i + 1)) == null) { return false; }
        }
        return true;
    }
}
