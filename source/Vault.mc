import Toybox.Application.Storage;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Time;

(:background)
module Vault {
    const KEY = "offlineVaultwarden1";
    const OWNER = "offlineVaultwardenOwner1";
    const INTERVAL = 86400;

    function settings() {
        var base = Config.normalize(Config.stringSetting("baseUrl"));
        var id = Config.trim(Config.stringSetting("clientId"));
        var secret = Config.trim(Config.stringSetting("clientSecret"));
        var email = Config.trim(Config.stringSetting("email"));
        var password = Config.trim(Config.stringSetting("masterPassword"));
        if (base == null || id.length() == 0 || secret.length() == 0 || email.length() == 0 || password.length() == 0) { return null; }
        return [base, id, secret, email, password];
    }

    function configure(config) {
        if (active(config)) { return; }
        Storage.deleteValue(OWNER);
        Storage.deleteValue(KEY);
        if (config != null) { Storage.setValue(OWNER, config[0] + "|" + config[1]); }
    }

    function active(config) { return config != null && (config[0] + "|" + config[1]).equals(Storage.getValue(OWNER)); }

    function read(config) {
        if (!active(config)) { return null; }
        var saved = Storage.getValue(KEY);
        if (!(saved instanceof Dictionary) || !(saved["items"] instanceof Array) || !(saved["folders"] instanceof Array) || !(saved["synced"] instanceof Number)) { return null; }
        return saved;
    }

    function due(saved, now) { return saved == null || now - saved["synced"] >= INTERVAL; }

    function schedule(afterAttempt) {
        var config = settings();
        if (!active(config)) { return; }
        var saved = read(config);
        var now = Time.now();
        var delay = afterAttempt ? INTERVAL : saved == null ? 300 : INTERVAL - (now.value() - saved["synced"]);
        if (delay < 300) { delay = 300; }
        if (delay > INTERVAL) { delay = INTERVAL; }
        Background.registerForTemporalEvent(now.add(new Time.Duration(delay)));
    }
}

(:background)
class VaultSync {
    private var _callback;
    private var _config;
    private var _token;
    private var _serial = 0;
    private var _pending = false;

    function initialize(callback) { _callback = callback; }

    function cancel() {
        _serial += 1;
        if (_pending) { Communications.cancelAllRequests(); }
        _pending = false;
        _token = null;
        _config = null;
    }

    function start() {
        if (_pending) { return false; }
        _config = Vault.settings();
        if (!Vault.active(_config)) { return false; }
        var body = {
            "grant_type" => "client_credentials",
            "scope" => "api",
            "client_id" => _config[1],
            "client_secret" => _config[2],
            "device_identifier" => "garmin-vaultwarden",
            "device_name" => "Vaultwarden for Garmin",
            "device_type" => "14"
        };
        _serial += 1;
        _pending = true;
        try {
            Communications.makeWebRequest(_config[0] + "/identity/connect/token", body, {
                :method => Communications.HTTP_REQUEST_METHOD_POST,
                :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
                :headers => {"Content-Type" => "application/x-www-form-urlencoded", "Accept" => "application/json"},
                :context => _serial
            }, method(:receiveToken));
        } catch (err) { _pending = false; return false; }
        return true;
    }

    function receiveToken(code, data, serial) {
        if (!_pending || serial != _serial) { return; }
        _pending = false;
        if (code != 200 || !(data instanceof Dictionary) || !(data["access_token"] instanceof String)) { finish(code); return; }
        _token = data["access_token"];
        requestSync();
    }

    private function requestSync() {
        _serial += 1;
        _pending = true;
        try {
            Communications.makeWebRequest(_config[0] + "/api/sync?excludeDomains=true", null, {
                :method => Communications.HTTP_REQUEST_METHOD_GET,
                :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
                :headers => {"Authorization" => "Bearer " + _token, "Accept" => "application/json", "Cache-Control" => "no-cache, no-store"},
                :context => _serial
            }, method(:receiveSync));
        } catch (err) { _pending = false; finish(-1000); }
    }

    function receiveSync(code, data, serial) {
        if (!_pending || serial != _serial) { return; }
        _pending = false;
        if (code != 200 || !(data instanceof Dictionary) || !(data["ciphers"] instanceof Array) || !(data["folders"] instanceof Array) || !(data["profile"] instanceof Dictionary)) { finish(code == 200 ? -400 : code); return; }
        var parsed = VaultCrypto.decryptSync(data, _config[3], _config[4]);
        if (parsed == null) { finish(-401); return; }
        try {
            Storage.setValue(Vault.KEY, {"synced" => Time.now().value(), "folders" => parsed[0], "items" => parsed[1]});
        } catch (err) { finish(-1000); return; }
        finish(200);
    }

    private function finish(code) {
        _pending = false;
        _token = null;
        _callback.invoke(code);
        _config = null;
    }
}
