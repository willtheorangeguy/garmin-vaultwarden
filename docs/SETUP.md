# Sideload setup

This temporary workflow configures credentials with a Windows `.SET` file. A future Connect IQ Store build should move these values into Garmin Connect app settings.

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

Secrets are entered through hidden prompts. The helper creates `Vaultwarden.SET` beside itself.

## Copy to watch

1. Launch the PRG once so Garmin creates its settings directory.
2. Connect the Forerunner 170 over USB.
3. Copy `build/Vaultwarden.prg` to `GARMIN/APPS/`.
4. Copy `Vaultwarden.SET` to `GARMIN/APPS/SETTINGS/`.
5. Keep the matching app filename and settings basename: `Vaultwarden.prg` / `Vaultwarden.SET`.
6. Delete the PC copy of `Vaultwarden.SET` after transfer.
7. Disconnect USB and open Vaultwarden for Garmin with Garmin Connect available.

The `.SET` file contains the master password, API secret and vault URL. Treat it as highly sensitive.
