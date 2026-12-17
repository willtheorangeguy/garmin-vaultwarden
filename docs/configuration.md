# Sideload setup

This Windows sideload workflow uses a `.SET` file. Use a personal account configured for PBKDF2-SHA256. Both the setup PC and the paired phone need to reach the canonical Vaultwarden HTTPS URL and trust its certificate. For a private LAN or VPN host, check reachability from the phone with the same network settings you will use while syncing.

## Build

```powershell
python scripts/ciq.py sideload --key .local/developer-key.der
```

This produces:

- `build/Vaultwarden.prg`
- `build/Vaultwarden-settings.json`
- `scripts/sideload-settings/Vaultwarden-settings.json`

## Create settings file

Run `scripts/sideload-settings/Configure Vaultwarden.cmd`. The helper asks for:

- Vaultwarden HTTPS URL
- Optional instance name
- API client ID (`user.<UUID>`)
- API client secret
- Account email
- Master password

The helper sends the account email to Vaultwarden's prelogin endpoint to get the PBKDF2 iteration count. It derives the key on the PC using the master password entered at a hidden prompt and creates `Vaultwarden.SET` beside itself. The file contains the derived key, the API secret and the vault URL. Delete old settings files and regenerate them when upgrading from the master-password-based setup or after changing the master password or KDF settings.

## Copy to watch

1. Connect the Forerunner 170 over USB and copy `build/Vaultwarden.prg` to `GARMIN/APPS/`.
2. If `GARMIN/APPS/SETTINGS/` is missing, disconnect, launch the watch app once, then reconnect.
3. Copy `Vaultwarden.SET` to `GARMIN/APPS/SETTINGS/`. Use the same basename for both files.
4. Delete the PC copy of `Vaultwarden.SET` after transfer.
5. Disconnect USB, open Vaultwarden with the paired phone available, and press START. After the first sync, START opens saved logins offline.

Use UP and DOWN to browse and scroll. Choose **Sync now** to refresh on demand. Hold MENU or choose **Lock vault** to hide the vault. Choose **Remove vault** and confirm to clear saved logins and credentials from the watch.

## Favourites for larger vaults

If the watch reports that the vault is too large, mark up to 12 personal logins as favourites in Vaultwarden. Choose favourites when creating a new settings file. To update an existing `Vaultwarden.SET` without entering the master password again, run this in PowerShell:

```powershell
& ".\scripts\sideload-settings\Configure Vaultwarden.cmd" favourites
```

Copy the updated file to the watch. The watch downloads each selected login individually. Edits sync normally. To add newly marked favourites to the watch, rerun the command and transfer the updated settings. The helper reads the encrypted cipher list on the PC to find favourite IDs.

## Sync mode

Choose **Direct** for a small vault or a selection of favourites. Choose **Sync service** to download all supported logins from a larger vault. Both modes open saved logins offline after the first successful sync. Choose **Sync now** to refresh the saved copy when connected. Configure the service URL using the [service setup guide](service.md). You can switch modes from **Sync mode** in the watch app. Hold MENU from the locked screen to reach the mode picker.
