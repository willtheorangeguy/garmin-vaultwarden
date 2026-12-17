# Set up the Vaultwarden sync service

The service sends encrypted personal logins and folder names to the watch in small pages over HTTPS. After the first successful sync, **All logins**, **Favourites** and **Folders** open from the saved copy, including login details, even without the phone.

## Run the service

Copy [docker-compose.yml](https://github.com/willtheorangeguy/garmin-vaultwarden/blob/HEAD/docker-compose.yml) to the server. Create an `.env` file beside it:

```dotenv
VAULTWARDEN_URL=https://vaultwarden.example.com
```

Use the canonical address of the Vaultwarden instance configured on the watch. Start the published image from that directory:

```sh
docker compose up -d
curl -fsS http://127.0.0.1:8080/healthz
```

Compose pins the image to `v0.2.1`. Set `VAULTWARDEN_SYNC_TAG` in `.env` to use another published version. If your reverse proxy runs on a separate host or LXC, set `SYNC_BIND_ADDRESS` to the service host's LAN IP and point the proxy at that address. Set `SYNC_HOST_PORT` to change the published port from 8080. If the proxy shares a Docker network with the service, it can connect to the container's port 8080 by service name. Use an HTTP upstream only on a trusted private network.

You can also run `python service/server.py` with Python 3.10 or later and `VAULTWARDEN_URL` set in the environment. It listens on `127.0.0.1:8080` by default.

Configure your HTTPS reverse proxy to forward the service hostname to port 8080. For a path prefix such as `/garmin-vault`, have the proxy strip the prefix before forwarding. Disable response caching for the service and retain the `Authorization` header, keeping it out of logs. Test `GET /healthz` through the public-facing URL before configuring the watch. The paired phone needs to reach the service and trust its certificate.

## Choose the mode

1. Install the updated PRG. To add the service URL to an existing Windows settings file, run:

   ```powershell
   & ".\scripts\sideload-settings\Configure Vaultwarden.cmd" service
   ```

2. Enter the HTTPS service URL, such as `https://vault-sync.example.com`, and replace the settings file on the watch. When creating a fresh settings file, enter the service URL when the helper asks for it.
3. Select **Sync service** under **Sync mode**. Press START while connected to download the vault. Once the sync completes, the watch opens the saved copy by default. Choose **Sync now** when you want to refresh it. A cancelled or failed refresh keeps the previous copy. The watch shows a storage error if it cannot save the vault.

The service sees the bearer token and the encrypted Vaultwarden response. The master password, derived unlock key and API secret are never sent to the service. It holds encrypted pages in memory for up to five minutes during a sync. The watch decrypts and stores the login details in its app storage. A login that cannot fit in a page is shown in the unavailable count. Archived, deleted, organization-owned and master-password-reprompt items are excluded.
