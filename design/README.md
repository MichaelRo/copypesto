# Design sources

The app does not build from this folder; only a debug build reads the sample photos in `sample-clips/` (see
`docs/pictures.md`). These scripts redraw the brand art so that the shipped assets can be
regenerated; the results live in `Sources/Resources/Assets.xcassets` and `Pesto.icon`.

| File | What it does |
|---|---|
| `master/` | The source of truth for the letters (ADR 0013): `pesto-jar.svg` (the whole jar, one path, 1024 canvas), `pesto-wordmark.svg` and `pesto-jar-geometry.json` (every number, the p's outline and the wordmark's path as data). Committed output; the generators below read the JSON. |
| `source/make-master.swift` | Cuts the p (Nunito Black) and lays out `pesto` (Nunito Bold) from the font and writes `master/`. Needs the font once: `swift design/source/make-master.swift "Nunito[wght].ttf"` (Nunito is SIL OFL 1.1, from Google Fonts; get it from the project's release, never commit it). |
| `source/brand-art.py` | Draws the app icons (one per theme), the empty-state pictures and the jar as SVG, renders 1024 px PNGs with `qlmanage`, and with `--catalog` rewrites the asset catalog (`--wordmark` writes the wordmark in both apps and `docs/images/wordmark-*.svg`, `--mobile` the iPhone welcome art). Needs macOS and Xcode. |
| `source/mask-icon.swift` | Masks a PNG to the icon's rounded rectangle (called by `brand-art.py`). |
| `source/icon-layers.swift` | Writes the vector layers of the jar (ADR 0013: `lid`, `jar`, `letter`, `letter-dark`) used by `Pesto.icon`. The bundle's `icon.json` gives the dark appearance its own ground and a lighter p (today the same deep green, for contrast on the garlic jar); clear and tinted are derived from the layers by the system. Look at every appearance with `ictool Pesto.icon --export-image --rendition Dark` (also `Default`, `ClearLight`, `ClearDark`, `TintedLight`, `TintedDark`) from Icon Composer's `Executables` folder. |
| `source/theme-icons.py` | Writes the iPhone's alternate icons (`PestoParmesan.icon`, `PestoPineNut.icon`, `PestoMortar.icon`) from `Pesto.icon`: the theme's ground in light, Basil's dark ground in dark, and the theme's deep accent for the p in both (a light accent did not read on the garlic card). Settings → Appearance → App Icon picks one; it never follows the theme, because iOS confirms every change with an alert. Run it after `icon-layers.swift`. |
| `source/menubar-icon.swift` | Draws the menu bar's jar (ADR 0013) at 1x (18 px) and 2x (36 px), hand-hinted from `master/pesto-jar-geometry.json`: `MenuBarIcon.imageset` and the capture animation's `MenuBarIconCapture1` to `3`. The lid, gap and body are on whole pixels. The p is the master's outline, moved so its stem, bowl and counter land on whole pixels, and 1x draws the p by hand. Black and alpha only. `swift design/source/menubar-icon.swift Sources/Resources/Assets.xcassets`. |
| `source/menubar-glyphs.swift` | Derives `MenuBarIconLocked`, `MenuBarIconHidden` and `MenuBarIconPaused` from the standing glyph (a badge with a clear ring, drawn by hand on the pixel grid). Run it after `menubar-icon.swift`, with the same folder. |

To change a letter: run `make-master.swift`, then `swift design/source/icon-layers.swift Sources/Resources/Pesto.icon/Assets`,
`python3 design/source/theme-icons.py`, `python3 design/source/brand-art.py --wordmark`, `--mobile` and `--catalog`, and re-record
`test_appIconChoice_dockIconAssets` (`BrandMasterTests` fails when a shipped letter drifts from the master).
The menu bar glyphs are hinted by hand from the same master (`menubar-icon.swift`, then `menubar-glyphs.swift`, ADR 0013), because a font outline blurs at 18 pt, and `MenuBarIconAssetsTests` checks the result. The icon shows at 18 pt, so check it on light and dark bars at 1x and 2x after a change.

Never set a Finder icon on the installed app: it writes metadata into the signed bundle and breaks `codesign --verify`.
