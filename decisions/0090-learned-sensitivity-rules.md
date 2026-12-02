# 0090. Pesto learns from a person's sensitivity choices, on this device only

Status: Accepted (owner, 2026-12-02, backlog: adaptive sensitivity filtering, Issues 27 November #10).

## Context
- Two systems judge a copy: the secret scan (`SensitiveContentDetector`, ADR 0003) masks keys, passwords and cards,
  and the content filter (`isNSFW`, ADRs 0079, 0083, 0086) covers explicit pictures and links. Both guess, and both
  are wrong sometimes: a build identifier read as an API key, a work site whose address scores as explicit.
- Mark as Sensitive / Mark as Not Sensitive set the content filter's flag on one clip and taught nothing. The secret
  scan had no manual choice at all: a masked clip stayed masked, and a missed secret stayed in the clear.
- A wrong lesson is worse than none. A rule that unmasks a real secret is a leak, and a rule that covers more under
  Strict could make copies vanish. The design is asymmetric for that reason.
- Copy → card is held under 200 ms (`AGENTS.md`, performance budgets), so a lesson must cost nothing on a copy that no
  rule concerns.

## Decision
- **Two new actions on a text or code clip**: **Treat as Secret** (an unmasked clip becomes hidden, category
  `markedSecret`, whole preview masked) and **Not a Secret** (a masked clip is shown). Not a Secret is offered only for
  what the scan's heuristics found (`apiKey`, `password`, `markedSecret`) and asks for Touch ID or the password, as Show
  does (`AuthenticationGrace`, ADR 0003). It refuses, and says so, when a hard matcher still finds a secret.
- **The hard matchers are never relaxed**: credit cards (whole and embedded), private keys, JWTs, vendor-prefixed
  tokens (OAuth, AWS, `sk_live_`, `AIza`, Bearer), SSNs, bcrypt and argon2 hashes, and a password manager's concealed
  copy (`credential`, ADR 0004). Only three heuristics can be: the entropy check for API keys, `name = secret`
  assignments, and `password:` lines.
- **A choice teaches a rule** (setting "Learn from my choices", on by default, per device):

  | Rule | Taught by | Key | Effect on a later copy |
  |---|---|---|---|
  | Cover this site | Mark as Sensitive on a link | the exact host | links and pictures from it are covered |
  | Show this site | Mark as Not Sensitive on a link the address words flagged | the exact host | the address and page words no longer flag it; its pictures are still screened |
  | Always hidden | Treat as Secret | the clip's keyed content hash | that exact text is masked |
  | Never hidden | Not a Secret on a heuristic mask | the clip's keyed content hash | the three heuristics skip that exact text |

- **The asymmetry**: a rule that hides more may cover a whole site; a rule that shows a secret matches one exact text
  and never a shape, an app or a pattern. A site rule never passes the built-in blocklist or the explicit host stems:
  Mark as Not Sensitive on such a link teaches nothing. A picture flagged by the on-device model teaches nothing (its
  page is not kept), and a picture's own mark stays on that clip.
- **A rule never drops a copy.** Strict admission (ADRs 0083, 0086) does not read the rules: a covered site under
  Strict is stored covered, not refused, and a shown site is not admitted past Strict. In Show mode site rules do
  nothing, as the filter does nothing.
- **Only a person's choice teaches.** Sync, a backup restore, Undo, AppleScript and Shortcuts never add a rule. A site
  rule applies where the content filter judges a copy (a synced clip carries its own verdict); a text rule applies to
  every text that is judged on this device.
- **Where the rules live**: `learned-sensitivity.sealed` in the support folder, sealed by `SealedFile` under the
  install key (AES-GCM, the file's name as associated data, 0600). A text rule holds the keyed content hash the store
  already keeps in its `contentHash` column, never the text. Hosts and app names are inside the sealed file only. The
  file is never synced, never in a backup or the settings export, and never in the app group, so no extension reads
  it. At most 500 rules; the oldest learned goes first. A match never writes.
- **A Keychain error is not a missing key**: when the key cannot be read, the file is kept, the rules read as none, and
  nothing is written over it until a read succeeds. A file that opens with the key present but fails to decrypt is
  removed, as every sealed file is.
- **Undo**: Treat as Secret, Not a Secret and a sensitivity mark are each one Undo step, and undoing one forgets the
  rule it taught (redo teaches it again).
- **Settings → Privacy, "Learned from your choices"** (Mac and iOS): the switch, the rules (a site by name; a text as
  "A copied text" with the app it came from and the date, never its content), Forget per rule and Forget All.
  Clear Everything forgets them all; Clear History keeps them (they are not history).
- **Sync**: Treat as Secret withdraws the clip from other devices unless "Include secrets" is on (ADR 0018); Not a
  Secret makes it eligible again. The rules themselves stay on this device.

## Consequences
- A recopy of a clip that is still in the history is not judged again (dedup runs first), so a text rule matters once
  the clip is gone: after Clear History, an expiry or retention. The site rules are the ones that generalize.
- A build older than this one opening the same store does not know `markedSecret` and would show such a clip unmasked.
  Sparkle never installs an older build.
- Turning the setting off stops both learning and applying; the list stays, so it can be reviewed and forgotten.
  Undo still forgets what a choice taught, and redo teaches again only while learning is on.
- A choice acts on every clip that holds the same text (ADR 0053) in one Undo step, because the rule it teaches is
  keyed by that text.
- Past 500 rules, the oldest rule that shows (a shown site, a Not a Secret text) goes first; a rule that hides goes
  only when no rule that shows is left, because forgetting it would show what the person hid.
- Not a Secret is offered for every `password` clip, and a password hash is one; Pesto checks before Touch ID and
  says it keeps the text hidden instead of asking for nothing.
- A site rule keys the host lowercased, without `www.` or a trailing dot, so `www.example.com` and `example.com` are
  one site; a subdomain is a site of its own.
- A backup carries a Treat as Secret clip as hidden. A Not a Secret clip restored on another device is judged there
  again and may be masked: the rule that showed it never leaves the device that learned it.

## Docs affected
- `decisions/README.md`; `README.md` ("What it does"); `docs/feature-reference.md`; `docs/guide/privacy-and-security.md`;
  `docs/guide/settings.md`; `AGENTS.md` (security invariant 4); `Sources/Core/Pasteboard/CLAUDE.md`;
  `Sources/Features/Overlay/CLAUDE.md` (a card redraws when its sensitivity changes, `TextArrival.drawnKey`).
