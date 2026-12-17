import Toybox.Cryptography;
import Toybox.Lang;
import Toybox.StringUtil;

(:background)
module VaultCrypto {
    function base64Bytes(value) {
        try {
            return StringUtil.convertEncodedString(value, {
                :fromRepresentation => StringUtil.REPRESENTATION_STRING_BASE64,
                :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY
            });
        } catch (err) {
            return null;
        }
    }

    function decodeMasterKey(value) {
        if (value.length() != 44) { return null; }
        var key = base64Bytes(value);
        return key != null && key.size() == 32 ? key : null;
    }

    function hmacSha256(key, message) {
        var mac = new Cryptography.HashBasedMessageAuthenticationCode({
            :key => key, :algorithm => Cryptography.HASH_SHA256
        });
        mac.update(message);
        return mac.digest();
    }

    function hkdfExpandSha256(info, master) {
        var message = StringUtil.convertEncodedString(info, {
            :fromRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
            :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY
        });
        message.add(1);
        return hmacSha256(master, message);
    }

    function unwrapKey(wrappedKey, encKey, macKey) {
        var raw = decryptEncString(wrappedKey, encKey, macKey);
        if (raw == null || raw.size() != 64) { return null; }
        var enc = new [32]b;
        var mac = new [32]b;
        for (var i = 0; i < 32; i += 1) { enc[i] = raw[i]; mac[i] = raw[32 + i]; }
        return [enc, mac];
    }

    function bytesEqual(left, right) {
        if (left == null || right == null || left.size() != right.size()) { return false; }
        var difference = 0;
        for (var i = 0; i < left.size(); i += 1) { difference |= left[i] ^ right[i]; }
        return difference == 0;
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
        var iv = base64Bytes(ivText);
        var ciphertext = base64Bytes(ciphertextText);
        var mac = base64Bytes(macText);
        if (ciphertext == null || iv == null || mac == null || iv.size() != 16 ||
            mac.size() != 32 || ciphertext.size() == 0 || ciphertext.size() % 16 != 0) { return null; }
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
        if (raw == null) { return null; }
        return StringUtil.convertEncodedString(raw, {
            :fromRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY,
            :toRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
            :encoding => StringUtil.CHAR_ENCODING_UTF8
        });
    }

    function unwrapUserKey(wrappedKey, master) {
        if (!(wrappedKey instanceof String)) { return null; }
        var stretchedEnc = hkdfExpandSha256("enc", master);
        var stretchedMac = hkdfExpandSha256("mac", master);
        return unwrapKey(wrappedKey, stretchedEnc, stretchedMac);
    }

    function decryptFolder(folder, userKeys) {
        if (!(folder instanceof Dictionary) || !(folder["id"] instanceof String)) { return null; }
        var name = decryptText(folder["name"], userKeys[0], userKeys[1]);
        return [folder["id"], name == null ? "Unnamed folder" : name];
    }

    function isActiveLogin(cipher) {
        return cipher instanceof Dictionary && cipher["type"] == 1 && cipher["id"] instanceof String &&
            cipher["login"] instanceof Dictionary && cipher["deletedDate"] == null && cipher["archivedDate"] == null;
    }

    function loginKeys(cipher, userKeys) {
        if (!isActiveLogin(cipher) || cipher["organizationId"] != null || cipher["reprompt"] == 1) { return null; }
        return cipher["key"] == null ? userKeys : unwrapKey(cipher["key"], userKeys[0], userKeys[1]);
    }

    function decryptLogin(cipher, userKeys) {
        var keys = loginKeys(cipher, userKeys);
        if (keys == null) { return null; }
        var login = cipher["login"];
        var name = decryptText(cipher["name"], keys[0], keys[1]);
        var username = decryptText(login["username"], keys[0], keys[1]);
        var password = decryptText(login["password"], keys[0], keys[1]);
        if (name == null || (login["username"] != null && username == null) ||
            (login["password"] != null && password == null)) { return null; }
        var uri = null;
        if (login["uris"] instanceof Array && login["uris"].size() > 0 && login["uris"][0] instanceof Dictionary) {
            uri = decryptText(login["uris"][0]["uri"], keys[0], keys[1]);
        }
        return [cipher["id"], name, username == null ? "" : username, password == null ? "" : password,
                cipher["folderId"] instanceof String ? cipher["folderId"] : "", uri == null ? "" : uri,
                cipher["favorite"] == true];
    }

    function decryptSync(sync, master) {
        if (!(sync["profile"] instanceof Dictionary)) { return null; }
        var userKeys = unwrapUserKey(sync["profile"]["key"], master);
        if (userKeys == null) { return null; }
        var folders = [];
        for (var i = 0; i < sync["folders"].size() && i < 100; i += 1) {
            var folder = decryptFolder(sync["folders"][i], userKeys);
            if (folder != null) { folders.add(folder); }
        }
        var items = [];
        var skipped = 0;
        for (var j = 0; j < sync["ciphers"].size(); j += 1) {
            var cipher = sync["ciphers"][j];
            if (!isActiveLogin(cipher)) { continue; }
            var item = items.size() < 100 ? decryptLogin(cipher, userKeys) : null;
            if (item == null) { skipped += 1; } else { items.add(item); }
        }
        return [folders, items, skipped];
    }
}
