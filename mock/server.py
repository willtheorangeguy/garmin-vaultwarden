"""Synthetic Vaultwarden development fixture. All values are fake."""
import json
import ssl
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CLIENT_ID = "user.synthetic"
CLIENT_SECRET = "synthetic-secret"

SYNC = {
    "Profile": {"Key": "2.synthetic-profile-key"},
    "Folders": [
        {"Id": "folder-personal", "Name": "2.synthetic-personal"},
        {"Id": "folder-work", "Name": "2.synthetic-work"},
    ],
    "Ciphers": [
        {"Id": "item-1", "Type": 1, "FolderId": "folder-personal", "Favorite": True,
         "Name": "2.synthetic-github", "Login": {
             "Username": "2.synthetic-user", "Password": "2.synthetic-password",
             "Uris": [{"Uri": "2.synthetic-uri", "Match": 0}], "Totp": None}},
        {"Id": "item-2", "Type": 1, "FolderId": "folder-work", "Favorite": False,
         "Name": "2.synthetic-cloud", "Login": {
             "Username": "2.synthetic-admin", "Password": "2.synthetic-secret",
             "Uris": [{"Uri": "2.synthetic-cloud-uri", "Match": 0}], "Totp": None}},
    ],
    "object": "sync",
}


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
        if self.path == "/identity/connect/token":
            length = int(self.headers.get("Content-Length", "0"))
            form = self.rfile.read(length).decode()
            if "grant_type=client_credentials" not in form:
                return self.reply(400, {"error": "invalid_grant"})
            return self.reply(200, {"access_token": "synthetic-token", "expires_in": 3600})
        return self.reply(404, {})

    def do_GET(self):
        if self.headers.get("Authorization") != "Bearer synthetic-token":
            return self.reply(401, {"Message": "Unauthorized"})
        if self.path == "/api/sync?excludeDomains=true":
            return self.reply(200, SYNC)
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
