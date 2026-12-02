# 0091. A picture can hold a secret: the secret cover, a verdict that waits for the text, and Show draws the picture

Status: Accepted (owner, 2026-12-03, backlog: a picture of a credit card)

Amends ADR 0003 (what Show shows), ADR 0034 (what the secret scan reads) and ADR 0079 (when a picture's verdict ends).
The rest of each stands.

## Context
- The owner asked: if the recognized text of a picture should be filtered, hide it and mark it sensitive (a picture of a
  credit card), or blur the picture, since we know it is a card?
- Pesto already scans a picture's recognized text for secrets (`detectAnywhere`, ADR 0034). A hit stores a category and
  a masked preview, and keeps no recognized-text file. Three things were wrong around that:
  - **The scan missed a card whose groups text recognition put on separate lines**, or two to a line. The card patterns
    allow one space or dash between digits, and a newline breaks them. A photo of a card is read exactly that way.
  - **Show did nothing on a picture that held a secret.** The reveal read the stored bytes as UTF-8 text, which a PNG
    is not. The Mac returned silently, and the iPhone never loaded the picture for a clip with a secret category.
  - **The verdict ended before the secret scan did.** `finishNSFWCheck` cleared `analysisPending` as soon as the
    picture screener answered, before text recognition. The card showed the thumbnail, then flipped to the mask, and
    the sync writer could send the picture in that gap. With the content filter on Show, a pending picture was never
    covered, so it was visible for the whole reading.
- The Mac also drew a picture's thumbnail on a card that held a secret (the card body chose the picture before it
  looked at the sensitivity).

## Decision
- **A picture that holds a secret takes the secret cover, not the content filter's blur.** The cover is a lock, the mask
  (dots and the last four digits), a "Picture" label so the person knows what it is, and the category badge ("Card"),
  on the Mac and on iOS. A blur is the no-authentication tier of ADR 0003 (Show on a blurred card asks for nothing) and
  would decode the pixels under it, which ADR 0079 forbids for a covered card. A card number is a secret, so Show asks
  for Touch ID or the password, as for a text.
- **Show draws the picture in place.** After authentication (`AuthenticationGrace`, ADR 0003) the card draws the
  picture from the store at card size, until Hide, the shelf closing, the history locking or the contents being
  covered. A reveal is `HiddenClipReveal.revealed(type:payload:)`: `.text(String)` for a text, `.picture` for a picture,
  never text read from picture bytes. Until then a covered picture decodes nothing: the Mac does not read the
  prewarmed thumbnail for it, and an iPhone card loads no picture and lets go of one it held. Quick Look, the hover
  card, AI actions and drag stay off while it is covered (`CardConcealment`). A paste is unchanged: it writes the
  picture, protected.
- **The secret scan is part of a picture's verdict.** `finishNSFWCheck` still stores the screener's flag as soon as it
  answers, so a flagged picture is blurred while its text is read, but it no longer clears `analysisPending`. Only
  `finishAnalysis` does, after the scan. `CardConcealment.waitsForVerdict` covers a pending picture while the content
  filter screens pictures or while its text will be read (`readsPictureText`, true everywhere except a UI-test launch
  that does not read pictures), so with the filter on Show a photo of a card never draws first either.
  `SyncEligibility` already waits for a pending clip, so the sync gap closes with it.
- **A card number split across lines is found.** After the line and word passes, `detectAnywhere` joins runs of
  consecutive all-digit tokens (split on any whitespace, a token with a letter ends a run) that fit a printed card
  grouping: 4-4-4-4, 4-6-4, 4-6-5 and 4-4-4-4-3. Each candidate still needs 13 to 19 digits, a Luhn pass and a real
  issuer prefix, so a column of years is not a card. No letter is fixed into a digit (no O to 0 guessing): a guess that
  hides a number is cheap, but one that joins words is not, and a misread digit fails Luhn anyway.

## Consequences
- With the content filter on (the default), a copied picture's card now stays a placeholder until its text has been
  read, not only until the screener has answered. That is text recognition's duration (hundreds of milliseconds for a
  screenshot) later than before. The card itself still appears at once, so copy to card is unchanged.
- With the filter set to Show, a picture is now covered while its text is read, where it was drawn at once. It is the
  price of never drawing a photo of a card first.
- A picture that holds a secret is still saved, searched by its mask only, and still never offers Copy Recognized Text
  (ADR 0034). A screenshot of a card that text recognition cannot read stays an ordinary picture: Mark as Sensitive is
  the content filter's flag, and Treat as Secret is for text.
- A Mac UI test seeds a picture through a profile that reads it (`secretPicture`).

## Docs affected
- `decisions/README.md`
- `decisions/0003-secrets-are-masked-and-shown-on-request.md`, `0034-copy-recognized-text.md`,
  `0079-a-picture-shows-only-after-its-verdict.md`: unchanged (accepted); this ADR amends them.
- `AGENTS.md` (security invariant 4), `Sources/Core/Storage/CLAUDE.md`, `Sources/Core/Pasteboard/CLAUDE.md`
- `docs/guide/privacy-and-security.md`, `docs/feature-reference.md`, `docs/testing.md` (hand check)
