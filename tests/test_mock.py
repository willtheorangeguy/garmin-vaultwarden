import json
import threading
import unittest
import http.client
from urllib.parse import urlencode

from mock.server import Handler, ThreadingHTTPServer


class FixtureTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join()

    def get(self, path, token=None):
        conn = http.client.HTTPConnection(*self.server.server_address, timeout=2)
        try:
            headers = {} if token is None else {"Authorization": "Bearer " + token}
            conn.request("GET", path, headers=headers)
            response = conn.getresponse()
            return response.status, json.loads(response.read())
        finally:
            conn.close()

    def test_sync_requires_token(self):
        code, body = self.get("/api/sync?excludeDomains=true")
        self.assertEqual(code, 401)
        self.assertIn("Unauthorized", body["Message"])

    def test_sync_shape(self):
        code, body = self.get("/api/sync?excludeDomains=true", "synthetic-token")
        self.assertEqual(code, 200)
        self.assertEqual(body["object"], "sync")
        self.assertEqual(len(body["ciphers"]), 7)
        self.assertEqual(len(body["folders"]), 2)

    def test_favourites_can_be_downloaded_individually(self):
        token = "synthetic-token"
        code, body = self.get("/api/ciphers", token)
        self.assertEqual(code, 200)
        favourite = body["data"][1]
        self.assertTrue(favourite["favorite"])
        code, body = self.get("/api/ciphers/" + favourite["id"], token)
        self.assertEqual((code, body), (200, favourite))
        code, body = self.get("/api/folders/" + favourite["folderId"], token)
        self.assertEqual((code, body["id"]), (200, favourite["folderId"]))

    def test_oauth_fixture(self):
        conn = http.client.HTTPConnection(*self.server.server_address, timeout=2)
        try:
            conn.request("POST", "/identity/connect/token",
                         body=urlencode({"grant_type": "client_credentials", "scope": "api",
                                         "client_id": "user.synthetic", "client_secret": "synthetic-secret",
                                         "device_identifier": "test", "device_name": "Fixture",
                                         "device_type": 14}),
                         headers={"Content-Type": "application/x-www-form-urlencoded"})
            response = conn.getresponse()
            body = json.loads(response.read())
            self.assertEqual(response.status, 200)
            self.assertEqual(body["access_token"], "synthetic-token")
        finally:
            conn.close()


if __name__ == "__main__":
    unittest.main()
