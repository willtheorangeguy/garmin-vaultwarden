import Toybox.Application.Storage;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Time;

(:background)
module Vault {
    const KEY = "offlineVaultwarden2";
    const OWNER = "offlineVaultwardenOwner2";
    const INVALID_RESPONSE = :invalidResponse;
    const UNLOCK_FAILED = :unlockFailed;
    const SAVE_FAILED = :saveFailed;
    const AUTH_FAILED = :authFailed;
    const SETTINGS_CHANGED = :settingsChanged;

    function settings() {
        var base = Config.normalize(Config.stringSetting("baseUrl"));
        var id = Config.trim(Config.stringSetting("clientId"));
        var secret = Config.trim(Config.stringSetting("clientSecret"));
        var key = Config.trim(Config.stringSetting("unlockKey"));
        var favourites = Config.trim(Config.stringSetting("favouriteIds"));
        if (base == null || id.length() == 0 || secret.length() == 0 ||
            VaultCrypto.decodeMasterKey(key) == null ||
            (!Config.useService() && Config.parseFavouriteIds(favourites) == null)) { return null; }
        return [base, id, secret, key, favourites];
    }

    function configure(config) {
        if (active(config)) { return; }
        clear();
        if (config != null) { Storage.setValue(OWNER, owner(config)); }
    }

    function clear() {
        Background.deleteTemporalEvent();
        Storage.deleteValue(OWNER);
        Storage.deleteValue(KEY);
        Storage.deleteValue("offlineVaultwarden1");
        Storage.deleteValue("offlineVaultwardenOwner1");
    }

    function owner(config) {
        var identifier = accountOwner(config);
        return config[4].length() == 0 ? identifier : identifier + "|" + config[4];
    }

    function accountOwner(config) {
        var digest = VaultCrypto.hkdfExpandSha256("garmin-vaultwarden-cache", VaultCrypto.decodeMasterKey(config[3]));
        return config[0] + "|" + config[1] + "|" + Toybox.StringUtil.convertEncodedString(digest, {
            :fromRepresentation => Toybox.StringUtil.REPRESENTATION_BYTE_ARRAY,
            :toRepresentation => Toybox.StringUtil.REPRESENTATION_STRING_HEX
        });
    }

    function active(config) { return config != null && owner(config).equals(Storage.getValue(OWNER)); }

    function current(config) {
        if (Config.useService()) { return false; }
        var updated = settings();
        return updated != null && active(config) && config[0].equals(updated[0]) &&
            config[1].equals(updated[1]) && config[2].equals(updated[2]) && config[3].equals(updated[3]) &&
            config[4].equals(updated[4]);
    }

    function read(config) {
        if (!active(config)) { return null; }
        var saved = Storage.getValue(KEY);
        if (!(saved instanceof Dictionary) || !(saved["items"] instanceof Array) || !(saved["folders"] instanceof Array) || !(saved["synced"] instanceof Number)) { return null; }
        return saved;
    }

    function requestToken(config, serial, callback) {
        Communications.makeWebRequest(config[0] + "/identity/connect/token", {
            "grant_type" => "client_credentials",
            "scope" => "api",
            "client_id" => config[1],
            "client_secret" => config[2],
            "device_identifier" => "garmin-vaultwarden",
            "device_name" => "Vaultwarden for Garmin",
            "device_type" => "14"
        }, {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
            :headers => {"Content-Type" => Communications.REQUEST_CONTENT_TYPE_URL_ENCODED},
            :context => serial
        }, callback);
    }

    function responseToken(data) {
        if (!(data instanceof Dictionary) || !(data["access_token"] instanceof String) ||
            data["access_token"].length() == 0) { return null; }
        return data["access_token"];
    }

    function requestJson(url, token, serial, callback) {
        Communications.makeWebRequest(url, null, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
            :headers => {"Authorization" => "Bearer " + token, "Cache-Control" => "no-cache, no-store"},
            :context => serial
        }, callback);
    }
}

(:background)
class VaultSync {
    private var _callback;
    private var _config;
    private var _token;
    private var _serial = 0;
    private var _pending = false;
    private var _ids;
    private var _keys;
    private var _items;
    private var _folders;
    private var _folderIds;
    private var _index;
    private var _skipped;

    function initialize(callback) { _callback = callback; }

    function cancel() {
        _serial += 1;
        if (_pending) { Communications.cancelAllRequests(); }
        reset();
    }

    function start() {
        if (_pending || Config.useService()) { return false; }
        _config = Vault.settings();
        if (!Vault.active(_config)) { _config = null; return false; }
        _serial += 1;
        _pending = true;
        try {
            Vault.requestToken(_config, _serial, method(:receiveToken));
        } catch (err) { _pending = false; _config = null; return false; }
        return true;
    }

