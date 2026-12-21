#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Automated real iCloud Drive delivery & deletion check using isolated SyncPeerTool peers.

Guardrails:
- Refuses to run unless PESTO_ICLOUD_TEST_ACCOUNT_ACK=1 and PESTO_ICLOUD_TEST_FOLDER
  resolves inside com~apple~CloudDocs with isUbiquitous == true.
- --allow-local-dry-run exercises the full orchestration protocol against a temporary
  local folder without touching iCloud Drive.
- Always operates inside a unique per-run subfolder and cleans it up on exit.
"""

from __future__ import annotations

import argparse
import contextlib
import json
import os
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import uuid
from pathlib import Path
from typing import Any, Iterator

REMOTE_TARGET_RE = re.compile(r"^[A-Za-z0-9._-]+(@[A-Za-z0-9._:-]+)?$")
CLOUD_DOCS_COMPONENT = "com~apple~CloudDocs"


class GuardrailError(ValueError):
    """Raised when safety guardrails prevent touching a non-test or unsafe target."""


def validate_guardrails(
    folder: Path | None,
    env: dict[str, str],
    allow_local_dry_run: bool,
) -> Path | None:
    if allow_local_dry_run:
        return folder.resolve() if folder is not None else None

    if env.get("PESTO_ICLOUD_TEST_ACCOUNT_ACK") != "1":
        raise GuardrailError(
            "Refusing to run against iCloud Drive without PESTO_ICLOUD_TEST_ACCOUNT_ACK=1 "
            "(confirming this host uses a dedicated test Apple Account, never personal hardware)."
        )

    if folder is None:
        raw = env.get("PESTO_ICLOUD_TEST_FOLDER", "").strip()
        if not raw:
            raise GuardrailError(
                "PESTO_ICLOUD_TEST_FOLDER (or --folder) is required and must point inside "
                f"{CLOUD_DOCS_COMPONENT}."
            )
        folder = Path(raw)

    resolved = folder.expanduser().resolve(strict=True)
    if not resolved.is_dir():
        raise GuardrailError(f"Test folder is not a directory: {resolved}")

    if CLOUD_DOCS_COMPONENT not in resolved.parts:
        raise GuardrailError(
            f"Refusing to run: {resolved} is not inside {CLOUD_DOCS_COMPONENT}."
        )
    if resolved.name == CLOUD_DOCS_COMPONENT:
        raise GuardrailError(
            f"Refusing to run directly in the root of {CLOUD_DOCS_COMPONENT}; "
            "pass a dedicated test subfolder."
        )
    return resolved


def validate_remote_target(remote: str) -> str:
    if not remote or remote.startswith("-") or not REMOTE_TARGET_RE.match(remote):
        raise GuardrailError(f"Invalid --remote target: {remote!r}")
    return remote


@contextlib.contextmanager
def managed_run_folder(base_folder: Path) -> Iterator[Path]:
    run_name = f"pesto-icloud-check-{int(time.time())}-{uuid.uuid4().hex[:8]}"
    run_dir = base_folder / run_name
    run_dir.mkdir(parents=True, exist_ok=False)
    try:
        yield run_dir
    finally:
        shutil.rmtree(run_dir, ignore_errors=True)


def find_sync_peer_tool(repo_root: Path) -> Path | None:
    candidates = [
        repo_root / ".build" / "debug" / "SyncPeerTool",
        repo_root / ".build" / "arm64-apple-macosx" / "debug" / "SyncPeerTool",
        repo_root / ".build" / "x86_64-apple-macosx" / "debug" / "SyncPeerTool",
    ]
    for candidate in candidates:
        if candidate.is_file() and os.access(candidate, os.X_OK):
            return candidate
    return None


def build_remote_ssh_command(
    *,
    remote: str,
    remote_tool: str,
    remote_run_dir: str,
    session: str,
    device_id: str,
    device_name: str,
) -> list[str]:
    validated = validate_remote_target(remote)
    remote_tmp = f"/tmp/pesto-icloud-peer-{session}"
    remote_cmd = (
        f"mkdir -p {shlex.quote(remote_tmp)}/ui {shlex.quote(remote_tmp)}/store && "
        f"XCTestSessionIdentifier={shlex.quote(session)} "
        f"PESTO_UITEST_DIR={shlex.quote(remote_tmp + '/ui')} "
        f"PESTO_UITEST_SESSION={shlex.quote(session)} "
        f"{shlex.quote(remote_tool)} -UITestMode "
        f"--store-dir {shlex.quote(remote_tmp + '/store')} "
        f"--sync-dir {shlex.quote(remote_run_dir)} "
        f"--device-id {shlex.quote(device_id)} "
        f"--device-name {shlex.quote(device_name)}"
    )
    return ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=15", validated, remote_cmd]


class PeerClient:
    def __init__(self, argv: list[str], env: dict[str, str] | None = None) -> None:
        self._proc = subprocess.Popen(
            argv,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            bufsize=1,
            env=env,
        )

    def send(self, payload: dict[str, Any]) -> dict[str, Any]:
        assert self._proc.stdin is not None and self._proc.stdout is not None
        self._proc.stdin.write(json.dumps(payload) + "\n")
        self._proc.stdin.flush()
        line = self._proc.stdout.readline()
        if not line:
            stderr = self._proc.stderr.read() if self._proc.stderr else ""
            raise RuntimeError(f"SyncPeerTool exited unexpectedly (rc={self._proc.poll()}): {stderr.strip()}")
        return json.loads(line)

    def close(self) -> None:
        try:
            if self._proc.poll() is None:
                try:
                    self.send({"op": "quit"})
                except Exception:
                    pass
                try:
                    self._proc.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    self._proc.terminate()
                    try:
                        self._proc.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        self._proc.kill()
                        self._proc.wait(timeout=5)
        finally:
            for pipe in (self._proc.stdin, self._proc.stdout, self._proc.stderr):
                if pipe is not None:
                    try:
                        pipe.close()
                    except Exception:
                        pass


def start_local_peer(
    *,
    tool_path: Path,
    work_dir: Path,
    sync_dir: Path,
    device_id: str,
    device_name: str,
) -> PeerClient:
    session = uuid.uuid4().hex
    ui_dir = work_dir / f"{device_id}-ui"
    store_dir = work_dir / f"{device_id}-store"
    ui_dir.mkdir(parents=True, exist_ok=True)
    store_dir.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    env["XCTestSessionIdentifier"] = session
    env["PESTO_UITEST_DIR"] = str(ui_dir)
    env["PESTO_UITEST_SESSION"] = session
    argv = [
        str(tool_path),
        "-UITestMode",
        "--store-dir", str(store_dir),
        "--sync-dir", str(sync_dir),
        "--device-id", device_id,
        "--device-name", device_name,
    ]
    return PeerClient(argv, env=env)


def poll_until(timeout_seconds: float, interval_seconds: float, fn) -> Any:
    deadline = time.monotonic() + timeout_seconds
    last_val = None
    while time.monotonic() < deadline:
        last_val = fn()
        if last_val:
            return last_val
        time.sleep(interval_seconds)
    raise TimeoutError(f"Timed out after {timeout_seconds:.1f}s (last={last_val!r})")


def _assert_ok(resp: dict[str, Any], label: str) -> dict[str, Any]:
    if not resp.get("ok"):
        raise RuntimeError(f"{label} failed: {resp}")
    return resp


def run_single_host_check(
    *,
    tool_path: Path,
    base_folder: Path | None,
    allow_local_dry_run: bool,
    timeout_seconds: float,
    env: dict[str, str],
) -> dict[str, Any]:
    validated = validate_guardrails(base_folder, env, allow_local_dry_run)
    marker = f"iCloud-Synthetic-{uuid.uuid4().hex[:12]}"

    with tempfile.TemporaryDirectory(prefix="pesto-icloud-work-") as work_tmp:
        work_dir = Path(work_tmp)
        root_base = validated if validated is not None else (work_dir / "local-cloud")
        root_base.mkdir(parents=True, exist_ok=True)

        with managed_run_folder(root_base) as run_dir:
            peer_a = start_local_peer(
                tool_path=tool_path,
                work_dir=work_dir,
                sync_dir=run_dir,
                device_id="icloud-peer-a",
                device_name="iCloud Peer A",
            )
            peer_b: PeerClient | None = None
            try:
                turned_on = _assert_ok(peer_a.send({"op": "turnOn"}), "peer_a.turnOn")
                recovery_key = turned_on.get("recoveryKey")
                if not recovery_key:
                    raise RuntimeError(f"peer_a.turnOn returned no recoveryKey: {turned_on}")

                if not allow_local_dry_run:
                    init_cloud = _assert_ok(peer_a.send({"op": "cloudStatus"}), "peer_a.cloudStatus")
                    if not init_cloud.get("folderIsUbiquitous"):
                        raise GuardrailError(
                            f"Folder is not ubiquitous according to macOS iCloud Drive: {run_dir}"
                        )

                _assert_ok(peer_a.send({"op": "copy", "text": marker}), "peer_a.copy")

                def uploaded_check() -> dict[str, Any] | None:
                    _assert_ok(peer_a.send({"op": "syncNow"}), "peer_a.syncNow")
                    cs = _assert_ok(peer_a.send({"op": "cloudStatus"}), "peer_a.cloudStatus")
                    if allow_local_dry_run:
                        return cs if (cs.get("fileCount") or 0) > 0 else None
                    return cs if cs.get("allUploaded") else None

                upload_status = poll_until(timeout_seconds, 0.5, uploaded_check)

                evict_resp = _assert_ok(peer_a.send({"op": "evict"}), "peer_a.evict")
                evicted_count = int(evict_resp.get("evictedCount") or 0)
                if not allow_local_dry_run:
                    if evicted_count == 0:
                        raise RuntimeError(f"Expected ubiquitous files to evict, got: {evict_resp}")
                    poll_until(
                        timeout_seconds,
                        0.5,
                        lambda: _assert_ok(peer_a.send({"op": "cloudStatus"}), "peer_a.cloudStatus").get("anyDataless"),
                    )

                peer_b = start_local_peer(
                    tool_path=tool_path,
                    work_dir=work_dir,
                    sync_dir=run_dir,
                    device_id="icloud-peer-b",
                    device_name="iCloud Peer B",
                )
                _assert_ok(peer_b.send({"op": "turnOn"}), "peer_b.turnOn")
                use_resp = _assert_ok(
                    peer_b.send({"op": "useRecoveryKey", "key": recovery_key}),
                    "peer_b.useRecoveryKey",
                )
                if (use_resp.get("flow") or "").startswith("failed:"):
                    raise RuntimeError(f"peer_b.useRecoveryKey failed flow: {use_resp}")
                if use_resp.get("flow") == "joinOffer":
                    _assert_ok(peer_b.send({"op": "confirmJoin"}), "peer_b.confirmJoin")

                def delivered_check() -> bool:
                    _assert_ok(peer_b.send({"op": "syncNow"}), "peer_b.syncNow")
                    st = _assert_ok(peer_b.send({"op": "state"}), "peer_b.state")
                    return marker in (st.get("clips") or [])

                poll_until(timeout_seconds, 0.5, delivered_check)

                _assert_ok(peer_a.send({"op": "delete", "text": marker}), "peer_a.delete")
                _assert_ok(peer_a.send({"op": "syncNow"}), "peer_a.syncNow(delete)")

                def deleted_check() -> bool:
                    _assert_ok(peer_a.send({"op": "syncNow"}), "peer_a.syncNow(delete-poll)")
                    _assert_ok(peer_b.send({"op": "syncNow"}), "peer_b.syncNow(delete-poll)")
                    st = _assert_ok(peer_b.send({"op": "state"}), "peer_b.state(delete)")
                    return marker not in (st.get("clips") or [])

                poll_until(timeout_seconds, 0.5, deleted_check)

                return {
                    "ok": True,
                    "mode": "single-host-evict",
                    "dry_run": allow_local_dry_run,
                    "marker": marker,
                    "uploaded_files": upload_status.get("fileCount"),
                    "evicted_count": evicted_count,
                    "delivered": True,
                    "deletion_propagated": True,
                }
            finally:
                if peer_b is not None:
                    peer_b.close()
                peer_a.close()


def run_two_host_check(
    *,
    tool_path: Path,
    base_folder: Path | None,
    remote: str,
    remote_tool: str,
    remote_base_folder: str,
    timeout_seconds: float,
    env: dict[str, str],
) -> dict[str, Any]:
    validated = validate_guardrails(base_folder, env, allow_local_dry_run=False)
    assert validated is not None
    validate_remote_target(remote)
    if CLOUD_DOCS_COMPONENT not in Path(remote_base_folder).parts:
        raise GuardrailError(f"Remote folder must be inside {CLOUD_DOCS_COMPONENT}: {remote_base_folder}")

    marker = f"iCloud-TwoHost-{uuid.uuid4().hex[:12]}"
    session_b = uuid.uuid4().hex

    with tempfile.TemporaryDirectory(prefix="pesto-icloud-work-") as work_tmp:
        work_dir = Path(work_tmp)
        with managed_run_folder(validated) as run_dir:
            remote_run_dir = f"{remote_base_folder.rstrip('/')}/{run_dir.name}"
            peer_a = start_local_peer(
                tool_path=tool_path,
                work_dir=work_dir,
                sync_dir=run_dir,
                device_id="icloud-host-a",
                device_name="iCloud Host A",
            )
            peer_b: PeerClient | None = None
            try:
                turned_on = _assert_ok(peer_a.send({"op": "turnOn"}), "peer_a.turnOn")
                recovery_key = turned_on.get("recoveryKey")
                if not recovery_key:
                    raise RuntimeError(f"peer_a.turnOn returned no recoveryKey: {turned_on}")

                init_cloud = _assert_ok(peer_a.send({"op": "cloudStatus"}), "peer_a.cloudStatus")
                if not init_cloud.get("folderIsUbiquitous"):
                    raise GuardrailError(f"Folder is not ubiquitous: {run_dir}")

                _assert_ok(peer_a.send({"op": "copy", "text": marker}), "peer_a.copy")
                poll_until(
                    timeout_seconds,
                    1.0,
                    lambda: (
                        _assert_ok(peer_a.send({"op": "syncNow"}), "peer_a.syncNow"),
                        _assert_ok(peer_a.send({"op": "cloudStatus"}), "peer_a.cloudStatus").get("allUploaded"),
                    )[1],
                )

                ssh_argv = build_remote_ssh_command(
                    remote=remote,
                    remote_tool=remote_tool,
                    remote_run_dir=remote_run_dir,
                    session=session_b,
                    device_id="icloud-host-b",
                    device_name="iCloud Host B",
                )
                peer_b = PeerClient(ssh_argv)
                _assert_ok(peer_b.send({"op": "turnOn"}), "peer_b.turnOn")
                use_resp = _assert_ok(
                    peer_b.send({"op": "useRecoveryKey", "key": recovery_key}),
                    "peer_b.useRecoveryKey",
                )
                if (use_resp.get("flow") or "").startswith("failed:"):
                    raise RuntimeError(f"peer_b.useRecoveryKey failed flow: {use_resp}")
                if use_resp.get("flow") == "joinOffer":
                    _assert_ok(peer_b.send({"op": "confirmJoin"}), "peer_b.confirmJoin")

                poll_until(
                    timeout_seconds,
                    1.0,
                    lambda: (
                        _assert_ok(peer_b.send({"op": "syncNow"}), "peer_b.syncNow"),
                        marker in (_assert_ok(peer_b.send({"op": "state"}), "peer_b.state").get("clips") or []),
                    )[1],
                )

                _assert_ok(peer_a.send({"op": "delete", "text": marker}), "peer_a.delete")
                poll_until(
                    timeout_seconds,
                    1.0,
                    lambda: (
                        _assert_ok(peer_a.send({"op": "syncNow"}), "peer_a.syncNow(delete)"),
                        _assert_ok(peer_b.send({"op": "syncNow"}), "peer_b.syncNow(delete)"),
                        marker not in (_assert_ok(peer_b.send({"op": "state"}), "peer_b.state(delete)").get("clips") or []),
                    )[2],
                )

                return {
                    "ok": True,
                    "mode": "two-host",
                    "dry_run": False,
                    "remote": remote,
                    "marker": marker,
                    "delivered": True,
                    "deletion_propagated": True,
                }
            finally:
                if peer_b is not None:
                    peer_b.close()
                peer_a.close()
                cleanup_cmd = [
                    "ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10",
                    remote, f"rm -rf {shlex.quote(f'/tmp/pesto-icloud-peer-{session_b}')}",
                ]
                subprocess.run(cleanup_cmd, check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Real iCloud Drive delivery & deletion check for Pesto Sync.")
    parser.add_argument("--mode", choices=["single-host-evict", "two-host"], default="single-host-evict")
    parser.add_argument("--folder", type=Path, default=None, help="Dedicated test folder inside com~apple~CloudDocs.")
    parser.add_argument("--remote", default=None, help="SSH target user@host for --mode two-host.")
    parser.add_argument("--remote-tool", default=None, help="Path to SyncPeerTool on the remote test host.")
    parser.add_argument("--remote-folder", default=None, help="Path to the shared iCloud test folder on the remote host.")
    parser.add_argument("--tool", type=Path, default=None, help="Path to local SyncPeerTool binary.")
    parser.add_argument("--timeout", type=float, default=120.0, help="Per-phase timeout in seconds.")
    parser.add_argument(
        "--allow-local-dry-run",
        action="store_true",
        help="Run single-host orchestration against a temp local folder without iCloud Drive (for CI/unit checks).",
    )
    parser.add_argument("--json", action="store_true", help="Print machine-readable JSON summary.")
    args = parser.parse_args(argv)

    def _handle_signal(signum: int, _frame: Any) -> None:
        raise KeyboardInterrupt(f"Interrupted by signal {signum}")

    signal.signal(signal.SIGTERM, _handle_signal)

    repo_root = Path(__file__).resolve().parent.parent
    tool = args.tool or find_sync_peer_tool(repo_root)
    if tool is None or not tool.is_file():
        print("error: SyncPeerTool binary not found; build it with `swift build --product SyncPeerTool`.", file=sys.stderr)
        return 2

    try:
        if args.mode == "single-host-evict":
            result = run_single_host_check(
                tool_path=tool,
                base_folder=args.folder,
                allow_local_dry_run=args.allow_local_dry_run,
                timeout_seconds=args.timeout,
                env=dict(os.environ),
            )
        else:
            if args.allow_local_dry_run:
                raise GuardrailError("--allow-local-dry-run is only supported with --mode single-host-evict")
            if not args.remote or not args.remote_tool or not args.remote_folder:
                raise GuardrailError("--mode two-host requires --remote, --remote-tool, and --remote-folder")
            result = run_two_host_check(
                tool_path=tool,
                base_folder=args.folder,
                remote=args.remote,
                remote_tool=args.remote_tool,
                remote_base_folder=args.remote_folder,
                timeout_seconds=args.timeout,
                env=dict(os.environ),
            )
    except (GuardrailError, TimeoutError, RuntimeError) as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        return 1

    if args.json:
        print(json.dumps(result, indent=2))
    else:
        print(
            f"PASS: iCloud delivery check ({result['mode']}, dry_run={result['dry_run']}) "
            f"verified clip {result['marker']} arrival and deletion propagation."
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
