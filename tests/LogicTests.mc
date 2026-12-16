import Toybox.Lang;
import Toybox.Test;

(:test)
function testConfig(logger) as Boolean {
    Test.assertEqual("https://vault.example.test", Config.normalize("https://vault.example.test/"));
    Test.assert(null == Config.normalize("http://vault.example.test"));
    return true;
}

(:test)
function testVaultLimit(logger) as Boolean {
    Test.assertEqual(true, Vault.due(null, 100));
    Test.assertEqual(false, Vault.due({"synced" => 100}, 101));
    Test.assertEqual(true, Vault.due({"synced" => 100}, 864100));
    return true;
}
