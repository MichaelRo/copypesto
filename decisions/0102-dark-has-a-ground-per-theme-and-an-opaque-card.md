# 0102. Dark has a ground per theme and an opaque card

Status: Accepted (owner, 2026-12-03, design board "Pick: December 3", option A)

Amends ADR 0013 (the dark grounds) and ADR 0068 (the foot glow's dark strength). Light is unchanged.

## Context
The owner found dark looked worse than light. Measured, three causes:
- Every theme's dark ground was its wash over one base, `1F2320`, a green-grey. So Parmesan landed at hue 113° and Pine nut at 129°, and the warm themes read olive.
- A dark card was white at 10 percent over that ground. It took the same cast and read as a grey film. A light card is opaque white.
- The foot glow was mixed at 21 percent at a dark lightness, where a yellow or orange app color (Notes) is brown.

## Decision
- **Each theme has its own dark ground:** Basil `1C211E`, Parmesan `26231D`, Pine nut `28221C`, Mortar unchanged at `0C1012` (`AppTheme.groundHex(dark:)`). The glass wash (`AppTheme.tint`) is unchanged.
- **A dark card on the solid shelf is opaque: its ground lifted one step.** OKLCH lightness + 0.075, the ground's hue, 60 percent of its chroma (`AppTheme.cardHex(onDarkGround:)`): Basil `303331`, Parmesan `383632`, Pine nut `393531`, Mortar `1E2122`. It is one rule, so the iPhone library, AutoFill and the widget derive theirs from the ground they already carry (`WidgetSnapshot.Theme.card(dark:)`).
- **Where it applies:** the Mac's solid shelf and everything that sets `shelfSurfaceEnvironment()` (the floating window, the Settings previews), the iPhone and iPad library, the AutoFill picker and the widget. A card on glass, any card in light, and the keyboard's cards on its own backdrop keep their recipe (`AppTheme.solidShelfCardHex`, `pestoCardFill` nil).
- **The dark foot glow is 15 percent on the solid shelf** (glass stays 16 percent). In dark a hue from 40° to 110° keeps at most 0.06 chroma, so the foot never turns brown (`CardGlow.decide`).
- **The Settings theme swatches** draw the same dark ground and card.

## Consequences
- Contrast rises everywhere: primary text on the dark card is above 10:1 and the foot line on the strongest glow above 5.7:1 (board figures). The accent now reads at 4.5:1 on every dark card, which it did not on the old one (`AppThemeTests`).
- Every dark card snapshot changed, and no light one did.
- Tested: `AppThemeTests` (exact grounds, warm hue of Parmesan and Pine nut, the lift, 7:1 text and 4.5:1 accent on the card, only dark solid takes the card), `CardGlowTests` (15 percent, the chroma cap, foot text on each theme's card), the Mac snapshots (`FocusRingAndContrastSnapshotTests` per theme).
- Not measured: how it looks on real displays in a dim room, and the iPhone library in dark (no iOS snapshot covers it). Both are hand checks.

## Docs affected
- `docs/design-language.md`, `docs/design/ios-library.md`, `docs/design/website-shelf-spec.md` (the website's dark tokens follow in the website phase)
- `AGENTS.md` (the theme color line), `decisions/README.md`
- The pictures (`make pictures`) and the teaser frames, retaken with the final gate
