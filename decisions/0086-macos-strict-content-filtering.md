# 0086. Strict content filtering on Mac

Status: Accepted. Supersedes the Mac settings and admission policy in ADR 0082 and extends the behavior in ADR 0083 to Mac.

## Context

Mac Settings offered a display picker and a separate picture admission switch. The iPhone and iPad filter has one
Strict choice that governs both admission and display.

## Decision

- Show, Blur and Hide control display. Strict uses the existing on-device picture and GIF admission checks, rejects
  locally flagged Link clips on capture, import, edit and incoming sync, and hides previously flagged clips.
- The address check makes no network request. Unknown links remain eligible, and their previews still follow the Link
  Previews setting. A previously saved flagged link cannot start a preview fetch while Strict is enabled.
- The previous Skip Sensitive Media preference selects Strict and its stored display preference stays available.
  Choosing Show, Blur or Hide leaves Strict. Search cannot reveal flagged clips while Strict is enabled.
- Incoming refusals advance sync without peer deletions. Backup restore and secret masking retain their existing behavior.

## Consequences

Existing flagged clips stay in history. Without on-device screening, Strict skips new pictures and GIFs. This device's
decision does not remove a clip from a peer.

## Docs affected

- README.md
- docs/guide/settings.md
- docs/guide/privacy-and-security.md
