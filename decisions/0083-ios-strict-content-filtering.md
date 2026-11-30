# 0083. Strict content filtering on iPhone and iPad

Status: Accepted. Supersedes ADR 0082 for iPhone and iPad. The picture admission policy on Mac continues to follow ADR 0082.

## Context

Picture screening at capture and filtering in the library are separate decisions. The iOS Settings UI can express both
through one choice while retaining the previous display preference.

## Decision

- Show, Blur and Hide govern display. Strict requires positive on-device screening for new pictures and GIFs, including
  bounded frame checks, and hides items already flagged. Strict leaves existing history in place.
- New local Link clips, imports and edits are refused if the local URL detector flags the address. The detector uses the URL
  without opening the destination. Unknown links can still be stored. Existing link-preview controls still apply.
- Incoming flagged links are ignored before deduplication, edits and tombstone changes. The receiving journal can advance
  without emitting a deletion. Backup restore retains its previous link and picture behavior.
- The previous Skip Sensitive Media preference selects Strict on iOS and preserves the stored display preference.
  Choosing Show, Blur or Hide leaves Strict. Secret masking remains independent.

## Consequences

Strict screening can delay picture admission and skips pictures when the on-device model is unavailable. URLs whose
addresses lack a local signal may be stored. Other devices can keep clips that this device skips.

## Docs affected

- README.md
- docs/guide/settings.md
- docs/guide/privacy-and-security.md
