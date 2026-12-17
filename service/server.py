"""Read-only, paged Vaultwarden access for Connect IQ."""

import hashlib
import hmac
import json
import os
import re
import secrets
import threading
import time
from dataclasses import dataclass
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, urlsplit
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener

PAGE_BYTES = 6144
PAGE_ROWS = 12
UPSTREAM_BYTES = 16 * 1024 * 1024
SNAPSHOT_COUNT = 8
SNAPSHOT_SECONDS = 300
UUID = re.compile(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}", re.IGNORECASE)
PAGE_PATH = re.compile(r"/v1/vault/([0-9a-f]{32})/(items|folders)")
BEARER = re.compile(r"Bearer [A-Za-z0-9._~+/=-]{1,8192}")


class ApiError(Exception):
    def __init__(self, status, message):
        self.status = status
        self.message = message


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, msg, headers, newurl):
        return None


def upstream_url(value):
    try:
        url = urlsplit(value)
        if (url.scheme not in ("https", "http") or not url.hostname or url.username is not None
                or url.query or url.fragment or any(char.isspace() for char in value)):
            raise ValueError
        url.port  # Validate an explicit port.
    except ValueError:
        raise ValueError("VAULTWARDEN_URL must be a canonical HTTP or HTTPS base URL.") from None
    return value.rstrip("/") + "/api/sync?excludeDomains=true"


def encoded(value):
    return json.dumps(value, ensure_ascii=True, separators=(",", ":")).encode("ascii")


def uuid(value):
    return value.lower() if isinstance(value, str) and UUID.fullmatch(value) else None


def encrypted(value):
    return value if isinstance(value, str) and value.startswith("2.") else None


@dataclass(frozen=True)
class Vault:
    key: str
    folders: list
    items: list


def project_vault(payload):
    if not isinstance(payload, dict):
        raise ApiError(502, "invalid_upstream")
    profile = payload.get("profile")
    key = encrypted(profile.get("key")) if isinstance(profile, dict) else None
    if key is None or len(key) > 512:
        raise ApiError(422, "unsupported_vault_key")
    if not isinstance(payload.get("ciphers"), list) or not isinstance(payload.get("folders"), list):
        raise ApiError(502, "invalid_upstream")

    folders = {}
    for folder in payload["folders"]:
        if not isinstance(folder, dict) or not (folder_id := uuid(folder.get("id"))):
            continue
        folders[folder_id] = {"id": folder_id, "name": encrypted(folder.get("name"))}

    items = {}
    for cipher in payload["ciphers"]:
        if (not isinstance(cipher, dict) or cipher.get("type") != 1
                or cipher.get("organizationId") is not None or cipher.get("reprompt") == 1
                or cipher.get("deletedDate") is not None or cipher.get("archivedDate") is not None):
            continue
        item_id = uuid(cipher.get("id"))
        login = cipher.get("login")
        if not item_id or not isinstance(login, dict):
            continue
        name = encrypted(cipher.get("name"))
        item_key = encrypted(cipher.get("key"))
        username = encrypted(login.get("username"))
        password = encrypted(login.get("password"))
        uri = None
        uris = login.get("uris")
        if isinstance(uris, list) and uris and isinstance(uris[0], dict):
            uri = encrypted(uris[0].get("uri"))
        folder_id = uuid(cipher.get("folderId"))
        favourite = cipher.get("favorite") is True
        item = {"id": item_id, "type": 1, "name": name, "key": item_key, "favorite": favourite,
                "folderId": folder_id if folder_id in folders else None,
                "login": {"username": username, "password": password, "uris": [{"uri": uri}]}}
        # Preserve the unavailable entry in the count, without sending a partial login.
        if (name is None or (cipher.get("key") is not None and item_key is None)
                or (login.get("username") is not None and username is None)
                or (login.get("password") is not None and password is None)):
            item = {"folderId": item["folderId"], "favorite": favourite}
        items[item_id] = item
    return Vault(key, list(folders.values()), list(items.values()))


def page(vault, kind, mode, offset):
    if kind == "folders":
        records = vault.folders
    elif mode == "all":
        records = vault.items
    elif mode == "favourites":
        records = [item for item in vault.items if item["favorite"]]
    else:
        folder_id = None if mode == "unfiled" else mode
        records = [item for item in vault.items if item["folderId"] == folder_id]
    if offset > len(records):
        raise ApiError(400, "invalid_offset")

    result = {"rows": [], "next": None, "skipped": 0}
    index = offset
    while index < len(records) and index - offset < PAGE_ROWS:
        record = records[index]
        if "id" not in record or len(encoded({"rows": [record], "next": 99999999, "skipped": PAGE_ROWS})) > PAGE_BYTES:
            result["skipped"] += 1
        else:
            result["rows"].append(record)
            if len(encoded({"rows": result["rows"], "next": 99999999, "skipped": PAGE_ROWS})) > PAGE_BYTES:
                result["rows"].pop()
                break
        index += 1
    result["next"] = index if index < len(records) else None
    return result


