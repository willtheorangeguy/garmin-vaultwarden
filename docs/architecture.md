# Architecture

The Windows helper derives an unlock key and the watch fetches encrypted records through Garmin Connect.

```mermaid
flowchart LR
    PC[Windows helper] --> Watch[Watch app]
    Watch --> Relay[Garmin Connect]
    Relay --> VW[Vaultwarden]
    Relay --> Service[Optional service]
    Service --> VW
    Watch --> Cache[Offline cache]
```

## Components

- `Config.mc` reads app properties and `Crypto.mc` verifies and decrypts EncStrings.
- `Vault.mc` handles direct sync. `PagedVault.mc` and `ServiceVaultCache.mc` handle paged sync and saved records.
- `VaultwardenApp.mc` handles navigation, privacy lock and removal.
- The Python service returns encrypted pages to the watch.

## Directory layout

```text
source/      Monkey C app
resources/   settings and artwork
scripts/     SDK build and Windows helper
service/     Python paging service and Dockerfile
mock/        synthetic encrypted data
tests/       logic and service tests
```

See the [API](api.md) for the data contract.
