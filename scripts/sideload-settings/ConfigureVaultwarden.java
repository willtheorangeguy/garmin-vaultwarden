import com.garmin.connectiq.common.appsettings.json.Setting;
import com.garmin.connectiq.common.appsettings.json.SettingsManager;
import com.garmin.monkeybrains.serialization.Serializer;
import com.garmin.monkeybrains.serialization.MonkeyHash;
import com.fasterxml.jackson.core.JsonFactory;
import com.fasterxml.jackson.core.JsonToken;

import java.io.Console;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.net.URI;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.Arrays;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;
import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

class ConfigureVaultwarden {
    static final int MAX_FAVOURITES = 12;
    private static final JsonFactory JSON = new JsonFactory();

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
                           String clientSecret, byte[] key, String favourites, String serviceUrl,
                           int syncMode) throws Exception {
        url = validateUrl(url);
        if (!instance.isBlank()) instance = required(instance, "Instance name", 72);
        clientId = required(clientId, "Client ID", 512);
        clientSecret = required(clientSecret, "Client secret", 4096);
        Map<Object, Object> properties = new LinkedHashMap<>();
        try (var input = Files.newInputStream(descriptor)) {
            for (var entry : new SettingsManager(input).getSettings()) {
                if (entry instanceof Setting setting) properties.put(setting.getKey(), setting.getDefaultValue());
            }
        }
        String[] keys = {"baseUrl", "instanceName", "clientId", "clientSecret", "unlockKey", "favouriteIds", "serviceUrl"};
        for (String property : keys) {
            if (!(properties.get(property) instanceof String)) throw new IOException("Incompatible settings descriptor.");
        }
        properties.put("baseUrl", url);
        properties.put("instanceName", instance);
        properties.put("clientId", clientId);
        properties.put("clientSecret", clientSecret);
        properties.put("unlockKey", Base64.getEncoder().encodeToString(key));
        properties.put("favouriteIds", favourites);
        properties.put("serviceUrl", serviceUrl);
        properties.put("syncMode", syncMode);
        // Keep the complete property layout used by the device's native settings file.
        properties.put("email", "");
        properties.put("masterPassword", "");
        return Serializer.serialize(properties);
    }

    static HttpClient httpClient() {
        return HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(10))
                .followRedirects(HttpClient.Redirect.NEVER).build();
    }

    static int pbkdf2Iterations(String url, String email) throws Exception {
        var body = new java.io.ByteArrayOutputStream();
        try (var writer = JSON.createGenerator(body)) {
            writer.writeStartObject();
            writer.writeStringField("email", email);
            writer.writeEndObject();
        }
        var request = HttpRequest.newBuilder(URI.create(url + "/identity/accounts/prelogin"))
                .timeout(Duration.ofSeconds(15))
                .header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofByteArray(body.toByteArray()))
                .build();
        var response = httpClient().send(request, HttpResponse.BodyHandlers.ofInputStream());
        int kdf = -1;
        int iterations = 0;
        try (var input = response.body()) {
            if (response.statusCode() != 200) {
                throw new IOException("Vaultwarden prelogin returned HTTP " + response.statusCode());
            }
            try (var reader = JSON.createParser(input.readNBytes(8192))) {
                if (reader.nextToken() != JsonToken.START_OBJECT) throw new IOException("Invalid prelogin response.");
                while (reader.nextToken() == JsonToken.FIELD_NAME) {
                    String field = reader.currentName();
                    JsonToken value = reader.nextToken();
                    if (value == JsonToken.VALUE_NUMBER_INT) {
                        if (field.equalsIgnoreCase("kdf")) kdf = reader.getIntValue();
                        if (field.equalsIgnoreCase("kdfIterations")) iterations = reader.getIntValue();
                    }
                    reader.skipChildren();
                }
                if (reader.currentToken() != JsonToken.END_OBJECT) throw new IOException("Invalid prelogin response.");
            }
        }
        if (kdf != 0) throw new IOException("This app requires a PBKDF2-SHA256 account.");
        if (iterations < 1 || iterations > 2_000_000) throw new IOException("Unsupported PBKDF2 iteration count.");
        return iterations;
    }

    static String favouriteIds(String url, String clientId, String clientSecret) throws Exception {
        url = validateUrl(url);
        var client = httpClient();
        var form = "grant_type=client_credentials&scope=api&device_type=14"
                + "&device_identifier=garmin-vaultwarden&device_name=Vaultwarden+for+Garmin"
                + "&client_id=" + URLEncoder.encode(required(clientId, "Client ID", 512), StandardCharsets.UTF_8)
                + "&client_secret=" + URLEncoder.encode(required(clientSecret, "Client secret", 4096), StandardCharsets.UTF_8);
        var tokenRequest = HttpRequest.newBuilder(URI.create(url + "/identity/connect/token"))
                .timeout(Duration.ofSeconds(30))
                .header("Content-Type", "application/x-www-form-urlencoded")
                .POST(HttpRequest.BodyPublishers.ofString(form)).build();
        var tokenResponse = client.send(tokenRequest, HttpResponse.BodyHandlers.ofByteArray());
        if (tokenResponse.statusCode() != 200) {
            throw new IOException("Vaultwarden authentication returned HTTP " + tokenResponse.statusCode());
        }
        String token = null;
        try (var reader = JSON.createParser(tokenResponse.body())) {
            if (reader.nextToken() != JsonToken.START_OBJECT) throw new IOException("Invalid token response.");
            while (reader.nextToken() == JsonToken.FIELD_NAME) {
                String field = reader.currentName();
                if (reader.nextToken() == JsonToken.VALUE_STRING && field.equals("access_token")) {
                    token = reader.getText();
                }
                reader.skipChildren();
            }
        } finally {
            Arrays.fill(tokenResponse.body(), (byte) 0);
        }
        if (token == null || token.isBlank()) throw new IOException("Missing Vaultwarden access token.");
        var request = HttpRequest.newBuilder(URI.create(url + "/api/ciphers"))
                .timeout(Duration.ofSeconds(30))
                .header("Authorization", "Bearer " + token)
                .GET().build();
        var response = client.send(request, HttpResponse.BodyHandlers.ofInputStream());
        try (var input = response.body()) {
            if (response.statusCode() != 200) {
                throw new IOException("Vaultwarden cipher list returned HTTP " + response.statusCode());
            }
            return readFavouriteIds(input);
        }
    }

    static String readFavouriteIds(java.io.InputStream input) throws IOException {
        var ids = new LinkedHashSet<String>();
        try (var reader = JSON.createParser(input)) {
            if (reader.nextToken() != JsonToken.START_OBJECT) throw new IOException("Invalid Vaultwarden cipher list.");
            while (reader.nextToken() == JsonToken.FIELD_NAME) {
                String field = reader.currentName();
                JsonToken value = reader.nextToken();
                if (!field.equalsIgnoreCase("data") || value != JsonToken.START_ARRAY) {
                    reader.skipChildren();
                    continue;
                }
                while (reader.nextToken() == JsonToken.START_OBJECT) {
                    String id = null;
                    int type = 0;
                    boolean favourite = false;
                    boolean excluded = false;
                    while (reader.nextToken() == JsonToken.FIELD_NAME) {
                        String itemField = reader.currentName().toLowerCase(Locale.ROOT);
                        JsonToken itemValue = reader.nextToken();
                        switch (itemField) {
                            case "id" -> { if (itemValue == JsonToken.VALUE_STRING) id = reader.getText(); }
                            case "type" -> { if (itemValue == JsonToken.VALUE_NUMBER_INT) type = reader.getIntValue(); }
                            case "favorite" -> favourite = itemValue == JsonToken.VALUE_TRUE;
                            case "organizationid", "deleteddate", "archiveddate" -> excluded |= itemValue != JsonToken.VALUE_NULL;
                            case "reprompt" -> excluded |= itemValue == JsonToken.VALUE_NUMBER_INT && reader.getIntValue() == 1;
                            default -> { }
                        }
                        reader.skipChildren();
                    }
                    if (reader.currentToken() != JsonToken.END_OBJECT) throw new IOException("Invalid cipher list entry.");
                    if (type == 1 && favourite && !excluded && id != null && id.length() == 36) {
                        String uuid = UUID.fromString(id).toString();
                        if (uuid.equalsIgnoreCase(id)) ids.add(uuid);
                    }
                    if (ids.size() > MAX_FAVOURITES) {
                        throw new IOException("Choose at most " + MAX_FAVOURITES + " personal favourites in Vaultwarden.");
                    }
                }
                if (reader.currentToken() != JsonToken.END_ARRAY) throw new IOException("Invalid Vaultwarden cipher list.");
            }
        }
        if (ids.isEmpty()) throw new IOException("Mark at least one personal login as a favourite in Vaultwarden.");
        return String.join(",", ids.stream().sorted().toList());
    }

    static Map<Object, Object> readSettings(Path output) throws Exception {
        byte[] bytes = Files.readAllBytes(output);
        Map<Object, Object> values = new LinkedHashMap<>();
        try {
            var entries = Serializer.deserialize(bytes);
            if (entries.size() != 1 || !(entries.get(0) instanceof MonkeyHash properties)) {
                throw new IOException("Invalid Garmin settings file.");
            }
            properties.toJava().forEach((key, value) -> values.put(key.toJava(), value.toJava()));
        } finally {
            Arrays.fill(bytes, (byte) 0);
        }
        return values;
    }

    static void refreshFavouriteSettings(Path output) throws Exception {
        Map<Object, Object> values = readSettings(output);
        if (!(values.get("baseUrl") instanceof String url) || !(values.get("clientId") instanceof String id)
                || !(values.get("clientSecret") instanceof String secret)
                || !(values.get("unlockKey") instanceof String key) || key.length() != 44) {
            throw new IOException("Create a configured Vaultwarden.SET first.");
        }
        String favourites = favouriteIds(url, id, secret);
        values.put("favouriteIds", favourites);
        values.putIfAbsent("serviceUrl", "");
        values.put("syncMode", 0);
        writeSettings(output, values);
        System.out.println("Updated Vaultwarden.SET with " + favourites.split(",").length + " favourite login IDs.");
    }

    static void selectService(Path output, String url) throws Exception {
        Map<Object, Object> values = readSettings(output);
        if (!(values.get("unlockKey") instanceof String key) || key.length() != 44) {
            throw new IOException("Create a configured Vaultwarden.SET first.");
        }
        values.put("serviceUrl", validateUrl(required(url, "Sync service URL", 512)));
        values.put("syncMode", 1);
        values.putIfAbsent("favouriteIds", "");
        writeSettings(output, values);
        System.out.println("Vaultwarden.SET now uses the sync service.");
    }

    static void writeSettings(Path output, Map<Object, Object> values) throws Exception {
        values.put("masterPassword", "");
        values.put("email", "");
        Path temporary = Files.createTempFile(output.toAbsolutePath().getParent(), ".vaultwarden-", ".SET");
        byte[] updated = null;
        try {
            updated = Serializer.serialize(values);
            Files.write(temporary, updated);
            Files.move(temporary, output, java.nio.file.StandardCopyOption.ATOMIC_MOVE,
                    java.nio.file.StandardCopyOption.REPLACE_EXISTING);
        } finally {
            if (updated != null) Arrays.fill(updated, (byte) 0);
            Files.deleteIfExists(temporary);
        }
    }

    static byte[] deriveKey(char[] password, String email, int iterations) throws Exception {
        if (password == null || password.length == 0) throw new IllegalArgumentException("Master password is required.");
        var parameters = new PBEKeySpec(password, email.getBytes(StandardCharsets.UTF_8), iterations, 256);
        try {
            return SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(parameters).getEncoded();
        } finally {
            parameters.clearPassword();
        }
    }

    public static void main(String[] args) {
        if (args.length == 3 && (args[2].equals("favourites") || args[2].equals("service"))) {
            try {
                Path output = Path.of(args[1]);
                if (args[2].equals("service")) {
                    Console console = System.console();
                    if (console == null) throw new IOException("Launch the helper in an interactive console.");
                    selectService(output, console.readLine("Sync service HTTPS URL: "));
                } else refreshFavouriteSettings(output);
            } catch (Exception err) {
                System.err.println("Could not update settings: " + err.getMessage());
                System.exit(1);
            }
            return;
        }
        if (args.length != 2 || System.console() == null) {
            System.err.println("Launch the helper in an interactive console."); System.exit(1);
        }
        Path descriptor = Path.of(args[0]); Path output = Path.of(args[1]);
        if (Files.exists(output)) { System.err.println("Vaultwarden.SET already exists. Move it first."); System.exit(1); }
        Console console = System.console();
        byte[] data = null;
        byte[] key = null;
        char[] password = null;
        char[] secret = null;
        int result = 0;
        try {
            String url = validateUrl(required(console.readLine("Vaultwarden HTTPS URL: "), "URL", 512));
            String instance = console.readLine("Instance name (optional): ");
            String clientId = console.readLine("API client ID (user.UUID): ");
            secret = console.readPassword("API client secret (hidden): ");
            String clientSecret = secret == null ? null : new String(secret);
            String serviceAddress = console.readLine("Sync service HTTPS URL (leave blank for direct sync): ");
            String serviceUrl = serviceAddress == null || serviceAddress.isBlank() ? "" : validateUrl(serviceAddress);
            int syncMode = serviceUrl.isEmpty() ? 0 : 1;
            String favourites = "";
            if (syncMode == 0 && "y".equalsIgnoreCase(console.readLine("Sync only your Vaultwarden favourites? [y/N]: "))) {
                favourites = favouriteIds(url, clientId, clientSecret);
            }
            String email = required(console.readLine("Account email: "), "Email", 320).strip().toLowerCase(Locale.ROOT);
            int iterations = pbkdf2Iterations(url, email);
            password = console.readPassword("Master password (hidden): ");
            key = deriveKey(password, email, iterations);
            data = settings(descriptor, url, instance == null ? "" : instance,
                    clientId, clientSecret, key, favourites, serviceUrl, syncMode);
            Files.write(output, data, StandardOpenOption.CREATE_NEW);
            console.printf("Created %s%nCopy it to GARMIN/APPS/SETTINGS on the watch.%n", output);
        } catch (Exception err) {
            System.err.println("Could not create settings file: " + err.getMessage());
            result = 1;
        } finally {
            if (password != null) Arrays.fill(password, (char)0);
            if (secret != null) Arrays.fill(secret, (char)0);
            if (key != null) Arrays.fill(key, (byte)0);
            if (data != null) Arrays.fill(data, (byte)0);
        }
        System.exit(result);
    }
}