    function receiveToken(code, data, serial) {
        if (!_pending || serial != _serial) { return; }
        _pending = false;
        if (code == 400 || code == 401 || code == 403) { finish(Vault.AUTH_FAILED); return; }
        if (code != 200) { finish(code); return; }
        var token = Vault.responseToken(data);
        if (token == null) { finish(Vault.INVALID_RESPONSE); return; }
        if (!Vault.current(_config)) { finish(Vault.SETTINGS_CHANGED); return; }
        _token = token;
        _ids = Config.parseFavouriteIds(_config[4]);
        if (_ids.size() == 0) {
            requestGet("/api/sync?excludeDomains=true", method(:receiveSync));
            return;
        }
        var wrappedKey = data["Key"] instanceof String ? data["Key"] : data["key"];
        _keys = VaultCrypto.unwrapUserKey(wrappedKey, VaultCrypto.decodeMasterKey(_config[3]));
        if (_keys == null) { finish(Vault.UNLOCK_FAILED); return; }
        _items = [];
        _folders = [];
        _folderIds = [];
        _index = 0;
        _skipped = 0;
        requestFavourite();
    }

    private function requestGet(path, callback) {
        _serial += 1;
        _pending = true;
        try {
            Vault.requestJson(_config[0] + path, _token, _serial, callback);
        } catch (err) { _pending = false; finish(Vault.INVALID_RESPONSE); }
    }

    function receiveSync(code, data, serial) {
        if (!_pending || serial != _serial) { return; }
        _pending = false;
        if (code != 200 || !(data instanceof Dictionary) || !(data["ciphers"] instanceof Array) || !(data["folders"] instanceof Array) || !(data["profile"] instanceof Dictionary)) { finish(code == 200 ? Vault.INVALID_RESPONSE : code); return; }
        if (!Vault.current(_config)) { finish(Vault.SETTINGS_CHANGED); return; }
        var parsed;
        try {
            parsed = VaultCrypto.decryptSync(data, VaultCrypto.decodeMasterKey(_config[3]));
        } catch (err) { finish(Vault.INVALID_RESPONSE); return; }
        if (parsed == null) { finish(Vault.UNLOCK_FAILED); return; }
        save(parsed[0], parsed[1], parsed[2]);
    }

    private function requestFavourite() {
        if (_index == _ids.size()) {
            _index = 0;
            requestFolder();
        } else {
            requestGet("/api/ciphers/" + _ids[_index], method(:receiveFavourite));
        }
    }

    function receiveFavourite(code, data, serial) {
        if (!_pending || serial != _serial) { return; }
        _pending = false;
        if (code == 200) {
            if (!(data instanceof Dictionary) || !_ids[_index].equals(data["id"])) {
                finish(Vault.INVALID_RESPONSE); return;
            }
            var item = data["favorite"] == true ? VaultCrypto.decryptLogin(data, _keys) : null;
            if (item == null) {
                _skipped += 1;
            } else {
                _items.add(item);
                if (Config.isUuid(item[4]) && _folderIds.indexOf(item[4]) == -1) { _folderIds.add(item[4]); }
            }
        } else if (code == 400 || code == 404 || code == Communications.NETWORK_RESPONSE_TOO_LARGE) {
            _skipped += 1;
        } else {
            finish(code); return;
        }
        _index += 1;
        requestFavourite();
    }

    private function requestFolder() {
        if (_index == _folderIds.size()) {
            save(_folders, _items, _skipped);
        } else {
            requestGet("/api/folders/" + _folderIds[_index], method(:receiveFolder));
        }
    }

    function receiveFolder(code, data, serial) {
        if (!_pending || serial != _serial) { return; }
        _pending = false;
        if (code == 200) {
            var folder = VaultCrypto.decryptFolder(data, _keys);
            if (folder == null || !_folderIds[_index].equals(folder[0])) {
                finish(Vault.INVALID_RESPONSE); return;
            }
            _folders.add(folder);
        } else if (code == 400 || code == 404) {
            for (var i = 0; i < _items.size(); i += 1) {
                if (_folderIds[_index].equals(_items[i][4])) { _items[i][4] = ""; }
            }
        } else {
            finish(code); return;
        }
        _index += 1;
        requestFolder();
    }

    private function save(folders, items, skipped) {
        if (!Vault.current(_config)) { finish(Vault.SETTINGS_CHANGED); return; }
        try {
            Storage.setValue(Vault.KEY, {"synced" => Time.now().value(), "folders" => folders,
                "items" => items, "skipped" => skipped});
        } catch (err) { finish(Vault.SAVE_FAILED); return; }
        finish(200);
    }

    private function finish(code) {
        reset();
        _callback.invoke(code);
    }

    private function reset() {
        _pending = false;
        _token = null;
        _config = null;
        _ids = null;
        _keys = null;
        _items = null;
        _folders = null;
        _folderIds = null;
    }
}
