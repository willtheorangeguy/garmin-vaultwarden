import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.Lang;

(:background)
module Config {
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
        while (url.substring(url.length() - 1, url.length()).equals("/")) { url = url.substring(0, url.length() - 1); }
        return url;
    }

    function stringSetting(key) {
        var value = Properties.getValue(key);
        return value instanceof String ? value : "";
    }

    function flag(key) { return Properties.getValue(key) == true; }

    function missingSetup() {
        if (normalize(stringSetting("baseUrl")) == null) { return "URL"; }
        if (trim(stringSetting("clientId")).length() == 0) { return "API client ID"; }
        if (trim(stringSetting("clientSecret")).length() == 0) { return "API client secret"; }
        if (trim(stringSetting("email")).length() == 0) { return "email"; }
        if (trim(stringSetting("masterPassword")).length() == 0) { return "master password"; }
        return "";
    }

    function clearCredentials() {
        Properties.setValue("baseUrl", "");
        Properties.setValue("clientId", "");
        Properties.setValue("clientSecret", "");
        Properties.setValue("email", "");
        Properties.setValue("masterPassword", "");
    }
}
