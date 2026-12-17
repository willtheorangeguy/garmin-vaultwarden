"""Synthetic Vaultwarden development fixture. All values are fake."""
import json
import ssl
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs

CLIENT_ID = "user.synthetic"
CLIENT_SECRET = "synthetic-secret"
EMAIL = "watch@example.test"

SYNC = json.loads(Path(__file__).with_name("sync.json").read_text(encoding="utf-8"))


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def reply(self, status, payload):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length)
        if self.path == "/identity/accounts/prelogin":
            if json.loads(body).get("email") != EMAIL:
                return self.reply(400, {"error": "invalid_email"})
            return self.reply(200, {"kdf": 0, "kdfIterations": 650000})
        if self.path == "/identity/connect/token":
            if self.headers.get_content_type() != "application/x-www-form-urlencoded":
                return self.reply(415, {"error": "invalid_content_type"})
            form = parse_qs(body.decode())
            required = {"grant_type": ["client_credentials"], "scope": ["api"],
                        "client_id": [CLIENT_ID], "client_secret": [CLIENT_SECRET]}
            if any(form.get(key) != value for key, value in required.items()):
                return self.reply(400, {"error": "invalid_grant"})
            if any(not form.get(key) for key in ("device_identifier", "device_name", "device_type")):
                return self.reply(400, {"error": "invalid_grant"})
            return self.reply(200, {"access_token": "synthetic-token", "expires_in": 3600,
                                    "Key": SYNC["profile"]["key"]})
        return self.reply(404, {})

    def do_GET(self):
        if self.headers.get("Authorization") != "Bearer synthetic-token":
            return self.reply(401, {"Message": "Unauthorized"})
        if self.path == "/api/sync?excludeDomains=true":
            return self.reply(200, SYNC)
        if self.path == "/api/ciphers":
            return self.reply(200, {"data": SYNC["ciphers"], "continuationToken": None})
        for endpoint, items in (("/api/ciphers/", SYNC["ciphers"]), ("/api/folders/", SYNC["folders"])):
            if self.path.startswith(endpoint):
                item_id = self.path.removeprefix(endpoint)
                for item in items:
                    if item["id"] == item_id:
                        return self.reply(200, item)
        return self.reply(404, {})


def main():
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=9443)
    parser.add_argument("--cert", default=".local/mock-cert.pem")
    parser.add_argument("--key", default=".local/mock-key.pem")
    args = parser.parse_args()
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(args.cert, args.key)
    with ThreadingHTTPServer(("127.0.0.1", args.port), Handler) as server:
        server.socket = context.wrap_socket(server.socket, server_side=True)
        print("Synthetic Vaultwarden fixture ready", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
