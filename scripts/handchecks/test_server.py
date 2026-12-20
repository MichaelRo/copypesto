#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Smoke and security tests for the local Pesto hand-checks server."""
from __future__ import annotations

import base64
import importlib.util
import json
import os
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path


def load_server_module(data_dir: Path):
    os.environ["HANDCHECKS_DATA_DIR"] = str(data_dir)
    os.environ["HANDCHECKS_PORT"] = "0"
    server_path = Path(__file__).resolve().parent / "server.py"
    spec = importlib.util.spec_from_file_location("pesto_handchecks_server", server_path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class HandChecksServerTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory(prefix="pesto-handchecks-test-")
        self.data_dir = Path(self.tmp.name)
        self.mod = load_server_module(self.data_dir)
        self.server = self.mod.create_server("127.0.0.1", 0)
        self.port = self.server.server_address[1]
        self.base_url = f"http://127.0.0.1:{self.port}"
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self) -> None:
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=2)
        self.tmp.cleanup()

    def _request(
        self,
        path: str,
        *,
        method: str = "GET",
        payload: dict | None = None,
        headers: dict[str, str] | None = None,
    ) -> tuple[int, dict[str, str], bytes]:
        data = json.dumps(payload).encode("utf-8") if payload is not None else None
        req_headers = {"Host": f"127.0.0.1:{self.port}"}
        if data is not None:
            req_headers["Content-Type"] = "application/json"
            req_headers["Origin"] = self.base_url
        if headers:
            req_headers.update(headers)
        req = urllib.request.Request(f"{self.base_url}{path}", data=data, headers=req_headers, method=method)
        try:
            with urllib.request.urlopen(req) as resp:
                return resp.status, dict(resp.headers), resp.read()
        except urllib.error.HTTPError as exc:
            return exc.code, dict(exc.headers), exc.read()

    def test_rejects_foreign_host_and_origin(self) -> None:
        code, _, _ = self._request("/api/state", headers={"Host": "evil.example:8787"})
        self.assertEqual(code, 403)

        code, _, _ = self._request(
            "/api/item",
            method="POST",
            payload={"id": "m-ocr", "patch": {"status": "pass"}, "rev": 1},
            headers={"Origin": "https://evil.example"},
        )
        self.assertEqual(code, 403)

        # Cross-site fetch metadata must also be blocked on both GET and POST.
        code, _, _ = self._request("/api/state", headers={"Sec-Fetch-Site": "cross-site"})
        self.assertEqual(code, 403)
        code, _, _ = self._request(
            "/api/item",
            method="POST",
            payload={"id": "m-ocr", "patch": {"status": "pass"}, "rev": 1},
            headers={"Sec-Fetch-Site": "cross-site"},
        )
        self.assertEqual(code, 403)

    def test_nul_byte_attachment_and_reset_backup_mode(self) -> None:
        code, _, _ = self._request("/attachments/foo%00bar.png")
        self.assertEqual(code, 404)

        self._request(
            "/api/item",
            method="POST",
            payload={"id": "m-ocr", "patch": {"status": "pass"}, "rev": 1},
        )
        code, _, _ = self._request("/api/reset", method="POST", payload={})
        self.assertEqual(code, 200)
        backups = list(self.data_dir.glob("state-backup-*.json"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].stat().st_mode & 0o777, 0o600)

    def test_atomic_item_persistence_and_markdown_export(self) -> None:
        code, _, body = self._request(
            "/api/item",
            method="POST",
            payload={"id": "m-ocr", "patch": {"status": "issue", "note": "Line 1\n- Bullet 2"}, "rev": 1},
        )
        self.assertEqual(code, 200)
        parsed = json.loads(body.decode("utf-8"))
        self.assertTrue(parsed["ok"])
        self.assertEqual(parsed["item"]["status"], "issue")

        # Stale revision must be ignored without clobbering newer note.
        code, _, stale_body = self._request(
            "/api/item",
            method="POST",
            payload={"id": "m-ocr", "patch": {"note": "old"}, "rev": 0},
        )
        self.assertEqual(code, 200)
        self.assertTrue(json.loads(stale_body.decode("utf-8")).get("ignoredStale"))

        state_disk = json.loads((self.data_dir / "state.json").read_text(encoding="utf-8"))
        self.assertEqual(state_disk["items"]["m-ocr"]["note"], "Line 1\n- Bullet 2")
        md = (self.data_dir / "results.md").read_text(encoding="utf-8")
        self.assertIn("m-ocr", md)
        self.assertIn("- Bullet 2", md)

    def test_upload_and_path_traversal_blocked(self) -> None:
        tiny_png = base64.b64encode(b"\x89PNG\r\n\x1a\n").decode("ascii")
        code, _, body = self._request(
            "/api/upload",
            method="POST",
            payload={
                "id": "m-ocr",
                "name": "receipt.png",
                "type": "image/png",
                "dataUrl": f"data:image/png;base64,{tiny_png}",
            },
        )
        self.assertEqual(code, 200)
        att = json.loads(body.decode("utf-8"))["attachment"]
        self.assertTrue((self.data_dir / att["path"]).is_file())

        # Direct path traversal outside attachments must return 404.
        code, _, _ = self._request("/attachments/../state.json")
        self.assertEqual(code, 404)

        # Invalid base64 must return 400.
        code, _, _ = self._request(
            "/api/upload",
            method="POST",
            payload={
                "id": "m-ocr",
                "name": "bad.png",
                "type": "image/png",
                "dataUrl": "data:image/png;base64,!!!not-base64!!!",
            },
        )
        self.assertEqual(code, 400)


if __name__ == "__main__":
    unittest.main()
