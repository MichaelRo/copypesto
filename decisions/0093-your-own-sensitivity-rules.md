# 0093. A person's own sensitivity rules: see a learned rule, cover anything, cover an app

Status: Accepted (owner, 2026-12-03). Amends 0090 and 0092; keeps 0003 and 0028 whole.

## Context
- A learned text rule (ADR 0090) listed only "A copied text" with the app and the date. A person could not tell which
  of their choices it was, and forgetting by guess is the wrong default for a rule that hides something.
- Mark as Sensitive set the content filter's flag. In Show mode a flagged clip is drawn in the clear, so a person who
  marked a clip by hand still saw it uncovered, and on iOS the mark was offered only for pictures and links.
- A person who wants everything from one app covered (a chat client, a banking app) had no way to say so: the Mac's
  exclusion rules (ADR 0004) drop the copy, which is a different and stronger thing.
- A password is a text, and the secret scan already hides most of them. Whether Pesto should have a Password type came
  up in the same review.
- The covered card on iOS drew the source app's tile and name under the privacy cover, against ADR 0028.

## Decision
- **Show on a learned text rule.** Settings → Privacy → Learned from your choices (Mac, and iPhone and iPad) puts a
  Show button on each text rule. It asks for Touch ID or the password through `AuthenticationGrace` (one window, ADR
  0003; no second timer), then looks the rule's keyed content hash up in the live history and shows up to 500
  characters of that clip's text until Hide or leaving the pane (on the Mac also the History Lock). Show in History opens the shelf (Mac)
  or the clip (iOS) on that clip. When no clip holds the hash it says "Not in your history now." A clip in a
  collection locked on this device is treated as not there (ADR 0081). `LearnedRulePeek` (Core/Security) is the one
  gate: it never calls the lookup before authentication succeeds, and the lookup is `StorageService.learnedRuleClip`.
  **The text is never stored in the rule and never logged**: the file holds the hash only, so Clear History still means
  "gone", and `LearnedRulePeekTests` decrypts the sealed file and finds no clip text in it.
- **Mark as Sensitive is offered on every clip type**, on the Mac and on iOS, in Privacy ▸ (`CardMenuModel`, ADR 0097).
  A mark by the person is `ItemMetadata.alwaysCovered`, sealed with the other metadata: no schema change and no
  plaintext column. `ClipboardItem.isCoveredByContentFilter(in:)` is the one question every cover asks: the clip is
  flagged and either the mode covers or the person did. In Show mode a clip the filter flagged but the person did not
  mark stays uncovered, and its menu offers Mark as Sensitive to cover it. Mark as Not Sensitive lifts the flag and the
  mark together, and Undo takes both back. Text edits keep the mark.
- **Sync and backup.** The mark is local to the device: it is not in the sync record, the sync fingerprint or a backup,
  so no record format changes. A record may cover a clip here (the carried `isNSFW`), and applying a record never
  uncovers a clip the person covered on this device (tighten-only, ADR 0092). The other device sees the flag, not
  "marked by the person", and its own filter mode decides how it draws it.
- **Cover an app.** A new hide-only rule, `coverApp(bundleID)`, taught only by the menu command **Always Cover Clips from
  *App*** (Privacy ▸, Mac and iOS, where the source app is known and the copy did not come from another device) and by
  Add Rule in Settings. Never inferred. A new local copy from that app is stored flagged Sensitive and covered in every
  filter mode, as the person's own mark is (the Sensitive tier of ADR 0003: a blur, Show without Touch ID). It runs
  after admission, so it never drops a copy under Strict, Hide or any other mode, and it does not touch
  `ExclusionRules`. The command also covers the clip it was chosen on; both are one Undo step. A copy that arrives with a
  verdict of its own (sync, a restore) is not a new copy from the app. A covered clip stays out of the last-item file.
  The rule lives in `learned-sensitivity.sealed` with the others: per device, sealed, never synced, never backed up, and
  it holds a bundle ID and the app's name. While "Learn from my choices" is off it is neither taught nor applied.
- **Settings.** The list shows an app by its name ("Always covered"), and Add Rule adds a site (a host) or an app (picked
  from the apps running now on the Mac, from the apps this device has seen on iOS, or typed as a bundle ID). Forget
  removes any rule. `LearnedRuleTeachersTests` allows exactly the new teachers: `LearnedRuleStore` (the Add Rule sheets)
  and the menu command through `ClipEditor`, and fails on any other file that builds a cover-app rule.
- **No Password type.** A password is text. Treat as Secret covers it (and a password manager's copy is already hidden),
  and a Password kind would push Pesto toward being a password manager, which it is not: it would promise storage,
  generation and autofill behaviours it does not have. `docs/guide/privacy-and-security.md` says to use Treat as Secret.
- **The iOS privacy cover draws only what `CoverFacts` allows.** `ItemFootLineView(covered:)` draws the age and nothing
  else for a card that is covered and not a masked secret: no app tile or name, no device, no pin or collection mark,
  and no title in the foot line. The person's title keeps its rule from ADR 0094: shown above a blurred Sensitive clip and
  a hidden secret, never under the screen-share cover or Hide Clip Contents.

## Consequences
- A person can see what a "Never hidden" or "Always hidden" rule is about, at the price of one authentication, and only
  while the clip is still in the history.
- A mark means the same thing in Show, Blur and Hide modes. In Hide mode the clip is also out of the grid, as every
  flagged clip is.
- Two devices can differ: a clip a person covered on one Mac is covered on the other only in modes that cover, and a
  clip they covered there is never uncovered by a record from here.
- A build older than this one reads `alwaysCovered` as unknown metadata and draws a marked clip by its filter mode.
- An app rule keyed by bundle ID does not follow an app that changes its ID.

## Docs affected
- `decisions/README.md`; `README.md`; `docs/feature-reference.md`; `docs/guide/privacy-and-security.md`;
  `docs/guide/settings.md`; `AGENTS.md` (security invariants 2 and 4); `Sources/Core/Pasteboard/CLAUDE.md`.
