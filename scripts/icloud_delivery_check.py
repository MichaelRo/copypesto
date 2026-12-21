#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Automated real iCloud Drive delivery & deletion check using isolated SyncPeerTool peers.

Guardrails:
- Refuses to run unless PESTO_ICLOUD_TEST_ACCOUNT_ACK=1 and PESTO_ICLOUD_TEST_FOLDER
  resolves inside com~apple~CloudDocs with isUbiquitous == true.
- --allow-local-dry-run exercises the full orchestration protocol against a temporary
  local folder without touching iCloud Drive (and rejects --folder).
- Always operates inside a unique per-run subfolder and cleans it up on exit.
"""

from __future__ import annotations

import argparse
import collections
import contextlib
import json
import os
import posixpath
import re
import selectors
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import uuid
from pathlib import Path, PurePosixPath
from typing import Any, Iterator

REMOTE_TARGET_RE = re.compile(r"^[A-Za-z0-9._-]+(@[A-Za-z0-9._:-]+)?$")
SESSION_ID_RE = re.compile(r"^[A-Za-z0-9._-]+$")
CLOUD_DOCS_COMPONENT = "com~apple~CloudDocs"
SENSITIVE_RESPONSE_KEYS = frozenset({"recoveryKey", "key"})


class GuardrailError(ValueError):
    """Raised when safety guardrails prevent touching a non-test or unsafe target."""


def redact_response(resp: dict[str, Any]) -> dict[str, Any]:
    return {
        k: ("<redacted>" if k in SENSITIVE_RESPONSE_KEYS and v is not None else v)
        for k, v in resp.items()
    }


def validate_guardrails(
    folder: Path | None,
    env: dict[str, str],
    allow_local_dry_run: bool,
) -> Path | None:
    if allow_local_dry_run:
        if folder is not None:
            raise GuardrailError("--folder cannot be used with --allow-local-dry-run")
        return None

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


def validate_remote_folder(remote_base_folder: str) -> str:
    if not remote_base_folder or not remote_base_folder.startswith("/"):
        raise GuardrailError(
            f"Remote folder must be an absolute path inside {CLOUD_DOCS_COMPONENT}: {remote_base_folder!r}"
        )
    raw_parts = PurePosixPath(remote_base_folder).parts
    if ".." in raw_parts:
        raise GuardrailError(f"Remote folder must not contain '..': {remote_base_folder!r}")
    normalized = posixpath.normpath(remote_base_folder)
    norm_parts = PurePosixPath(normalized).parts
    if CLOUD_DOCS_COMPONENT not in norm_parts:
        raise GuardrailError(
            f"Remote folder must be inside {CLOUD_DOCS_COMPONENT}: {normalized!r}"
        )
    if norm_parts[-1] == CLOUD_DOCS_COMPONENT:
        raise GuardrailError(
            f"Refusing to run directly in the root of {CLOUD_DOCS_COMPONENT} on remote host; "
            "pass a dedicated test subfolder."
        )
    return normalized


def validate_remote_target(remote: str) -> str:
    if not remote or remote.startswith("-") or not REMOTE_TARGET_RE.match(remote):
        raise GuardrailError(f"Invalid --remote target: {remote!r}")
    return remote


def validate_session_id(session: str) -> str:
    if not session or not SESSION_ID_RE.match(session):
        raise GuardrailError(f"Invalid session identifier: {session!r}")
    return session


@contextlib.contextmanager
def managed_run_folder(base_folder: Path) -> Iterator[Path]:
    run_name = f"pesto-icloud-check-{int(time.time())}-{uuid.uuid4().hex[:8]}"
    run_dir = base_folder / run_name
    run_dir.mkdir(parents=True, exist_ok=False)
    try:
        yield run_dir
    finally:
        for attempt in range(3):
            shutil.rmtree(run_dir, ignore_errors=True)
            if not run_dir.exists():
                break
            if attempt < 2:
                time.sleep(0.5)
        if run_dir.exists():
            print(f"warning: failed to remove temporary run folder: {run_dir}", file=sys.stderr)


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
    validated_session = validate_session_id(session)
    remote_tmp = f"/tmp/pesto-icloud-peer-{validated_session}"
    remote_cmd = (
        f"umask 077 && mkdir -p -m 700 {shlex.quote(remote_tmp)} "
        f"{shlex.quote(remote_tmp + '/ui')} {shlex.quote(remote_tmp + '/store')} && "
        f"XCTestSessionIdentifier={shlex.quote(validated_session)} "
        f"PESTO_UITEST_DIR={shlex.quote(remote_tmp + '/ui')} "
        f"PESTO_UITEST_SESSION={shlex.quote(validated_session)} "
        f"{shlex.quote(remote_tool)} -UITestMode "
        f"--store-dir {shlex.quote(remote_tmp + '/store')} "
        f"--sync-dir {shlex.quote(remote_run_dir)} "
        f"--device-id {shlex.quote(device_id)} "
        f"--device-name {shlex.quote(device_name)}"
    )
    return [
        "ssh",
        "-o", "BatchMode=yes",
        "-o", "ConnectTimeout=15",
        "-o", "ServerAliveInterval=15",
        "-o", "ServerAliveCountMax=3",
        "--",
        validated,
        remote_cmd,
    ]


class PeerClient:
    def __init__(self, argv: list[str], env: dict[str, str] | None = None) -> None:
        self._proc = subprocess.Popen(
            argv,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            bufsize=0,
            env=env,
        )
        self._buf = bytearray()
        self._stderr_lines: collections.deque[str] = collections.deque(maxlen=200)
        self._stderr_thread = threading.Thread(target=self._drain_stderr, daemon=True)
        self._stderr_thread.start()

    def _drain_stderr(self) -> None:
        stderr = self._proc.stderr
        if stderr is None:
            return
        try:
            for raw_line in iter(stderr.readline, b""):
                self._stderr_lines.append(raw_line.decode("utf-8", errors="replace").rstrip())
        except Exception:
            pass

    def _stderr_summary(self) -> str:
        return "\n".join(self._stderr_lines).strip()

    def send(self, payload: dict[str, Any], timeout: float = 30.0) -> dict[str, Any]:
        assert self._proc.stdin is not None and self._proc.stdout is not None
        encoded = (json.dumps(payload) + "\n").encode("utf-8")
        self._proc.stdin.write(encoded)
        self._proc.stdin.flush()

        deadline = time.monotonic() + timeout
        stdout_fd = self._proc.stdout.fileno()
        while True:
            nl = self._buf.find(b"\n")
            if nl != -1:
                raw_line = bytes(self._buf[:nl])
                del self._buf[: nl + 1]
                return json.loads(raw_line.decode("utf-8"))

            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError(
                    f"SyncPeerTool timed out after {timeout:.1f}s waiting for response to op={payload.get('op')!r}"
                )

            with selectors.DefaultSelector() as sel:
                sel.register(stdout_fd, selectors.EVENT_READ)
                events = sel.select(timeout=remaining)
            if not events:
                raise TimeoutError(
                    f"SyncPeerTool timed out after {timeout:.1f}s waiting for response to op={payload.get('op')!r}"
                )
            chunk = os.read(stdout_fd, 65536)
            if not chunk:
                self._stderr_thread.join(timeout=1.0)
                raise RuntimeError(
                    f"SyncPeerTool exited unexpectedly (rc={self._proc.poll()}): {self._stderr_summary()}"
                )
            self._buf.extend(chunk)

    def close(self, wait_timeout: float = 10.0) -> None:
        try:
            if self._proc.poll() is None:
                if self._proc.stdin is not None:
                    try:
                        self._proc.stdin.write(b'{"op":"quit"}\n')
                        self._proc.stdin.flush()
                        self._proc.stdin.close()
                    except Exception:
                        pass
                try:
                    self._proc.wait(timeout=wait_timeout)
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
            self._stderr_thread.join(timeout=1.0)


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
    display = redact_response(last_val) if isinstance(last_val, dict) else last_val
    raise TimeoutError(f"Timed out after {timeout_seconds:.1f}s (last={display!r})")


def _assert_ok(resp: dict[str, Any], label: str) -> dict[str, Any]:
    if not resp.get("ok"):
        raise RuntimeError(f"{label} failed: {redact_response(resp)}")
    return resp


def _require_ubiquitous_folder(peer: PeerClient, label: str, folder_display: str, wait_seconds: float) -> None:
    try:
        poll_until(
            wait_seconds,
            0.5,
            lambda: _assert_ok(peer.send({"op": "cloudStatus"}), f"{label}.cloudStatus").get("folderIsUbiquitous"),
        )
    except TimeoutError as exc:
        raise GuardrailError(
            f"Folder is not ubiquitous according to macOS iCloud Drive: {folder_display}"
        ) from exc


def _wait_for_remote_run_dir(*, remote: str, remote_run_dir: str, timeout_seconds: float) -> None:
    probe_cmd = (
        f"test -d {shlex.quote(remote_run_dir)} && "
        f"[ -n \"$(ls -A {shlex.quote(remote_run_dir)} 2>/dev/null)\" ]"
    )
    ssh_probe = [
        "ssh",
        "-o", "BatchMode=yes",
        "-o", "ConnectTimeout=15",
        "--",
        remote,
        probe_cmd,
    ]

    def _ready() -> bool:
        try:
            res = subprocess.run(
                ssh_probe,
                check=False,
                timeout=15,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            return res.returncode == 0
        except subprocess.TimeoutExpired:
            return False

    poll_until(timeout_seconds, 1.0, _ready)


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
                if not allow_local_dry_run:
                    _require_ubiquitous_folder(peer_a, "peer_a", str(run_dir), min(10.0, timeout_seconds))

                turned_on = _assert_ok(peer_a.send({"op": "turnOn"}), "peer_a.turnOn")
                recovery_key = turned_on.get("recoveryKey")
                if not recovery_key:
                    raise RuntimeError(f"peer_a.turnOn returned no recoveryKey: {redact_response(turned_on)}")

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
                    expected_files = int(upload_status.get("fileCount") or 1)
                    if evict_resp.get("evictErrors") or evicted_count < expected_files:
                        raise RuntimeError(
                            f"Expected all {expected_files} ubiquitous files to evict cleanly, "
                            f"got: {redact_response(evict_resp)}"
                        )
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
                    raise RuntimeError(f"peer_b.useRecoveryKey failed flow: {redact_response(use_resp)}")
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
                    try:
                        peer_b.close()
                    except Exception:
                        pass
                try:
                    peer_a.close()
                except Exception:
                    pass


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
    validated_remote = validate_remote_target(remote)
    validated_remote_folder = validate_remote_folder(remote_base_folder)

    marker = f"iCloud-TwoHost-{uuid.uuid4().hex[:12]}"
    session_b = uuid.uuid4().hex

    with tempfile.TemporaryDirectory(prefix="pesto-icloud-work-") as work_tmp:
        work_dir = Path(work_tmp)
        with managed_run_folder(validated) as run_dir:
            remote_run_dir = posixpath.join(validated_remote_folder, run_dir.name)
            peer_a = start_local_peer(
                tool_path=tool_path,
                work_dir=work_dir,
                sync_dir=run_dir,
                device_id="icloud-host-a",
                device_name="iCloud Host A",
            )
            peer_b: PeerClient | None = None
            try:
                _require_ubiquitous_folder(peer_a, "peer_a", str(run_dir), min(10.0, timeout_seconds))

                turned_on = _assert_ok(peer_a.send({"op": "turnOn"}), "peer_a.turnOn")
                recovery_key = turned_on.get("recoveryKey")
                if not recovery_key:
                    raise RuntimeError(f"peer_a.turnOn returned no recoveryKey: {redact_response(turned_on)}")

                _assert_ok(peer_a.send({"op": "copy", "text": marker}), "peer_a.copy")
                poll_until(
                    timeout_seconds,
                    1.0,
                    lambda: (
                        _assert_ok(peer_a.send({"op": "syncNow"}), "peer_a.syncNow"),
                        _assert_ok(peer_a.send({"op": "cloudStatus"}), "peer_a.cloudStatus").get("allUploaded"),
                    )[1],
                )

                _wait_for_remote_run_dir(
                    remote=validated_remote,
                    remote_run_dir=remote_run_dir,
                    timeout_seconds=timeout_seconds,
                )

                ssh_argv = build_remote_ssh_command(
                    remote=validated_remote,
                    remote_tool=remote_tool,
                    remote_run_dir=remote_run_dir,
                    session=session_b,
                    device_id="icloud-host-b",
                    device_name="iCloud Host B",
                )
                peer_b = PeerClient(ssh_argv)
                _require_ubiquitous_folder(peer_b, "peer_b", remote_run_dir, min(10.0, timeout_seconds))

                _assert_ok(peer_b.send({"op": "turnOn"}), "peer_b.turnOn")
                use_resp = _assert_ok(
                    peer_b.send({"op": "useRecoveryKey", "key": recovery_key}),
                    "peer_b.useRecoveryKey",
                )
                if (use_resp.get("flow") or "").startswith("failed:"):
                    raise RuntimeError(f"peer_b.useRecoveryKey failed flow: {redact_response(use_resp)}")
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
                    "remote": validated_remote,
                    "marker": marker,
                    "delivered": True,
                    "deletion_propagated": True,
                }
            finally:
                if peer_b is not None:
                    try:
                        peer_b.close()
                    except Exception:
                        pass
                try:
                    peer_a.close()
                except Exception:
                    pass
                cleanup_cmd = [
                    "ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10",
                    "--", validated_remote, f"rm -rf {shlex.quote(f'/tmp/pesto-icloud-peer-{session_b}')}",
                ]
                try:
                    subprocess.run(
                        cleanup_cmd,
                        check=False,
                        timeout=30,
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                    )
                except subprocess.TimeoutExpired:
                    print(
                        f"warning: timed out cleaning up remote temp dir on {validated_remote}",
                        file=sys.stderr,
                    )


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

    terminated_signal: list[int] = []

    def _handle_signal(signum: int, _frame: Any) -> None:
        if not terminated_signal:
            terminated_signal.append(signum)
            signal.signal(signal.SIGTERM, signal.SIG_IGN)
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
    except KeyboardInterrupt:
        sig = terminated_signal[0] if terminated_signal else signal.SIGINT
        print(f"INTERRUPTED (signal {sig})", file=sys.stderr)
        return 128 + int(sig)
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
