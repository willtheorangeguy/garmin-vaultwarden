import Toybox.Application.Properties;
import Toybox.Lang;

(:background)
module Config {
    const DIRECT = 0;
    const SERVICE = 1;

    function trim(value) {
        if (!(value instanceof String)) { return ""; }
        var first = 0;
        var end = value.length();
        while (first < end && " \r\n\t".find(value.substring(first, first + 1)) != null) { first += 1; }
        while (end > first && " \r\n\t".find(value.substring(end - 1, end)) != null) { end -= 1; }
        return value.substring(first, end);
    }

    function normalize(value) {
        if (!(value instanceof String)) { return null; }
        var url = trim(value);
        if (url.length() < 9 || url.length() > 512 || !url.substring(0, 8).equals("https://")) { return null; }
        var rest = url.substring(8, url.length());
        var path = rest.find("/");
        var host = path == null ? rest : rest.substring(0, path);
        if (host.length() == 0 || host.find("@") != null) { return null; }
        for (var i = 0; i < rest.length(); i += 1) {
            if (" \r\n\t\\?#%".find(rest.substring(i, i + 1)) != null) { return null; }
        }
        if ((url + "/").find("/../") != null || (url + "/").find("/./") != null) { return null; }
        while (url.substring(url.length() - 1, url.length()).equals("/")) { url = url.substring(0, url.length() - 1); }
        return url;
    }

    function stringSetting(key) {
        var value = Properties.getValue(key);
        return value instanceof String ? value : "";
    }

    function useService() { return Properties.getValue("syncMode") == SERVICE; }
    function serviceUrl() { return normalize(stringSetting("serviceUrl")); }

    function isUuid(value) {
        if (!(value instanceof String) || value.length() != 36) { return false; }
        for (var i = 0; i < 36; i += 1) {
            var character = value.substring(i, i + 1);
            if (i == 8 || i == 13 || i == 18 || i == 23) {
                if (!character.equals("-")) { return false; }
            } else if ("0123456789abcdefABCDEF".find(character) == null) { return false; }
        }
        return true;
    }

    function parseFavouriteIds(value) {
        var ids = [];
        var remaining = trim(value);
        if (remaining.length() == 0) { return ids; }
        while (ids.size() < 12) {
            var separator = remaining.find(",");
            var id = separator == null ? remaining : remaining.substring(0, separator);
            if (!isUuid(id)) { return null; }
            ids.add(id.toLower());
            if (separator == null) { return ids; }
            remaining = remaining.substring(separator + 1, remaining.length());
        }
        return null;
    }

    function missingSetup() {
        if (normalize(stringSetting("baseUrl")) == null) { return "URL"; }
        if (trim(stringSetting("clientId")).length() == 0) { return "API client ID"; }
        if (trim(stringSetting("clientSecret")).length() == 0) { return "API client secret"; }
        if (VaultCrypto.decodeMasterKey(trim(stringSetting("unlockKey"))) == null) { return "unlock key. Recreate the SET file."; }
        if (useService()) {
            if (serviceUrl() == null) { return "sync service URL"; }
        } else if (parseFavouriteIds(stringSetting("favouriteIds")) == null) {
            return "valid favourite login IDs. Refresh the SET file.";
        }
        return "";
    }

    function clearCredentials() {
        Properties.setValue("baseUrl", "");
        Properties.setValue("clientId", "");
        Properties.setValue("clientSecret", "");
        Properties.setValue("email", "");
        Properties.setValue("masterPassword", "");
        Properties.setValue("unlockKey", "");
        Properties.setValue("favouriteIds", "");
        Properties.setValue("syncMode", DIRECT);
        Properties.setValue("serviceUrl", "");
        Properties.setValue("instanceName", "");
    }

    function clearLegacyCredentials() {
        if (stringSetting("masterPassword").length() > 0) { Properties.setValue("masterPassword", ""); }
        if (stringSetting("email").length() > 0) { Properties.setValue("email", ""); }
    }
}
