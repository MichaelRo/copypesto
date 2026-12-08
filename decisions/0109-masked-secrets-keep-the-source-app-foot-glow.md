# 0109. Masked secrets keep the source app foot glow

Status: Accepted (amends ADR 0068 and ADR 0028)

## Context

ADR 0068 excluded covered cards from the source app foot glow, and `CardConcealment.allowsFootGlow` tracked `!isConcealed`. In practice, masked secret cards (API keys, credentials, card numbers) already show the source app name and partial masked preview at rest; only content-filter blurs (`nsfwBlurred`), screen-share / Hide Clip Contents covers (`screenShareBlur`), and unscreened pending clips (`pendingAnalysis`) hide the clip's origin.

## Decision

- `CardConcealment.allowsFootGlow` is `!screenShareBlur && !nsfwBlurred && !pendingAnalysis`.
- Masked secret text cards keep their source app foot glow (or the theme's muted accent hue when the app is unknown, neutral, created in Pesto, copied on iPhone, or remote per ADR 0068) across macOS, iOS, and the website demo.
- Secret pictures (`type == .image`), NSFW-blurred cards, screen-share covers, and pending-analysis cards still omit the foot glow.

## Consequences

- Masked text secrets match other text cards' footer glow while keeping their text/value masked until Show.
- Only `nsfwBlurred`, `screenShareBlur`, `pendingAnalysis`, and picture/color cards omit the foot glow.

## Docs affected

- None (matches user-visible behavior).
