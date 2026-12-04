# 0101. The menu bar jar is hinted for 18 pt and lifts its lid on a capture

Status: Accepted (owner, 2026-12-03, menu bar round 2)

Completes ADR 0100 for the menu bar glyph, and amends the comment above `trackStatusItemState` ("state in the menu bar is instant on purpose"). That stays true for state; this acknowledges an event.

## Context
ADR 0100 left the menu bar glyph with a capital P cut-out, and `AppDelegate+StatusMenu` showed every glyph at 20 x 20 pt although the art was drawn for 18 pt, so it was stretched by 11 percent. Copying is also the one thing Pesto does unasked, and nothing on screen says it happened. The jar's lid (ADR 0069) is a separate shape, so it can move without changing the glyph at rest.

## Decision
- **The menu bar icon is the logo itself, the jar with its lowercase p, at 18 pt.** At 2x the canvas is 36 px: lid 20 x 5, a 3 px gap, body 28 x 24, a 4 px stem, a bowl 14 x 12, and a state badge 12 px with a 1.5 px ring. At 1x the same jar is drawn on 18 px with a hand-set square counter. Black and alpha only, template images, so the system tints them.
- **The master vector is the source and the PNGs are hand-hinted from it** (`design/source/menubar-icon.swift` reads `design/master/pesto-jar-geometry.json`; `menubar-glyphs.swift` derives Locked, Hidden and Paused). The lid, gap, body and badge sit on whole pixels, and the p is the master's outline moved so its stem, bowl, counter and descender land on whole pixels. A font outline scaled down blurs at this size. `MenuBarIconAssetsTests` pins the sizes, the black-only pixels and where the lid, gap and body fall.
- **The status item shows the glyph at 18 x 18 pt** (`StatusItemGlyph.sizeInPoints`), never stretched.
- **When a clip is stored, the lid lifts 1 pt and settles:** three pre-drawn images (`MenuBarIconCapture1` to `3`) swapped on `statusItem.button.image` at 0, 40 and 200 ms, and the image for the current state back at 244 ms (a lift of 0 to 2 px over 80 ms, eased out, a hold to 140 ms, and 120 ms eased in, rounded to whole pixels). No Core Animation and no timer.
- **Skipped** when Reduce Motion is on, while the History Lock is on, Clip Contents are hidden or capture is paused (so the lifted base image is never shown on a badged state), while the menu is open and while the icon is off screen.
- **At most one lift per 400 ms**, so a burst of copies is one lift. A state change cancels a running lift, and so does turning Reduce Motion on; the image for the state is put back.
- **The signal is the copy sound's.** `CapturePipeline.didStore` fires after a copy was stored or pulled to the front again, and not for a copy the watcher drops, an excluded app's copy or Pesto's own write, which never reach the pipeline. `AppState.onClipStored` carries it to the app delegate.
- **Why `Motion.animation` does not apply.** `Motion` routes SwiftUI animations. This is an AppKit image swap on a status item, so there is no curve to route. It still honours Reduce Motion: it reads `Motion.reduceMotion` when a clip is stored and cancels when the setting changes. The four motion names in `Motion.swift` are not used.
- **Not a setting.** If it proves noisy, a later record makes it a setting that is off by default and supersedes this one.
- **Core holds the decision.** `MenuBarLidLift` (`Core/Runtime`) is a `Sendable` value with two states, idle and lifting. A stored clip starts a lift only when no condition forbids it and 400 ms have passed since the last one began. `finish` and `cancel` return it to idle, and a cancelled lift keeps its 400 ms window. The schedule starts at 0, only grows, ends on the resting image and is shorter than the window, so two lifts never overlap. `StatusLidLiftDriver` plays it from a main-actor task and starts only when `LaunchMode.current.usesSystemIntegrations`.

## Consequences
- Four glyph image sets are redrawn and three added (`MenuBarIconCapture1` to `3`). The website's film and social card use `MenuBarIcon` and `MenuBarIconHidden` (`scripts/teaser.sh`), so they show the new jar after the next `make teaser`. Pictures that include the menu bar are retaken with the other pictures.
- A UI test cannot see the menu bar, so a person checks the lift's feel and the icon on light and dark bars at 1x and 2x.
- Regenerate with `swift design/source/menubar-icon.swift Sources/Resources/Assets.xcassets` and then `menubar-glyphs.swift` with the same folder (`design/README.md`).

## Docs affected
- `design/README.md`, `decisions/README.md`, `docs/feature-reference.md`, the comment above `trackStatusItemState`