class Sessions:
    def __init__(self, upstream, clock=time.monotonic):
        self._upstream = upstream_url(upstream)
        self._clock = clock
        self._snapshots = {}
        self._lock = threading.Lock()
        self._downloads = threading.BoundedSemaphore(2)

    def _collect(self, now):
        expired = [key for key, snapshot in self._snapshots.items() if snapshot[0] <= now]
        for key in expired:
            del self._snapshots[key]

    def expire(self):
        with self._lock:
            self._collect(self._clock())

    def _fetch(self, authorization):
        request = Request(self._upstream, headers={"Authorization": authorization, "Accept": "application/json"})
        try:
            with build_opener(ProxyHandler({}), NoRedirect).open(request, timeout=15) as response:
                content = response.read(UPSTREAM_BYTES + 1)
        except HTTPError as err:
            err.close()
            if err.code in (401, 403):
                raise ApiError(401, "vaultwarden_authentication_failed") from None
            raise ApiError(502, "vaultwarden_unavailable") from None
        except (OSError, URLError):
            raise ApiError(502, "vaultwarden_unavailable") from None
        if len(content) > UPSTREAM_BYTES:
            raise ApiError(413, "upstream_vault_too_large")
        try:
            payload = json.loads(content)
        except (UnicodeError, ValueError, RecursionError):
            raise ApiError(502, "invalid_upstream") from None
        return project_vault(payload)

    def create(self, authorization):
        if not self._downloads.acquire(blocking=False):
            raise ApiError(503, "sync_busy")
        try:
            vault = self._fetch(authorization)
            fingerprint = hashlib.sha256(authorization.encode("ascii")).digest()
            snapshot_id = secrets.token_hex(16)
            with self._lock:
                now = self._clock()
                self._collect(now)
                # Opening or refreshing the same watch replaces its previous snapshot.
                previous = [key for key, snapshot in self._snapshots.items()
                            if hmac.compare_digest(snapshot[1], fingerprint)]
                for key in previous:
                    del self._snapshots[key]
                if len(self._snapshots) >= SNAPSHOT_COUNT:
                    del self._snapshots[next(iter(self._snapshots))]
                self._snapshots[snapshot_id] = (now + SNAPSHOT_SECONDS, fingerprint, vault)
            return {"snapshot": snapshot_id, "key": vault.key}
        finally:
            self._downloads.release()

    def get(self, snapshot_id, authorization):
        fingerprint = hashlib.sha256(authorization.encode("ascii")).digest()
        with self._lock:
            self._collect(self._clock())
            snapshot = self._snapshots.get(snapshot_id)
            if snapshot is None or not hmac.compare_digest(snapshot[1], fingerprint):
                raise ApiError(410, "snapshot_unavailable")
            return snapshot[2]


class SyncHandler(BaseHTTPRequestHandler):
    def setup(self):
        self.request.settimeout(20)
        super().setup()

    def log_message(self, *_args):
        pass

    def reply(self, status, value):
        content = encoded(value)
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(content)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(content)

    def do_GET(self):
        try:
            self.reply(200, self.route())
        except ApiError as err:
            self.reply(err.status, {"error": err.message})

    def route(self):
        try:
            path = urlsplit(self.path)
            query = parse_qs(path.query, keep_blank_values=True, max_num_fields=2)
        except ValueError:
            raise ApiError(400, "invalid_query") from None
        if path.path == "/healthz" and not query:
            return {"status": "ok"}
        match = PAGE_PATH.fullmatch(path.path)
        if not match and path.path != "/v1/vault":
            raise ApiError(404, "not_found")
        authorization = self.headers.get("Authorization", "")
        if not BEARER.fullmatch(authorization) or len(self.headers.get_all("Authorization", [])) != 1:
            raise ApiError(401, "bearer_required")
        if match is None:
            if query:
                raise ApiError(400, "invalid_query")
            return self.server.sessions.create(authorization)

        snapshot_id, kind = match.groups()
        modes = query.get("filter", ["all"])
        offsets = query.get("offset", ["0"])
        if (query.keys() - {"filter", "offset"} or len(modes) != 1 or len(offsets) != 1
                or not re.fullmatch(r"[0-9]{1,8}", offsets[0])):
            raise ApiError(400, "invalid_query")
        mode = modes[0]
        if (kind == "folders" and mode != "all") or (
                mode not in ("all", "favourites", "unfiled") and uuid(mode) != mode):
            raise ApiError(400, "invalid_filter")
        return page(self.server.sessions.get(snapshot_id, authorization), kind, mode, int(offsets[0]))


class SyncServer(ThreadingHTTPServer):
    def service_actions(self):
        self.sessions.expire()


def main():
    upstream = os.environ.get("VAULTWARDEN_URL", "")
    host = os.environ.get("SYNC_BIND", "127.0.0.1")
    port = int(os.environ.get("SYNC_PORT", "8080"))
    with SyncServer((host, port), SyncHandler) as server:
        server.sessions = Sessions(upstream)
        print(f"Vaultwarden sync service listening on {host}:{port}", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
