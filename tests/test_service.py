import copy
import http.client
import json
import threading
import unittest
from contextlib import contextmanager
from http.server import ThreadingHTTPServer

from mock.server import Handler as VaultwardenFixture, SYNC
from service.server import PAGE_BYTES, SNAPSHOT_SECONDS, Sessions, SyncHandler, SyncServer, encoded, page, project_vault


@contextmanager
def running_server(handler, sessions=None):
    server_class = SyncServer if sessions is not None else ThreadingHTTPServer
    with server_class(("127.0.0.1", 0), handler) as server:
        server.sessions = sessions
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            yield server
        finally:
            server.shutdown()
            thread.join()


def get(server, path, token="synthetic-token"):
    headers = {} if token is None else {"Authorization": "Bearer " + token}
    connection = http.client.HTTPConnection(*server.server_address, timeout=5)
    try:
        connection.request("GET", path, headers=headers)
        response = connection.getresponse()
        body = response.read()
        return response.status, response.getheader("Cache-Control"), json.loads(body)
    finally:
        connection.close()


class ServiceTests(unittest.TestCase):
    def test_authenticated_snapshot_and_paged_filters(self):
        now = [0]
        with running_server(VaultwardenFixture) as upstream:
            sessions = Sessions(f"http://127.0.0.1:{upstream.server_port}", clock=lambda: now[0])
            with running_server(SyncHandler, sessions) as service:
                self.assertEqual(get(service, "/v1/vault", None)[0], 401)
                self.assertEqual(get(service, "/v1/vault", "wrong")[0], 401)
                status, cache_control, manifest = get(service, "/v1/vault")
                self.assertEqual((status, cache_control), (200, "no-store"))
                self.assertEqual(set(manifest), {"key", "snapshot"})
                prefix = "/v1/vault/" + manifest["snapshot"]
                status, _, payload = get(service, prefix + "/items?filter=favourites&offset=0")
                self.assertEqual(status, 200)
                self.assertEqual(len(payload["rows"]), 2)
                self.assertEqual(payload["rows"][0]["name"], SYNC["ciphers"][0]["name"])
                self.assertEqual(get(service, prefix + "/items?filter=unfiled")[2]["rows"], [])
                self.assertEqual(len(get(service, prefix + "/folders")[2]["rows"]), 2)
                self.assertEqual(len(get(service, prefix + "/items?filter=" + SYNC["folders"][0]["id"])[2]["rows"]), 3)
                self.assertEqual(get(service, prefix + "/items?filter=unexpected")[0], 400)
                self.assertEqual(get(service, prefix + "/items?offset=99999999")[0], 400)
                self.assertEqual(get(service, prefix + "/items", "wrong")[0], 410)
                now[0] = SNAPSHOT_SECONDS
                self.assertEqual(get(service, prefix + "/items")[0], 410)

    def test_all_pages_fit_and_keep_their_order(self):
        payload = copy.deepcopy(SYNC)
        payload["ciphers"] = []
        expected_ids = []
        for index in range(30):
            item = copy.deepcopy(SYNC["ciphers"][0])
            item["id"] = f"10000000-0000-4000-8000-{index:012d}"
            item["name"] = "2." + "a" * (700 if index != 11 else PAGE_BYTES)
            item["notes"] = "2." + "a" * PAGE_BYTES
            item["login"]["totp"] = "2.fake-totp"
            payload["ciphers"].append(item)
            if index != 11:
                expected_ids.append(item["id"])
        vault = project_vault(payload)
        received = []
        skipped = 0
        offset = 0
        while offset is not None:
            result = page(vault, "items", "all", offset)
            self.assertLessEqual(len(encoded(result)), PAGE_BYTES)
            for item in result["rows"]:
                self.assertNotIn("notes", item)
                self.assertNotIn("totp", item["login"])
                received.append(item["id"])
            skipped += result["skipped"]
            next_offset = result["next"]
            if next_offset is not None:
                self.assertGreater(next_offset, offset)
            offset = next_offset
        self.assertEqual(received, expected_ids)
        self.assertEqual(skipped, 1)

    def test_upstream_redirect_is_not_followed(self):
        class RedirectFixture(VaultwardenFixture):
            def do_GET(self):
                self.send_response(302)
                self.send_header("Location", f"http://127.0.0.1:{self.server.server_port}/redirected")
                self.end_headers()
                if self.path == "/redirected":
                    redirected.append(self.headers.get("Authorization"))

        redirected = []
        with running_server(RedirectFixture) as upstream:
            sessions = Sessions(f"http://127.0.0.1:{upstream.server_port}")
            with running_server(SyncHandler, sessions) as service:
                self.assertEqual(get(service, "/v1/vault")[0], 502)
        self.assertEqual(redirected, [])


if __name__ == "__main__":
    unittest.main()
