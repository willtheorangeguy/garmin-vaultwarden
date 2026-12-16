import Toybox.Cryptography;
import Toybox.Lang;
import Toybox.StringUtil;

(:background)
module VaultCrypto {
    const KDF_ITERATIONS = 600000;

    function bytesFromString(value) {
        return StringUtil.convertEncodedString(value, {
            :fromRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
            :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY
        });
    }

    function hmacSha256(key, message) {
        var mac = new Cryptography.HashBasedMessageAuthenticationCode({
            :key => key, :algorithm => Cryptography.HASH_SHA256
        });
        mac.update(message);
        return mac.digest();
    }

    function pbkdf2Sha256(password, salt, iterations) {
        var passwordBytes = bytesFromString(password);
        var saltBytes = bytesFromString(salt);
        var seed = new [saltBytes.size() + 4]b;
        for (var i = 0; i < saltBytes.size(); i += 1) { seed[i] = saltBytes[i]; }
        seed[saltBytes.size()] = 0;
        seed[saltBytes.size() + 1] = 0;
        seed[saltBytes.size() + 2] = 0;
        seed[saltBytes.size() + 3] = 1;
        var previous = hmacSha256(passwordBytes, seed);
        var result = previous;
        for (var iteration = 1; iteration < iterations; iteration += 1) {
            previous = hmacSha256(passwordBytes, previous);
            for (var j = 0; j < 32; j += 1) { result[j] = (result[j] ^ previous[j]) & 255; }
        }
        return result;
    }

    function hkdfExpandSha256(info, master) {
        var message = new [info.length() + 1]b;
        for (var i = 0; i < info.length(); i += 1) {
            message[i] = info.substring(i, i + 1).toCharArray()[0].toNumber();
        }
        message[info.length()] = 1;
        return hmacSha256(master, message);
    }

    function splitProfileKey(profileKeyEnc, stretchedEnc, stretchedMac) {
        var raw = decryptEncString(profileKeyEnc, stretchedEnc, stretchedMac);
        if (raw == null || raw.size() != 64) { return null; }
        var enc = new [32]b;
        var mac = new [32]b;
        for (var i = 0; i < 32; i += 1) { enc[i] = raw[i]; mac[i] = raw[32 + i]; }
        return [enc, mac];
    }

    function bytesEqual(left, right) {
        if (left == null || right == null || left.size() != right.size()) { return false; }
        for (var i = 0; i < left.size(); i += 1) { if (left[i] != right[i]) { return false; } }
        return true;
    }

    function decryptEncString(enc, encKey, macKey) {
        if (!(enc instanceof String)) { return null; }
        var dot = enc.find(".");
        if (dot == null || !enc.substring(0, dot).equals("2")) { return null; }
        var rest = enc.substring(dot + 1, enc.length());
        var first = rest.find("|");
        if (first == null) { return null; }
        var secondRest = rest.substring(first + 1, rest.length());
        var second = secondRest.find("|");
        if (second == null) { return null; }
        var ivText = rest.substring(0, first);
        var ciphertextText = secondRest.substring(0, second);
        var macText = secondRest.substring(second + 1, secondRest.length());
        var iv = StringUtil.convertEncodedString(ivText, {
            :fromRepresentation => StringUtil.REPRESENTATION_STRING_BASE64,
            :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY
        });
        var ciphertext = StringUtil.convertEncodedString(ciphertextText, {
            :fromRepresentation => StringUtil.REPRESENTATION_STRING_BASE64,
            :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY
        });
        var mac = StringUtil.convertEncodedString(macText, {
            :fromRepresentation => StringUtil.REPRESENTATION_STRING_BASE64,
            :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY
        });
        if (ciphertext == null || iv == null || mac == null || iv.size() != 16 || ciphertext.size() % 16 != 0) { return null; }
        var hmacMessage = new [iv.size() + ciphertext.size()]b;
        var offset = 0;
        for (var i = 0; i < iv.size(); i += 1) { hmacMessage[offset] = iv[i]; offset += 1; }
        for (var j = 0; j < ciphertext.size(); j += 1) { hmacMessage[offset] = ciphertext[j]; offset += 1; }
        var expected = hmacSha256(macKey, hmacMessage);
        if (!bytesEqual(mac, expected)) { return null; }
        var cipher = new Cryptography.Cipher({:algorithm => Cryptography.CIPHER_AES256,
                                               :mode => Cryptography.MODE_CBC,
                                               :key => encKey, :iv => iv});
        var padded = cipher.decrypt(ciphertext);
        if (padded == null || padded.size() == 0) { return null; }
        var paddingSize = padded[padded.size() - 1] & 255;
        if (paddingSize < 1 || paddingSize > 16 || padded.size() < paddingSize) { return null; }
        for (var k = padded.size() - paddingSize; k < padded.size(); k += 1) {
            if ((padded[k] & 255) != paddingSize) { return null; }
        }
        var plain = new [padded.size() - paddingSize]b;
        for (var n = 0; n < plain.size(); n += 1) { plain[n] = padded[n]; }
        return plain;
    }

    function decryptText(enc, encKey, macKey) {
        var raw = decryptEncString(enc, encKey, macKey);
        return raw == null ? null : raw.toString();
    }

    function decryptSync(sync, email, password) {
        if (!(sync["profile"] instanceof Dictionary) || !(sync["profile"]["key"] instanceof String)) { return null; }
        var salt = Config.trim(email.toLower());
        var master = pbkdf2Sha256(password, salt, KDF_ITERATIONS);
        var stretchedEnc = hkdfExpandSha256("enc", master);
        var stretchedMac = hkdfExpandSha256("mac", master);
        var userKeys = splitProfileKey(sync["profile"]["key"], stretchedEnc, stretchedMac);
        if (userKeys == null) { return null; }
        var folders = [];
        for (var i = 0; i < sync["folders"].size() && i < 100; i += 1) {
            var folder = sync["folders"][i];
            if (!(folder instanceof Dictionary) || !(folder["id"] instanceof String)) { continue; }
            var folderName = decryptText(folder["name"], userKeys[0], userKeys[1]);
            folders.add([folder["id"], folderName == null ? "Unnamed folder" : folderName]);
        }
        var items = [];
        for (var j = 0; j < sync["ciphers"].size() && items.size() < 100; j += 1) {
            var cipher = sync["ciphers"][j];
            if (!(cipher instanceof Dictionary) || cipher["type"] != 1 || !(cipher["id"] instanceof String) ||
                !(cipher["login"] instanceof Dictionary)) { continue; }
            var login = cipher["login"];
            var name = decryptText(cipher["name"], userKeys[0], userKeys[1]);
            var username = decryptText(login["username"], userKeys[0], userKeys[1]);
            var passwordPlain = decryptText(login["password"], userKeys[0], userKeys[1]);
            var uri = "";
            if (login["uris"] instanceof Array && login["uris"].size() > 0 && login["uris"][0] instanceof Dictionary) {
                uri = decryptText(login["uris"][0]["uri"], userKeys[0], userKeys[1]);
                if (uri == null) { uri = ""; }
            }
            items.add([cipher["id"], name == null ? "Unnamed item" : name,
                       username == null ? "" : username, passwordPlain == null ? "" : passwordPlain,
                       cipher["folderId"] instanceof String ? cipher["folderId"] : "",
                       uri, cipher["favorite"] == true]);
        }
        return [folders, items];
    }
}
