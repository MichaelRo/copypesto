#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Local file-backed server for Pesto hand checks.
Saves every click, multiline note, general note, and attachment atomically to disk.
State lives outside the git repo in ~/.local/share/pesto-handchecks by default
(override with HANDCHECKS_DATA_DIR).
"""
from __future__ import annotations

import base64
import binascii
import datetime as dt
import json
import mimetypes
import os
import re
import tempfile
import threading
import urllib.parse
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
HTML_PATH = SCRIPT_DIR / "index.html"
DATA_DIR = Path(
    os.environ.get("HANDCHECKS_DATA_DIR", str(Path.home() / ".local" / "share" / "pesto-handchecks"))
).expanduser().resolve()
STATE_PATH = DATA_DIR / "state.json"
RESULTS_MD_PATH = DATA_DIR / "results.md"
ATTACH_DIR = DATA_DIR / "attachments"
TRASH_DIR = ATTACH_DIR / ".trash"


def _resolve_brand_icon() -> Path:
    override = os.environ.get("HANDCHECKS_ICON")
    if override:
        return Path(override).expanduser()
    candidates = [
        SCRIPT_DIR.parent.parent / "Sources" / "Resources" / "Assets.xcassets" / "AppIcon.appiconset" / "icon_128x128@2x.png",
        SCRIPT_DIR.parent.parent.parent / "copypesto-website" / "public" / "icons" / "basil.png",
    ]
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    return candidates[-1]


BRAND_ICON_PATH = _resolve_brand_icon()
HOST = "127.0.0.1"
PORT = int(os.environ.get("HANDCHECKS_PORT", "8787"))

MAX_BODY_BYTES = 50 * 1024 * 1024
MAX_UPLOAD_BYTES = 25 * 1024 * 1024
VALID_STATUSES = {"todo", "pass", "issue", "fail", "skip"}
VALID_NOTE_TAGS = {"Issue", "Polish", "Idea", "Question"}
SAFE_IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".avif"}
SAFE_ID_RE = re.compile(r"[^a-zA-Z0-9._-]+")
ALLOWED_HOSTS = {f"127.0.0.1:{PORT}", f"localhost:{PORT}"}
ALLOWED_ORIGINS = {f"http://127.0.0.1:{PORT}", f"http://localhost:{PORT}"}

LOCK = threading.Lock()
CACHED_META: dict | None = None


class StateCorruptError(RuntimeError):
    """Raised when state.json cannot be parsed safely."""


def sanitize_segment(name: str, fallback: str = "") -> str:
    base = Path(str(name)).name.strip()
    cleaned = SAFE_ID_RE.sub("-", base).strip(".-")
    return cleaned[:120] or fallback


def default_state() -> dict:
    return {
        "version": 2,
        "activeBatch": "b1",
        "items": {},
        "generalNotes": [],
        "updatedAt": None,
    }


def load_state() -> dict:
    if not STATE_PATH.exists():
        return default_state()
    try:
        raw = STATE_PATH.read_text(encoding="utf-8")
        data = json.loads(raw)
        if not isinstance(data, dict):
            raise ValueError("state.json root must be an object")
        data.setdefault("version", 2)
        data.setdefault("activeBatch", "b1")
        if not isinstance(data.get("items"), dict):
            raise ValueError("state.json items must be an object")
        if "generalNotes" not in data or not isinstance(data.get("generalNotes"), list):
            data["generalNotes"] = []
        return data
    except Exception as exc:
        raise StateCorruptError(f"state.json is unreadable: {exc}") from exc


def ensure_private_dir(path: Path) -> None:
    path.mkdir(parents=True, exist_ok=True, mode=0o700)
    try:
        os.chmod(path, 0o700)
    except OSError:
        pass


def atomic_write(path: Path, content: str) -> None:
    ensure_private_dir(path.parent)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", suffix=".tmp", dir=str(path.parent))
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(content)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def status_tag(status: str) -> str:
    return {
        "pass": "[x] PASS",
        "issue": "[~] ISSUE",
        "fail": "[ ] FAIL",
        "skip": "[-] SKIP",
    }.get(status, "[ ] TODO")


def coerce_text(value: object) -> str:
    if value is None:
        return ""
    if not isinstance(value, str):
        raise ValueError("note/text must be a string")
    return value


def render_results_md(state: dict, meta: dict | None = None) -> str:
    active_meta = meta or CACHED_META
    items = state.get("items", {})
    general_notes = state.get("generalNotes", [])

    pass_c = issue_c = fail_c = skip_c = 0
    if active_meta and active_meta.get("checks"):
        total_c = len(active_meta["checks"])
        for c in active_meta["checks"]:
            st = items.get(c["id"], {}).get("status", "todo")
            if st == "pass":
                pass_c += 1
            elif st == "issue":
                issue_c += 1
            elif st == "fail":
                fail_c += 1
            elif st == "skip":
                skip_c += 1
        todo_c = max(0, total_c - pass_c - issue_c - fail_c - skip_c)
        summary = f"{pass_c} pass · {issue_c} issue · {fail_c} fail · {skip_c} skip · {todo_c} left"
    else:
        for st_obj in items.values():
            st = st_obj.get("status", "todo") if isinstance(st_obj, dict) else "todo"
            if st == "pass":
                pass_c += 1
            elif st == "issue":
                issue_c += 1
            elif st == "fail":
                fail_c += 1
            elif st == "skip":
                skip_c += 1
        summary = f"{pass_c} pass · {issue_c} issue · {fail_c} fail · {skip_c} skip"

    lines = ["# Pesto Hand-Check Results", "", f"**Summary:** {summary}"]
    updated = state.get("updatedAt") or ""
    if updated:
        lines.append(f"_Last saved: {updated}_")
    lines.append("")

    def format_attachments(atts: list[dict]) -> list[str]:
        out = []
        for att in atts:
            rel = att.get("path", "")
            name = att.get("name", rel)
            full = DATA_DIR / rel if rel else None
            if full:
                out.append(f"  - Attachment: [{name}](file://{urllib.parse.quote(str(full))}) (`{rel}`)")
        return out

    def format_entry(cid: str, title: str, src: str, prio: str = "") -> list[str]:
        st = items.get(cid, {})
        status = st.get("status", "todo")
        note = coerce_text(st.get("note", "")).strip()
        atts = st.get("attachments") or []
        prio_str = f" [{prio.upper()}]" if prio in ("high", "med") else ""
        src_str = f" ({src})" if src else ""
        out = [f"- {status_tag(status)} `{cid}`{prio_str}: {title}{src_str}"]
        if note:
            for ln in note.splitlines():
                out.append(f"  > {ln}")
        out.extend(format_attachments(atts))
        return out

    if active_meta and active_meta.get("batches") and active_meta.get("checks"):
        for b in active_meta["batches"]:
            b_checks = [
                c for c in active_meta["checks"]
                if c.get("batch") == b.get("id") and (
                    items.get(c["id"], {}).get("status", "todo") != "todo"
                    or coerce_text(items.get(c["id"], {}).get("note", "")).strip()
                    or (items.get(c["id"], {}).get("attachments") or [])
                )
            ]
            if not b_checks:
                continue
            lines.append(f"## {b['label']}")
            for c in b_checks:
                lines.extend(
                    format_entry(
                        c["id"],
                        c["title"],
                        ", ".join(c.get("sources", [])),
                        str(c.get("prio", "")),
                    )
                )
            lines.append("")
    else:
        for cid, st in sorted(items.items()):
            if not isinstance(st, dict):
                continue
            status = st.get("status", "todo")
            note = coerce_text(st.get("note", "")).strip()
            atts = st.get("attachments") or []
            if status == "todo" and not note and not atts:
                continue
            lines.extend(format_entry(cid, cid, ""))
        lines.append("")

    if general_notes:
        lines.append("## General Notes")
        for n in general_notes:
            tag = n.get("tag") or "Note"
            created = str(n.get("createdAt") or "").replace("T", " ")[:16]
            text = coerce_text(n.get("text", "")).strip()
            atts = n.get("attachments") or []
            nid = n.get("id") or ""
            id_part = f" `{nid}`" if nid else ""
            lines.append(f"- **[{tag}]**{id_part}" + (f" _{created}_" if created else ""))
            if text:
                for ln in text.splitlines():
                    lines.append(f"  > {ln}")
            lines.extend(format_attachments(atts))
        lines.append("")

    return "\n".join(lines).strip() + "\n"


def save_state(state: dict, meta: dict | None = None) -> dict:
    state["version"] = 2
    state["updatedAt"] = dt.datetime.now().isoformat(timespec="seconds")
    atomic_write(STATE_PATH, json.dumps(state, indent=2, ensure_ascii=False) + "\n")
    atomic_write(RESULTS_MD_PATH, render_results_md(state, meta))
    return state


def store_upload(folder_name: str, orig_name: str, content_type: str, data_url: str) -> dict:
    b64 = data_url.split(",", 1)[1] if "," in data_url else data_url
    try:
        raw = base64.b64decode(b64, validate=True)
    except (binascii.Error, ValueError) as exc:
        raise ValueError("Invalid base64 upload data") from exc
    if len(raw) > MAX_UPLOAD_BYTES:
        raise ValueError(f"File exceeds {MAX_UPLOAD_BYTES // (1024 * 1024)} MB limit")
    stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S-%f")[:-3]
    uniq = uuid.uuid4().hex[:6]
    safe_name = sanitize_segment(orig_name, "attachment")
    stored_name = f"{stamp}-{uniq}-{safe_name}"
    dest_dir = ATTACH_DIR / folder_name
    ensure_private_dir(dest_dir)
    dest = dest_dir / stored_name
    fd = os.open(str(dest), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(raw)
            f.flush()
            os.fsync(f.fileno())
    except Exception:
        try:
            dest.unlink()
        except OSError:
            pass
        raise
    rel_path = f"attachments/{folder_name}/{stored_name}"
    return {
        "id": stored_name,
        "name": Path(orig_name).name or safe_name,
        "type": content_type,
        "size": len(raw),
        "path": rel_path,
        "url": "/" + urllib.parse.quote(rel_path),
        "addedAt": dt.datetime.now().isoformat(timespec="seconds"),
    }


def trash_attachment(prefix: str, att: dict) -> None:
    rel = str(att.get("path") or "")
    if not rel:
        return
    root = ATTACH_DIR.resolve()
    trash_root = TRASH_DIR.resolve()
    src = (DATA_DIR / rel).resolve()
    if src.is_relative_to(root) and not src.is_relative_to(trash_root) and src.is_file():
        ensure_private_dir(TRASH_DIR)
        dest = TRASH_DIR / f"{prefix}-{src.name}"
        if dest.exists():
            dest = TRASH_DIR / f"{prefix}-{uuid.uuid4().hex[:6]}-{src.name}"
        os.replace(src, dest)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, format: str, *args) -> None:
        return

    def _add_security_headers(self, *, csp: str | None = None) -> None:
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("X-Frame-Options", "DENY")
        if csp:
            self.send_header("Content-Security-Policy", csp)

    def _check_host(self) -> bool:
        host = (self.headers.get("Host") or "").strip().lower()
        return host in ALLOWED_HOSTS

    def _check_origin(self) -> bool:
        fetch_site = (self.headers.get("Sec-Fetch-Site") or "").strip().lower()
        if fetch_site and fetch_site not in ("same-origin", "none"):
            return False
        origin = (self.headers.get("Origin") or "").strip().lower()
        if not origin:
            return True  # non-browser local CLI tools
        return origin in ALLOWED_ORIGINS

    def _send_json(self, code: int, payload: dict) -> None:
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self._add_security_headers(csp="default-src 'none'")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _read_json(self) -> dict:
        raw_len = self.headers.get("Content-Length", "0")
        try:
            length = int(raw_len)
        except ValueError as exc:
            raise ValueError("Invalid Content-Length") from exc
        if length < 0:
            raise ValueError("Negative Content-Length")
        if length > MAX_BODY_BYTES:
            raise OverflowError(f"Request body exceeds {MAX_BODY_BYTES // (1024 * 1024)} MB limit")
        raw = self.rfile.read(length) if length > 0 else b"{}"
        data = json.loads(raw.decode("utf-8"))
        if not isinstance(data, dict):
            raise ValueError("JSON body must be an object")
        return data

    def _require_id(self, raw_id: object) -> str:
        cleaned = sanitize_segment(raw_id, "")
        if not cleaned:
            raise ValueError("Missing or invalid id")
        return cleaned

    def do_GET(self) -> None:
        if not self._check_host():
            self._send_json(403, {"ok": False, "error": "Forbidden host"})
            return

        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path

        if path.startswith(("/api/", "/attachments/")):
            fetch_site = (self.headers.get("Sec-Fetch-Site") or "").strip().lower()
            if fetch_site and fetch_site not in ("same-origin", "none"):
                self._send_json(403, {"ok": False, "error": "Forbidden cross-site request"})
                return

        if path in ("/", "/index.html"):
            body = HTML_PATH.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self._add_security_headers(
                csp="default-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; script-src 'self' 'unsafe-inline'; frame-ancestors 'none'"
            )
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return

        if path == "/brand-icon.png" and BRAND_ICON_PATH.is_file():
            body = BRAND_ICON_PATH.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "image/png")
            self.send_header("Cache-Control", "private, max-age=86400")
            self._add_security_headers()
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return

        if path == "/api/state":
            try:
                with LOCK:
                    state = load_state()
                self._send_json(200, {
                    "ok": True,
                    "state": state,
                    "statePath": str(STATE_PATH),
                    "resultsPath": str(RESULTS_MD_PATH),
                    "attachDir": str(ATTACH_DIR),
                })
            except StateCorruptError as exc:
                self._send_json(500, {"ok": False, "error": str(exc), "corrupt": True})
            return

        if path.startswith("/attachments/"):
            rel = urllib.parse.unquote(path[len("/attachments/"):])
            if "\x00" in rel:
                self._send_json(404, {"ok": False, "error": "Attachment not found"})
                return
            root = ATTACH_DIR.resolve()
            trash_root = TRASH_DIR.resolve()
            try:
                target = (ATTACH_DIR / rel).resolve()
            except ValueError:
                self._send_json(404, {"ok": False, "error": "Attachment not found"})
                return
            if not target.is_relative_to(root) or target.is_relative_to(trash_root) or not target.is_file():
                self._send_json(404, {"ok": False, "error": "Attachment not found"})
                return
            ext = target.suffix.lower()
            mime, _ = mimetypes.guess_type(str(target))
            data = target.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", mime or "application/octet-stream")
            self.send_header("Cache-Control", "private, max-age=3600")
            self._add_security_headers(csp="default-src 'none'; sandbox")
            if ext not in SAFE_IMAGE_EXTS:
                safe_disp = sanitize_segment(target.name, "download")
                self.send_header("Content-Disposition", f'attachment; filename="{safe_disp}"')
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return

        self._send_json(404, {"ok": False, "error": "Not found"})

    def do_POST(self) -> None:
        global CACHED_META
        if not self._check_host() or not self._check_origin():
            self._send_json(403, {"ok": False, "error": "Forbidden host or origin"})
            return

        try:
            body = self._read_json()
        except OverflowError as exc:
            self._send_json(413, {"ok": False, "error": str(exc)})
            return
        except Exception as exc:
            self._send_json(400, {"ok": False, "error": f"Invalid JSON: {exc}"})
            return

        meta = body.get("meta")
        if isinstance(meta, dict) and meta.get("batches") and meta.get("checks"):
            with LOCK:
                CACHED_META = meta

        try:
            if self.path == "/api/meta":
                self._send_json(200, {"ok": True})
                return

            if self.path == "/api/item":
                item_id = self._require_id(body.get("id"))
                patch = body.get("patch") or {}
                if not isinstance(patch, dict):
                    raise ValueError("patch must be an object")
                client_rev = body.get("rev")
                with LOCK:
                    state = load_state()
                    cur = state["items"].get(item_id, {"status": "todo", "note": "", "attachments": []})
                    cur.setdefault("attachments", [])
                    if isinstance(client_rev, int) and isinstance(cur.get("rev"), int) and client_rev < cur["rev"]:
                        self._send_json(200, {"ok": True, "ignoredStale": True, "updatedAt": state.get("updatedAt"), "item": cur})
                        return
                    if "status" in patch:
                        st_val = str(patch["status"])
                        if st_val not in VALID_STATUSES:
                            raise ValueError(f"Invalid status: {st_val}")
                        cur["status"] = st_val
                    if "note" in patch:
                        cur["note"] = coerce_text(patch["note"])
                    if isinstance(client_rev, int):
                        cur["rev"] = client_rev
                    if "activeBatch" in body and isinstance(body["activeBatch"], str):
                        state["activeBatch"] = body["activeBatch"]
                    state["items"][item_id] = cur
                    state = save_state(state, meta)
                self._send_json(200, {"ok": True, "updatedAt": state["updatedAt"], "item": cur})
                return

            if self.path == "/api/upload":
                item_id = self._require_id(body.get("id"))
                orig_name = str(body.get("name") or "attachment.bin")
                content_type = str(body.get("type") or mimetypes.guess_type(orig_name)[0] or "application/octet-stream")
                data_url = str(body.get("dataUrl") or "")
                att_record = store_upload(item_id, orig_name, content_type, data_url)
                with LOCK:
                    state = load_state()
                    cur = state["items"].get(item_id, {"status": "todo", "note": "", "attachments": []})
                    cur.setdefault("attachments", []).append(att_record)
                    state["items"][item_id] = cur
                    state = save_state(state, meta)
                self._send_json(200, {"ok": True, "updatedAt": state["updatedAt"], "attachment": att_record, "item": cur})
                return

            if self.path == "/api/attachment/delete":
                item_id = self._require_id(body.get("id"))
                att_id = str(body.get("attId") or "")
                if not att_id:
                    raise ValueError("Missing attId")
                with LOCK:
                    state = load_state()
                    cur = state["items"].get(item_id, {"status": "todo", "note": "", "attachments": []})
                    kept = []
                    for att in cur.get("attachments", []):
                        if att.get("id") == att_id:
                            trash_attachment(item_id, att)
                        else:
                            kept.append(att)
                    cur["attachments"] = kept
                    state["items"][item_id] = cur
                    state = save_state(state, meta)
                self._send_json(200, {"ok": True, "updatedAt": state["updatedAt"], "item": cur})
                return

            if self.path == "/api/notes/create":
                tag = str(body.get("tag") or "Issue")
                if tag not in VALID_NOTE_TAGS:
                    tag = "Issue"
                note = {
                    "id": "note-" + uuid.uuid4().hex[:10],
                    "tag": tag,
                    "text": coerce_text(body.get("text", "")),
                    "attachments": [],
                    "createdAt": dt.datetime.now().isoformat(timespec="seconds"),
                    "rev": 1,
                }
                with LOCK:
                    state = load_state()
                    state.setdefault("generalNotes", []).insert(0, note)
                    state = save_state(state, meta)
                self._send_json(200, {"ok": True, "updatedAt": state["updatedAt"], "note": note})
                return

            if self.path == "/api/notes/update":
                note_id = self._require_id(body.get("id"))
                patch = body.get("patch") or {}
                if not isinstance(patch, dict):
                    raise ValueError("patch must be an object")
                client_rev = body.get("rev")
                with LOCK:
                    state = load_state()
                    target_note = next((n for n in state.setdefault("generalNotes", []) if n.get("id") == note_id), None)
                    if target_note is None:
                        self._send_json(404, {"ok": False, "error": "Note not found"})
                        return
                    if isinstance(client_rev, int) and isinstance(target_note.get("rev"), int) and client_rev < target_note["rev"]:
                        self._send_json(200, {"ok": True, "ignoredStale": True, "updatedAt": state.get("updatedAt"), "note": target_note})
                        return
                    if "text" in patch:
                        target_note["text"] = coerce_text(patch["text"])
                    if "tag" in patch:
                        tag = str(patch["tag"])
                        if tag in VALID_NOTE_TAGS:
                            target_note["tag"] = tag
                    if isinstance(client_rev, int):
                        target_note["rev"] = client_rev
                    state = save_state(state, meta)
                self._send_json(200, {"ok": True, "updatedAt": state["updatedAt"], "note": target_note})
                return

            if self.path == "/api/notes/upload":
                note_id = self._require_id(body.get("id"))
                orig_name = str(body.get("name") or "attachment.bin")
                content_type = str(body.get("type") or mimetypes.guess_type(orig_name)[0] or "application/octet-stream")
                data_url = str(body.get("dataUrl") or "")
                with LOCK:
                    state = load_state()
                    target_note = next((n for n in state.setdefault("generalNotes", []) if n.get("id") == note_id), None)
                    if target_note is None:
                        self._send_json(404, {"ok": False, "error": "Note not found"})
                        return
                    att_record = store_upload(note_id, orig_name, content_type, data_url)
                    target_note.setdefault("attachments", []).append(att_record)
                    state = save_state(state, meta)
                self._send_json(200, {"ok": True, "updatedAt": state["updatedAt"], "attachment": att_record, "note": target_note})
                return

            if self.path == "/api/notes/attachment/delete":
                note_id = self._require_id(body.get("id"))
                att_id = str(body.get("attId") or "")
                if not att_id:
                    raise ValueError("Missing attId")
                with LOCK:
                    state = load_state()
                    target_note = next((n for n in state.setdefault("generalNotes", []) if n.get("id") == note_id), None)
                    if target_note is None:
                        self._send_json(404, {"ok": False, "error": "Note not found"})
                        return
                    kept = []
                    for att in target_note.get("attachments", []):
                        if att.get("id") == att_id:
                            trash_attachment(note_id, att)
                        else:
                            kept.append(att)
                    target_note["attachments"] = kept
                    state = save_state(state, meta)
                self._send_json(200, {"ok": True, "updatedAt": state["updatedAt"], "note": target_note})
                return

            if self.path == "/api/notes/delete":
                note_id = self._require_id(body.get("id"))
                with LOCK:
                    state = load_state()
                    kept = []
                    found = False
                    for n in state.setdefault("generalNotes", []):
                        if n.get("id") == note_id:
                            found = True
                            for att in n.get("attachments", []):
                                trash_attachment(note_id, att)
                        else:
                            kept.append(n)
                    if not found:
                        self._send_json(404, {"ok": False, "error": "Note not found"})
                        return
                    state["generalNotes"] = kept
                    state = save_state(state, meta)
                self._send_json(200, {"ok": True, "updatedAt": state["updatedAt"]})
                return

            if self.path == "/api/batch":
                active_batch = str(body.get("activeBatch") or "b1")
                with LOCK:
                    state = load_state()
                    state["activeBatch"] = active_batch
                    state = save_state(state, meta)
                self._send_json(200, {"ok": True, "updatedAt": state["updatedAt"]})
                return

            if self.path == "/api/reset":
                with LOCK:
                    if STATE_PATH.exists():
                        ensure_private_dir(DATA_DIR)
                        stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S-%f")[:-3]
                        uniq = uuid.uuid4().hex[:6]
                        backup = DATA_DIR / f"state-backup-{stamp}-{uniq}.json"
                        fd = os.open(str(backup), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
                        with os.fdopen(fd, "wb") as f:
                            f.write(STATE_PATH.read_bytes())
                            f.flush()
                            os.fsync(f.fileno())
                    state = save_state(default_state(), meta)
                self._send_json(200, {"ok": True, "updatedAt": state["updatedAt"], "state": state})
                return

            self._send_json(404, {"ok": False, "error": "Not found"})
        except StateCorruptError as exc:
            self._send_json(500, {"ok": False, "error": str(exc), "corrupt": True})
        except ValueError as exc:
            self._send_json(400, {"ok": False, "error": str(exc)})
        except Exception as exc:
            self._send_json(500, {"ok": False, "error": str(exc)})


def create_server(host: str = HOST, port: int = PORT) -> ThreadingHTTPServer:
    global ALLOWED_HOSTS, ALLOWED_ORIGINS
    ensure_private_dir(DATA_DIR)
    ensure_private_dir(ATTACH_DIR)
    server = ThreadingHTTPServer((host, port), Handler)
    actual_port = server.server_address[1]
    ALLOWED_HOSTS = {f"127.0.0.1:{actual_port}", f"localhost:{actual_port}"}
    ALLOWED_ORIGINS = {f"http://127.0.0.1:{actual_port}", f"http://localhost:{actual_port}"}
    return server


def main() -> None:
    server = create_server(HOST, PORT)
    actual_port = server.server_address[1]
    print(f"Pesto Hand Checks running at http://{HOST}:{actual_port}", flush=True)
    print(f"State file: {STATE_PATH}", flush=True)
    print(f"Attachments: {ATTACH_DIR}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
