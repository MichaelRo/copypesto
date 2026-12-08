# 0110. Rename Mark to Color and remove the Mark style setting

Status: Accepted (amends ADR 0089, ADR 0095, and ADR 0103)

## Context

`ClipMark` only assigns one of ten colors to a clip, while the Privacy submenu uses "Mark as Sensitive" / "Mark as Not Sensitive". Calling the color action "Mark" created unnecessary terminology overlap and required a separate "Mark style" (`Tab`, `Tint`, `Both`) setting in Appearance.

## Decision

- User-facing copy renames **Mark** → **Color** (`Color`, `Remove Color`, `Change Color`, Smart Collection fields `Color` / `Colored`, VoiceOver `colored <color>`), while on-disk, sync, and backup identifiers (`ItemMetadata.mark`, `SyncCuration.mark`, `PredicateRule.Field.mark`) remain unchanged so existing libraries and sync folders need no migration.
- `Setting.markStyle` and its Appearance picker are removed; cards always use the `Both` presentation (`MarkStyle.decide(choice: .both, ...)`): top edge tab, subtle wash on text-like cards, and shape dot under Differentiate Without Color.

## Consequences

- Removes terminology overlap with "Mark as Sensitive" and simplifies Appearance settings on macOS and iOS.
- Existing libraries, sync logs, and backups keep working without migration because stored `mark` keys are unchanged.

## Docs affected
- `README.md`, `docs/guide/using-pesto.md`, `docs/guide/iphone-and-ipad.md`, `docs/feature-reference.md`, `docs/design/ios-library.md`, `docs/retired-terms.txt`
