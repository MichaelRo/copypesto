# 0013. Pesto's mark is the Basil jar, four themes own solid and dark grounds with opaque dark cards, and Liquid Glass is an optional shelf surface

Status: Accepted

## Context
Pesto's visual identity must stay legible and distinct across light and dark appearances, solid and optional Liquid Glass
surfaces, macOS and iOS widgets/extensions, the Dock and the 18 pt menu bar — while passing strict automated contrast
checks (`4.5:1` accents, `7:1` primary text) and never breaking code signing.

## Decision
**Brand mark & wordmark (one committed master of outlines).**
- The mark is a **jar** (lid 72% wide / 11% tall, gap, shouldered body 60% wide) carrying a **lowercase `p` in Nunito
  Black (900)**; the wordmark is **`pesto` in Nunito Bold (700)**, template image, no leaf (`WordmarkMetrics`: 25 pt
  iOS toolbar/sidebar, 32 pt About).
- `design/source/make-master.swift` writes `design/master/pesto-jar.svg` and `pesto-jar-geometry.json`; `brand-art.py`,
  `icon-layers.swift` and `menubar-icon.swift` consume the JSON. No font file is committed or bundled at runtime (Nunito
  SIL OFL 1.1 notice in `THIRD-PARTY-NOTICES.md`). `BrandOutlinesTests` guards parity.
- **Menu bar icon:** the jar with its lowercase `p`, hand-hinted on the pixel grid for **18 × 18 pt** (`StatusItemGlyph`,
  36 px @2x, never stretched), template black+alpha with Locked/Hidden/Paused badges (`menubar-glyphs.swift`).
  On a stored capture (`CapturePipeline.didStore`), the lid lifts 1 pt and settles via three pre-drawn frames
  (`MenuBarIconCapture1`–`3` over 244 ms, driven by `MenuBarLidLift` / `StatusLidLiftDriver`, at most once per 400 ms,
  skipped under Reduce Motion, Lock, Hidden, Paused, open menu or off-screen). Menu bar *state* changes stay instant.
- **Icons (`AppIconChoice`):** `basil`, `parmesan`, `pineNut`, `mortar` (matching theme order; legacy `gold`/`garlic`
  aliases accepted). Basil is the bundle icon (`Pesto.icon`); others apply via `NSApp.applicationIconImage` on Mac.
  *Match App Icon* (`Setting.matchesAppIcon`, `AppIconMatching.isOnByDefault`) starts on on Mac and **off on iOS** (iOS
  shows an unsuppressible system alert on `setAlternateIconName`).
  **Never call `NSWorkspace.setIcon` on the bundle** (breaks `codesign --verify --strict`).

**Themes, dark grounds, accents & contrast (`AppTheme`, `AppThemeTests`).**
- Four themes in fixed order: **Basil** (default, faint 4% light / 3% dark basil wash), **Parmesan**, **Pine nut**,
  **Mortar** (low-chroma cool stone). `Setting.appThemeDark` allows an independent dark theme.
- **Per-theme dark grounds & opaque dark cards:** Basil `1C211E`, Parmesan `26231D`, Pine nut `28221C`, Mortar `0C1012`.
  On solid grounds (Mac solid shelf, floating window, Settings previews, iOS library, AutoFill, widgets), dark cards are
  **opaque** (`AppTheme.cardHex(onDarkGround:)`: ground lifted OKLCH +0.075 lightness at 60% chroma: `303331`, `383632`,
  `393531`, `1E2122`), never white-at-opacity. Light cards on solid are opaque white.
- **Contrast invariants (`AppThemeTests`):** accent ≥ 4.5:1 and primary text ≥ 7:1 on every theme's light/dark grounds
  and dark cards; theme pairs ≥ 22 CIE76 combined separation.
- **Accents & prominent buttons:** theme accent, six vetted `AccentPreset` shades (`≥ 4.5:1`), or custom color panel.
  Views draw with `@Environment(\.pestoAccent)` and `.buttonStyle(.pestoLink)` / `PestoProminentButtonStyle`
  (`ContrastRatio.labelHex(onFill:)`); `Color.accentColor`, `.link`, `.borderedProminent` and `.glassProminent` are
  banned (`AccentUsageTests`).

**Source-app foot glow (`CardGlow`, Core/Runtime).**
- Text, code, link, file and masked-secret-text cards (ADR 0003) carry an OKLCH-normalized source-app color glow rising
  from the foot to 40% card height (lightness 0.64 light / 0.47 dark; max chroma 0.17, 0.09 muted; 21% opacity on light
  solid, 15% on dark solid, 15%/16% on glass; hues 40°–110° in dark capped at 0.06 chroma to prevent muddy brown; hues
  near basil/gold muted with a 0.85× opacity multiplier; 0.6× when selected). Neutral/unknown/iOS-local clips use the
  muted theme accent hue. No glow on pictures, colors, covered/NSFW/pending/secret-picture cards, or under Increase
  Contrast (`CardGlowTests`: ≥ 7:1 body, ≥ 4.5:1 foot text).

**Shelf surface (`ShelfSurface`: `solid` default, `glass` optional) & position (`ShelfPosition`).**
- `Setting.shelfSurface` defaults to `solid` (guaranteed contrast on any wallpaper); `glass` enables `.glassEffect` on
  macOS 26+ (material earlier). Reduce Transparency always forces solid (`ShelfSurface.drawsGlass`, passed via
  `shelfDrawsGlass` environment; cards never read the setting and never use `.glassEffect`). Focused-card wash is 35%
  strength on solid, full on glass.
- `ShelfPosition`: **Bottom** or **Top** (stored as `underNotch` for backward compatibility). Appearance flows strictly
  through `NSApp.appearance` (never root `.preferredColorScheme`), skipping the status bar's own window
  (`MenuBarAppearance`).
- **Motion:** all SwiftUI animations route through `Motion.animation(_:)` (nil under Reduce Motion) using the four named
  curves (`pestoQuick`, `pestoMove`, `pestoWash`, `pestoPop`; `MotionRoutingTests`, `MotionFamilyTests`).

## Consequences
- Contrast and brand identity stay mechanically verified across macOS, iOS, widgets, extensions and website assets.
- Any theme or palette change must pass `AppThemeTests`, `CardGlowTests` and `BrandOutlinesTests` and retake pictures.
- Tests: `AppThemeTests`, `CardGlowTests`, `BrandOutlinesTests`, `MenuBarIconAssetsTests`, `AccentUsageTests`,
  `AccentLabelTests`, `MenuBarAppearanceTests`, `MotionRoutingTests`, `MotionFamilyTests`, `TypographyTests`.

## Docs affected
`AGENTS.md` (theme/glass/motion/accent pitfalls), `design/README.md`, `docs/design-language.md`, `docs/design/ios-library.md`,
`docs/design/website-shelf-spec.md`, `docs/guide/settings.md`, `docs/feature-reference.md`, `THIRD-PARTY-NOTICES.md`.
