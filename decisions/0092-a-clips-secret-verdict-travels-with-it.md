# 0092. A clip's secret verdict travels with it

Status: Accepted (owner, 2026-12-03). Amends 0018 and 0090.

## Context
- ADR 0018 says a synced secret stays masked on the other Mac. It did not: the item record carried no sensitivity
  category, and the receiver judged the text again with its own scan. A scan finds a key or a card again, but it cannot
  find a person's choice (Treat as Secret, ADR 0090), and it can disagree with the sender about a picture's recognized
  text. With "Also sync clips with secrets" on, a clip the person hid arrived in the clear.
- A backup already keeps the category (ADR 0010); sync was the gap.
- The owner asked whether "learn from your choices" should be shared across devices, backed up or synced, and what
  other configuration should travel.

## Decision
- **The record carries the verdict**: `SyncCuration.sensitivity`, the category's raw value, optional. It is written when
  the clip has a category and secrets sync. A `credential` is never written (such a clip never syncs, ADR 0018, and the
  writer does not name it either). Nothing but the category travels: the mask is built on the receiver, never sent.
- **The receiver only adds.** It keeps its own scan's category when it found one. Otherwise it adopts the carried one,
  and a value it does not know (a later version's category, or `credential`) is read as `markedSecret`, the safe side.
  It stores the mask sealed as any hidden clip is (ADR 0003), drops the clip's search vector and signature, and keeps
  no recognized text for a picture (ADR 0034). A record that lacks the category, or an older one, never shows a clip
  that is hidden here: only the person's own Not a Secret, behind authentication, does.
- **The person's Not a Secret on this device outlasts a later record that still says hidden** (owner decision, review of
  the stack). It is kept on the clip, sealed and local (`ItemMetadata.shownByChoice`, never synced or backed up), and
  Treat as Secret clears it. It holds only for the categories that choice may relax (`canBeShownByChoice`: a secret
  the person hid, a password, an API key found by the heuristics); a card number, a JWT or a key found by its shape is
  adopted whatever was chosen. Without this, an edit on another device hid the clip again after every change.
- **A received verdict teaches nothing.** It adds no learned rule (ADR 0090, `LearnedRuleTeachersTests`).
- **No fingerprint change**: `sensitivityRaw` is already part of the sync fingerprint, so a clip with no category
  republishes nothing, and Treat as Secret or Not a Secret is itself a change that sends.
- **A build older than this one** (1.9.0) ignores the new field: it keeps scanning for itself, so a clip the person hid
  reaches such a Mac unmasked. Updating every Mac closes it; Sparkle never installs an older build.

### What else may travel between devices (owner question, security review)
- **Learned text rules (Always hidden, Never hidden) never travel and are never in a backup.** A rule is the keyed
  content hash under each install's own history key. A hash that is portable between devices would let anyone who can
  read the sync folder test guesses against it, and short secrets (a PIN, a password) fall to that. Each device learns
  from its own person's choices; the synced verdict above is what carries one clip's choice.
- **Rules that show (Show this site, Never hidden) never travel**: a rule that loosens must be a choice made on the
  device it applies to.
- **A rule that hides a site may travel later**, through a settings channel that does not exist yet. It is a host name,
  and it only covers more.
- **The rule for any future settings sync: a setting may arrive from another device only if it tightens privacy** (a
  union of hidden sites, a stricter filter mode, a shorter re-authentication window turned on). One that loosens
  (a looser filter mode, "Also sync clips with secrets", History Lock off, a longer window) is never applied from
  another device. Settings sync itself is not built here; it is on the backlog.

## Consequences
- A hidden clip is hidden on every device that has the key to the folder, from the first arrival.
- A secret a Mac's own scan would not find (a person's choice, a picture's text read differently) keeps its mask, so
  two devices can hold different masks for the same text; the stricter, once adopted, stays.
- iOS applies records through the same Core code, so the iPhone and iPad behave as the Mac does.
- A device that adopts a category at an update drops any recognized text it held for the clip.

## Docs affected
- `decisions/README.md`; `docs/guide/privacy-and-security.md`; `docs/guide/faq.md`; `docs/guide/settings.md`;
  `docs/feature-reference.md`; `Sources/Core/Sync/CLAUDE.md`.
