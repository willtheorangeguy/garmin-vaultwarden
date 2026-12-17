import Toybox.Application.Storage;
import Toybox.Lang;

module ServiceVaultCache {
    const MANIFEST = "serviceVaultManifest";
    const JOURNAL = "serviceVaultJournal";

    function manifest() {
        var saved = Storage.getValue(MANIFEST);
        if (!(saved instanceof Dictionary) || !(saved["owner"] instanceof String) ||
            !(saved["pages"] instanceof ByteArray) || !(saved["skipped"] instanceof Number)) { return null; }
        return saved;
    }

    function pageKey(index, bank) { return "serviceVault" + bank + "." + index; }

    function page(pages, index) { return Storage.getValue(pageKey(index, pages[index])); }

    function read(owner) {
        var saved = manifest();
        if (saved == null || !saved["owner"].equals(owner)) { return null; }
        var pages = saved["pages"];
        var folders = [];
        var items = [];
        for (var index = 0; index < pages.size(); index += 1) {
            var stored = page(pages, index);
            if (!(stored instanceof Array)) { return null; }
            var rows = stored[1];
            for (var row = 0; row < rows.size(); row += 1) {
                var item = rows[row];
                if (stored[0]) {
                    folders.add(item);
                } else {
                    items.add([item[0], item[1], index, item[4], item[6]]);
                }
            }
        }
        return {"folders" => folders, "items" => items, "skipped" => saved["skipped"], "pages" => pages};
    }

    function readLogin(saved, summary) {
        var stored = page(saved["pages"], summary[2]);
        if (!(stored instanceof Array) || stored[0]) { return null; }
        var rows = stored[1];
        for (var i = 0; i < rows.size(); i += 1) {
            if (summary[0].equals(rows[i][0])) { return rows[i]; }
        }
        return null;
    }

    function recover() {
        var count = Storage.getValue(JOURNAL);
        if (!(count instanceof Number)) { return; }
        var saved = manifest();
        var pages = saved == null ? new [0]b : saved["pages"];
        for (var index = 0; index < count; index += 1) {
            if (index >= pages.size() || pages[index] != 0) { Storage.deleteValue(pageKey(index, 0)); }
            if (index >= pages.size() || pages[index] != 1) { Storage.deleteValue(pageKey(index, 1)); }
        }
        Storage.deleteValue(JOURNAL);
    }
}

class ServiceVaultWriter {
    private var _owner;
    private var _old;
    private var _pages;
    private var _count;

    function initialize(owner) {
        _owner = owner;
        ServiceVaultCache.recover();
        _old = ServiceVaultCache.manifest();
        _pages = new [0]b;
        _count = _old == null ? 0 : _old["pages"].size();
        Storage.setValue(ServiceVaultCache.JOURNAL, _count);
    }

    function append(folders, rows) {
        if (rows.size() == 0) { return; }
        var index = _pages.size();
        var oldBank = _old != null && index < _old["pages"].size() ? _old["pages"][index] : null;
        // Keep unchanged pages in the current bank and stage changed pages in the other bank.
        if (oldBank != null && _owner.equals(_old["owner"]) &&
            samePage(ServiceVaultCache.page(_old["pages"], index), folders, rows)) {
            _pages.add(oldBank);
            return;
        }
        if (index >= _count) {
            _count = index + 1;
            Storage.setValue(ServiceVaultCache.JOURNAL, _count);
        }
        var bank = oldBank == 0 ? 1 : 0;
        Storage.setValue(ServiceVaultCache.pageKey(index, bank), [folders, rows]);
        _pages.add(bank);
    }

    function commit(skipped) {
        Storage.setValue(ServiceVaultCache.MANIFEST, {"owner" => _owner, "pages" => _pages, "skipped" => skipped});
        // The manifest switches every staged page into view in one storage write.
        try { ServiceVaultCache.recover(); } catch (err) {}
    }

    private function samePage(old, folders, rows) {
        if (!(old instanceof Array) || old[0] != folders || old[1].size() != rows.size()) { return false; }
        var previous = old[1];
        for (var i = 0; i < rows.size(); i += 1) {
            var row = rows[i];
            if (previous[i].size() != row.size()) { return false; }
            for (var j = 0; j < row.size(); j += 1) {
                var value = row[j];
                if (value instanceof String ? !value.equals(previous[i][j]) : value != previous[i][j]) {
                    return false;
                }
            }
        }
        return true;
    }
}
