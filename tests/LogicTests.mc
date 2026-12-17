import Toybox.Lang;
import Toybox.Application;
import Toybox.Application.Storage;
import Toybox.Test;

(:test)
function testConfig(logger) as Boolean {
    Test.assertEqual("https://vault.example.test", Config.normalize("https://vault.example.test/"));
    Test.assert(null == Config.normalize("http://vault.example.test"));
    Test.assert(null == Config.normalize("https:///"));
    Test.assert(null == Config.normalize("https://wrong.example@vault.example.test"));
    Test.assert(null == Config.normalize("https://vault.example.test?redirect=elsewhere"));
    Test.assert(null == Config.normalize("https://vault.example.test/a/../b"));
    var id = "10000000-0000-4000-8000-000000000001";
    Test.assertEqual(id, Config.parseFavouriteIds(id)[0]);
    Test.assertEqual(0, Config.parseFavouriteIds("").size());
    Test.assert(null == Config.parseFavouriteIds(id + ","));
    Test.assert(null == Config.parseFavouriteIds("../sync"));
    return true;
}

(:test)
function testEncryptedSync(logger) as Boolean {
    var fixture = Application.loadResource(Rez.JsonData.EncryptedSync);
    var key = VaultCrypto.decodeMasterKey("lMc/RFlpeIQH+kTNAAQpgpD+cYO9yijWiW/LVRNuvgQ=");
    var parsed = VaultCrypto.decryptSync(fixture, key);
    Test.assert(parsed != null);
    Test.assertEqual("Personal", parsed[0][0][1]);
    Test.assertEqual(2, parsed[1].size());
    Test.assertEqual("Login 1", parsed[1][0][1]);
    Test.assertEqual(true, parsed[1][0][6]);
    Test.assertEqual("Login 2", parsed[1][1][1]);
    Test.assertEqual("élise", parsed[1][1][2]);
    Test.assertEqual(" secret ☃ ", parsed[1][1][3]);
    Test.assertEqual("https://example.test/", parsed[1][1][5]);
    Test.assertEqual(3, parsed[2]);
    var wrongKey = VaultCrypto.decodeMasterKey("AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=");
    Test.assert(VaultCrypto.decryptSync(fixture, wrongKey) == null);
    return true;
}

(:test)
function testSavedServiceVault(logger) as Boolean {
    Storage.clearValues();
    try {
        var folder = ["folder", "Personal"];
        var original = ["old", "Original", "user", "sample password", "folder", "https://example.test", true];
        var updated = ["new", "Updated", "user", "new password", "folder", "", false];
        var writer = new ServiceVaultWriter("account");
        writer.append(true, [folder]);
        writer.append(false, [original]);
        writer.append(false, [updated]);
        Test.assert(ServiceVaultCache.read("account") == null);
        writer.commit(0);

        var saved = ServiceVaultCache.read("account");
        Test.assertEqual(2, saved["items"].size());
        Test.assertEqual("Personal", saved["folders"][0][1]);
        Test.assertEqual("sample password", ServiceVaultCache.readLogin(saved, saved["items"][0])[3]);
        Test.assert(ServiceVaultCache.read("other account") == null);

        writer = new ServiceVaultWriter("account");
        writer.append(true, [folder]);
        writer.append(false, [updated]);
        Test.assertEqual(2, ServiceVaultCache.read("account")["items"].size());
        ServiceVaultCache.recover();
        saved = ServiceVaultCache.read("account");
        Test.assertEqual("sample password", ServiceVaultCache.readLogin(saved, saved["items"][0])[3]);

        writer = new ServiceVaultWriter("account");
        writer.append(true, [folder]);
        writer.append(false, [updated]);
        writer.commit(0);
        saved = ServiceVaultCache.read("account");
        Test.assertEqual(1, saved["items"].size());
        Test.assertEqual(0, saved["pages"][0]);
        Test.assertEqual("new password", ServiceVaultCache.readLogin(saved, saved["items"][0])[3]);
        Test.assert(Storage.getValue(ServiceVaultCache.pageKey(2, 0)) == null);
        return true;
    } finally {
        Storage.clearValues();
    }
}
(:test)
function testVaultNameOrder(logger) as Boolean {
    var records = [["4", "zebra"], ["3", "Alpha"], ["2", "beta"], ["1", "alpha"]];
    records.sort(new VaultNameOrder());
    Test.assertEqual("1", records[0][0]);
    Test.assertEqual("3", records[1][0]);
    Test.assertEqual("beta", records[2][1]);
    Test.assertEqual("zebra", records[3][1]);
    return true;
}
