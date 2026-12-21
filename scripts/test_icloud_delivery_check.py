#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import icloud_delivery_check as check


class GuardrailTests(unittest.TestCase):
    def test_whenAckMissing_thenRefusesToRun(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            cloud_dir = Path(tmp) / "com~apple~CloudDocs" / "PestoTest"
            cloud_dir.mkdir(parents=True)
            with self.assertRaises(check.GuardrailError) as ctx:
                check.validate_guardrails(
                    folder=cloud_dir,
                    env={},
                    allow_local_dry_run=False,
                )
            self.assertIn("PESTO_ICLOUD_TEST_ACCOUNT_ACK=1", str(ctx.exception))

    def test_whenFolderOutsideCloudDocs_thenRefusesToRun(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            outside = Path(tmp) / "not-icloud"
            outside.mkdir()
            with self.assertRaises(check.GuardrailError) as ctx:
                check.validate_guardrails(
                    folder=outside,
                    env={"PESTO_ICLOUD_TEST_ACCOUNT_ACK": "1"},
                    allow_local_dry_run=False,
                )
            self.assertIn("com~apple~CloudDocs", str(ctx.exception))

    def test_whenSymlinkEscapesCloudDocs_thenRefusesToRun(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            outside = Path(tmp) / "outside"
            outside.mkdir()
            cloud_root = Path(tmp) / "com~apple~CloudDocs"
            cloud_root.mkdir()
            escape = cloud_root / "escape"
            escape.symlink_to(outside)
            with self.assertRaises(check.GuardrailError):
                check.validate_guardrails(
                    folder=escape,
                    env={"PESTO_ICLOUD_TEST_ACCOUNT_ACK": "1"},
                    allow_local_dry_run=False,
                )

    def test_whenAckSetAndFolderInsideCloudDocs_thenPassesPrecheck(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            cloud_dir = Path(tmp) / "com~apple~CloudDocs" / "PestoTest"
            cloud_dir.mkdir(parents=True)
            resolved = check.validate_guardrails(
                folder=cloud_dir,
                env={"PESTO_ICLOUD_TEST_ACCOUNT_ACK": "1"},
                allow_local_dry_run=False,
            )
            self.assertEqual(resolved, cloud_dir.resolve())

    def test_whenRemoteHasFlagInjection_thenRejectsRemote(self) -> None:
        for bad in ["-oProxyCommand=id", "user@host;rm -rf /", "host name", ""]:
            with self.assertRaises(check.GuardrailError, msg=f"should reject {bad!r}"):
                check.validate_remote_target(bad)

    def test_whenRemoteIsValidUserHost_thenAccepts(self) -> None:
        self.assertEqual(check.validate_remote_target("testuser@mac-vm.local"), "testuser@mac-vm.local")
        self.assertEqual(check.validate_remote_target("192.168.64.5"), "192.168.64.5")

    def test_whenRunFailsMidway_thenPerRunSubfolderIsCleanedUp(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            created_run_dir: list[Path] = []

            def boom(run_dir: Path) -> None:
                created_run_dir.append(run_dir)
                (run_dir / "marker.txt").write_text("x", encoding="utf-8")
                raise RuntimeError("simulated mid-run failure")

            with self.assertRaises(RuntimeError):
                with check.managed_run_folder(base) as run_dir:
                    boom(run_dir)

            self.assertEqual(len(created_run_dir), 1)
            self.assertFalse(created_run_dir[0].exists())

    def test_whenBuildRemotePeerCommand_thenUsesQuotedArgsAndNoSecrets(self) -> None:
        cmd = check.build_remote_ssh_command(
            remote="testuser@mac-vm.local",
            remote_tool="/tmp/SyncPeerTool",
            remote_run_dir="/Users/test/Library/Mobile Documents/com~apple~CloudDocs/PestoTest/run-1",
            session="sess-123",
            device_id="peer-b",
            device_name="Peer B",
        )
        self.assertEqual(cmd[:3], ["ssh", "-o", "BatchMode=yes"])
        self.assertIn("testuser@mac-vm.local", cmd)
        joined = " ".join(cmd)
        self.assertIn("XCTestSessionIdentifier=sess-123", joined)
        self.assertNotIn("RECOVERY", joined.upper())


class LocalDryRunIntegrationTests(unittest.TestCase):
    def test_whenLocalDryRunRunsAgainstBuiltSyncPeerTool_thenVerifiesDeliveryAndDeletion(self) -> None:
        repo_root = Path(__file__).resolve().parent.parent
        tool = check.find_sync_peer_tool(repo_root)
        if tool is None:
            self.skipTest("SyncPeerTool not built yet; run swift build --product SyncPeerTool first")

        result = check.run_single_host_check(
            tool_path=tool,
            base_folder=None,
            allow_local_dry_run=True,
            timeout_seconds=30.0,
            env={},
        )
        self.assertTrue(result["ok"])
        self.assertTrue(result["delivered"])
        self.assertTrue(result["deletion_propagated"])
        self.assertTrue(result["dry_run"])


if __name__ == "__main__":
    unittest.main()
