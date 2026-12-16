import com.garmin.connectiq.common.appsettings.json.Setting;
import com.garmin.connectiq.common.appsettings.json.SettingsManager;
import com.garmin.monkeybrains.serialization.Serializer;

import java.io.Console;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.net.URI;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.Map;

class ConfigureVaultwarden {
    static String validateUrl(String input) {
        String url = input.strip();
        try {
            URI uri = URI.create(url);
            int port = uri.getPort();
            if (url.length() <= 512 && url.startsWith("https://") && uri.getHost() != null
                    && (port == -1 || (port >= 1 && port <= 65535))
                    && uri.getRawUserInfo() == null && uri.getRawQuery() == null
                    && uri.getRawFragment() == null
                    && uri.getRawPath().matches("[A-Za-z0-9\\-._~!$&'()+,;=:@/]*")
                    && !uri.getRawPath().matches(".*(?:^|/)\\.{1,2}(?:/|$).*$")) {
                return url.replaceAll("/+$", "");
            }
        } catch (IllegalArgumentException ignored) { }
        throw new IllegalArgumentException("Enter an HTTPS Vaultwarden URL with no username, query, or fragment.");
    }

    static String required(String value, String label, int max) {
        if (value == null || value.isBlank() || value.length() > max || value.chars().anyMatch(Character::isISOControl)) {
            throw new IllegalArgumentException(label + " is empty or invalid.");
        }
        return value;
    }

    static byte[] settings(Path descriptor, String url, String instance, String clientId,
                           String clientSecret, String email, char[] password) throws Exception {
        url = validateUrl(url);
        instance = required(instance, "Instance name", 72);
        clientId = required(clientId, "Client ID", 512);
        clientSecret = required(clientSecret, "Client secret", 4096);
        email = required(email, "Email", 320);
        String masterPassword = required(new String(password), "Master password", 4096);
        Map<Object, Object> properties = new LinkedHashMap<>();
        try (var input = Files.newInputStream(descriptor)) {
            for (var entry : new SettingsManager(input).getSettings()) {
                if (entry instanceof Setting setting) properties.put(setting.getKey(), setting.getDefaultValue());
            }
        }
        String[] keys = {"baseUrl", "instanceName", "clientId", "clientSecret", "email", "masterPassword"};
        for (String key : keys) if (!(properties.get(key) instanceof String)) throw new IOException("Incompatible settings descriptor.");
        properties.put("baseUrl", url);
        properties.put("instanceName", instance);
        properties.put("clientId", clientId);
        properties.put("clientSecret", clientSecret);
        properties.put("email", email.strip().toLowerCase());
        properties.put("masterPassword", masterPassword);
        return Serializer.serialize(properties);
    }

    public static void main(String[] args) {
        if (args.length != 2 || System.console() == null) {
            System.err.println("Launch the helper in an interactive console."); System.exit(1);
        }
        Path descriptor = Path.of(args[0]); Path output = Path.of(args[1]);
        if (Files.exists(output)) { System.err.println("Vaultwarden.SET already exists. Move it first."); System.exit(1); }
        Console console = System.console(); byte[] data = null; char[] password = null;
        try {
            String url = console.readLine("Vaultwarden HTTPS URL: ");
            String instance = console.readLine("Instance name (optional): ");
            String clientId = console.readLine("API client ID (user.UUID): ");
            String clientSecret = new String(console.readPassword("API client secret (hidden): "));
            String email = console.readLine("Account email: ");
            password = console.readPassword("Master password (hidden): ");
            data = settings(descriptor, url, instance == null ? "Vaultwarden" : instance,
                    clientId, clientSecret, email, password);
            Files.write(output, data, StandardOpenOption.CREATE_NEW);
            console.printf("Created %s%nCopy it to GARMIN/APPS/SETTINGS on the watch.%n", output);
        } catch (Exception err) {
            System.err.println("Could not create settings file: " + err.getMessage()); System.exit(1);
        } finally {
            if (password != null) Arrays.fill(password, (char)0);
            if (data != null) Arrays.fill(data, (byte)0);
        }
    }
}
