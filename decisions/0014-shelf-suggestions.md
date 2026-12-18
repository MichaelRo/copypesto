# 0014. Shelf suggestions offer shortcuts, free idle keys and suggest snippets on device without moving cards, and declined offers back off once

Status: Accepted

## Context
People paste the same clips repeatedly without noticing global shortcut slots (`⌃1`–`⌃9`) or smart snippets, and old
pinned shortcuts can go dormant. Suggestions must stay strictly on-device, never bind keys unasked, never move cards or
steal keyboard focus, and back off cleanly when declined or ignored.

## Decision
All shelf suggestions are governed locally by `ShelfSuggestionPolicy` (and `UsageSuggestionPolicy`, ADR 0012) using
local paste counts. UI copy uses "suggestion" (never "magic" or "smart slot").

1. **Four clip suggestion moments:**
   - **Shortcut offer:** unassigned clip pasted on ≥ 3 distinct days in the last 30 (`habitMinimumDays = 3`) with a free
     `⌃1`–`⌃9` slot. Accepting pins, assigns the slot and offers Undo.
   - **Shortcut reminder:** clip bound to `⌃1`–`⌃9` pasted from the shelf ≥ 5 times in the current run while its global
     shortcut went unused for ≥ 14 days ("Got It" button only; not counted as a decline).
   - **Dormant shortcut release:** pinned shortcut unused for ≥ 60 days (`shortcutLastUsedAt` or arming date). Accepting
     frees the slot while keeping the clip pinned.
   - **Snippet suggestion:** triggered by a near-twin family of ≥ 3 unpinned look-alike clips spanning ≥ 2 days
     (`TemplateInferrer`, ADR 0016; pasted at least once this run); accepting opens the clip/snippet flow pre-filled
     with inferred placeholders.
   - **Sync post-quantum upgrade prompt:** `ShelfSuggestionPolicy.next` also evaluates
     `ShelfSuggestion.syncPostQuantumUpgrade(epoch:)` ahead of clip suggestions (without requiring hotkeys or
     Accessibility) to prompt pre-PQ sync groups to rotate keys (ADR 0018).
2. **Non-intrusive presentation:**
   - Draws inside the bottom `ShelfBannerCapsule` slot (shared with Undo, ADR 0009), never moving cards or toolbar,
     never stealing focus, and never quoting clip text ("this clip").
   - Target card shows a 2 pt accent ring and dashed ghost keycap (`pestoPop`).
   - Respects a 1.5 s dwell time (facts load when dwell finishes so the first open after launch sees fresh counts), a
     3-day post-onboarding quiet window, and a 24-hour minimum interval between offers.
   - Paste counting includes shelf Return, double-click, ⌘1–9, Paste As, ⇧Return and floating window; excludes `⌃1`–`9`
     (tracked via `shortcutLastUsedAt`), Paste All, stacks, URL scheme, AppleScript and quick-paste-last.
3. **Ledger, one-time backoff & wipe paths:**
   - `SuggestionLedger` (capped at 200 entries; prunes deleted clips on load) tracks shows, declines and timestamps.
   - **No Thanks backs off once:** the same kind may return for that clip only after both its paste count doubles from
     the decline count and 30 days pass. A second No Thanks for that kind and clip is final.
   - **Ignored = soft decline:** 3 unanswered shelf shows count as one decline for that kind only (leaving other kinds
     open). Four consecutive declines turn suggestions off with a brief notice.
   - **Wipe & suppression:** Clear History (`.all`), Clear Everything, backup restore and Reset Suggestions wipe the
     ledger and runtime tally (alongside `UsageEvidence`, ADR 0012). History Lock and covered cards suppress active UI
     and cancel dwell timers without clearing the ledger.

## Consequences
- `ClipboardItem.shortcutLastUsedAt: Date?` tracks shortcut activity (carried in encrypted backup metadata).
- Declined offers neither disappear forever on one stray click nor nag continuously.
- Tests: `ShelfSuggestionPolicyTests`, `SuggestionLedgerTests`, `ShelfSuggestionUITests`, `SnippetSuggestionsTests`,
  `SnippetFamilySuggestionUITests`, `UsageSuggestionUITests`.

## Docs affected
`README.md`, `docs/guide/shortcuts.md`, `docs/guide/settings.md`, `docs/guide/using-pesto.md`,
`docs/guide/privacy-and-security.md`.
