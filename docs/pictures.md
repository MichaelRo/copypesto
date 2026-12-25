# Pictures

Every picture in the README, the guide and the website, where it comes from and where it appears. `make pictures` retakes
all of them from one build and writes the app commit into `docs/images/SOURCE`; the website repo checks that its
pictures carry the same commit. `PicturesMapTests` fails when a README or guide picture, or a file in `docs/images`,
is missing from the first table.

When a pane is taller than the window, one picture per part the guide describes: after `make pictures`, open both Snippets pictures and check each shows the sections named in its row; a new section in that pane needs its own scrolled capture. A change to any user-visible screen retakes all pictures, and the README, the guide and the site are updated in the same
pair of pull requests.

## README and guide (`docs/images`)

| File | Taken by | Appears in |
|---|---|---|
| `shelf-light.png` | `DocScreenshotTests` | README, guide (`README.md`, `using-pesto.md`) |
| `shelf-dark.png` | `DocScreenshotTests` | README |
| `shelf-glass.png` | `DocScreenshotTests` (`test_shelf_glass`: the shelf on Glass; every other picture shows the default, Solid) | guide (`settings.md`) |
| `search.png` | `DocScreenshotTests` | guide (`using-pesto.md`) |
| `ask-pesto.png` | `DocScreenshotTests` | README |
| `collections.png` | `DocScreenshotTests` | guide (`using-pesto.md`) |
| `settings-collections.png` | `DocScreenshotTests` | guide (`settings.md`) |
| `sensitive-card.png` | `DocScreenshotTests` | README, guide (`privacy-and-security.md`) |
| `settings-general-light.png`, `settings-general-dark.png` | `DocScreenshotTests` (settings panes in both modes) | guide (`settings.md`, light) |
| `settings-appearance-light.png`, `settings-appearance-dark.png` | `DocScreenshotTests` | guide (`settings.md`, light) |
| `settings-privacy-light.png`, `settings-privacy-dark.png` | `DocScreenshotTests` | guide (`settings.md`, light) |
| `settings-strict-content.png` | `SettingsPolishTests` (the Sensitive content section with Strict selected) | guide (`settings.md`) |
| `settings-snippets.png` | `SettingsFlowTests` (the pane at the top: must show Your snippets and the Starters or From your clips sections) | guide (`settings.md`) |
| `settings-snippet-placeholders.png` | `SettingsFlowTests` (the same pane scrolled down: must show the *Placeholders you can use* section) | guide (`settings.md`) |
| `settings-data.png` | `SettingsFlowTests` | guide (`settings.md`) |
| `settings-snippet-fields.png` | `SnippetSuggestionsTests` | guide (`using-pesto.md`) |
| `settings-shortcuts.png` | `SettingsReorganisationTests` | guide (`settings.md`) |
| `fill-in-prompt.png` | snapshot baseline `FillInPromptTests/test_allKindsOfField_light` (record snapshots to retake) | guide (`using-pesto.md`) |
| `about.png` | `AboutWindowTests` | guide (`settings.md`) |
| `history-locked.png` | `HistoryLockTests` | guide (`privacy-and-security.md`), `docs/testing.md` |
| `onboarding.png`, `onboarding-welcome.png`, `onboarding-ready.png` | `OnboardingAndStatesTests` | guide (`getting-started.md`) |
| `theme-basil-light.png`, `theme-basil-dark.png` | `ThemeShelfTests` | README |
| `theme-parmesan-light.png`, `theme-parmesan-dark.png` | `ThemeShelfTests` | README, guide (`settings.md`, light) |
| `theme-pine-nut-light.png`, `theme-pine-nut-dark.png` | `ThemeShelfTests` | README |
| `theme-mortar-light.png`, `theme-mortar-dark.png` | `ThemeShelfTests` | README, guide (`settings.md`, light) |
| `installer.png` | `scripts/make-installer-image.swift` | guide (`getting-started.md`) |
| `iphone-light.png`, `iphone-dark.png` | `scripts/make-phone-row.swift`, from the library, keyboard and widget pictures below | README, guide (`iphone-and-ipad.md`, light) |
| `ipad-light.png`, `ipad-dark.png` | `scripts/take-pictures.sh`, from the iPad library picture below | guide (`iphone-and-ipad.md`, light) |

`scripts/export-doc-images.sh` copies them out of the UI-test screenshots and renames them. The website syncs this folder
into `src/assets/guide` (`scripts/sync-from-app.sh` there), so the guide pictures on the site are these files.
`docs/images/SOURCE` is the commit stamp.

## Surfaces that are not pictures in the docs

Read them after a change to the surface (the gate's screenshots, or the result bundle of the test):

| Surface | Test and capture |
|---|---|
| The lost-key alert, its restore window, a wrong passphrase, the preview | `KeyLossRecoveryUITests`: `key-loss-alert`, `key-loss-restore-window`, `key-loss-wrong-passphrase`, `key-loss-preview` |
| The restore sheet in Settings → Data | `BackupSettingsTests.test_restoreSheet_opensFromTheDataPane`: `restore-sheet` |
| The shelf on everyday clips (white screenshots, long links, chat, code, a secret), light and dark, Large and Compact, at rest and with the third card focused | `EverydayShelfTests`: `everyday-<light\|dark>-<large\|compact>` and `-focused`. Judge a change to the cards or the shelf on these as well as on the pictures above: the pesto-coloured sample clips flatter it |
| The status menu, the Paste One by One HUD | not captured: XCUITest gives the status menu an empty frame and the HUD is not in the window tree, and a crop of the screen would show the developer's desktop. A hand look, or a drawing of the panel in a snapshot test |

## Website (`.build/marketing`, then `src/assets/marketing` in the website repo)

All come from `MarketingScreenshotTests` (`make pictures`, or `make marketing-images` alone), as 2x masters named
`<name>-<light|dark>@2x.png`; `scripts/marketing/copy-from-app.sh` in the website repo copies them and stamps the commit.

| Name | Test | Appears on |
|---|---|---|
| `hero`, `hero-narrow` | `test_hero` | home hero |
| `01-shelf`, `01-shelf-narrow`, `01-detail-cards` | `test_shelf` | features, home |
| `02-search` (and per theme) | `test_search` | home, features |
| `03-ask` | `test_ask` | features |
| `04-collections` (and per theme) | `test_collections` | home, features |
| `05-secrets` | `test_secrets` | features |
| `06-lock` | `test_lock` | features |
| `07-privacy-pane` | `test_privacyPane` | features |
| `09-smart-clips` | `test_smartClips` | features |
| `theme-<theme>` | `test_themes` | theme try-on |
| `scenes/loop-*` | `MarketingLoopTests` (`make marketing-loops`) | scroll scenes |
| `public/og.jpg` | `video/pictures/make.sh share` in the website repo, from the iPad library | share card on every page |

Review the website pictures at their published widths in light and dark. Open the privacy details on Features
to check that the masked card and Show control stay in view after the zoom. In the iPhone handoff shot,
read the source app and syncing device together before approving the capture.

## iPhone and iPad (`.build/app-store/raw`)

The website's pictures of the iPhone and iPad app. `make pictures` runs `StoreScreenshotTests` (`Tests/PestoMobileUITests`) after the Mac
pictures, on an iPhone 18 Pro Max (or iPhone 17 Pro Max) and an iPad Pro 13-inch (M5) simulator (found by name; one is made when it is missing),
with the status bar set to 9:41, full battery and full bars. Then `scripts/store-set.sh` captures the keyboard in the Simulator's Messages, the widget on its
Home Screen and a filled-in snippet, on a Simulator of its own. The Mac, iPhone, and iPad pictures use the same 20 clips in five
collections. The fixture uses real source app names. Artwork appears only when cleared for public use.
The iPhone pictures open with the trip cards first (`PESTO_UITEST_MARKETING_OPENING=appStore`). `PicturesMapTests` fails when a name in the suite is missing here.

The App Store's own pictures and preview videos are made from other captures: see `docs/app-store-ios.md`.

| File | Screen | Used for |
|---|---|---|
| `ios-store-iphone-01-library-web-light.png`, `ios-store-iphone-01-library-dark.png` | The library with cards, light and dark | Website (`/iphone-and-ipad/`) |
| `ios-store-iphone-02-search-in-pictures-web-light.png`, `ios-store-iphone-02-search-in-pictures-dark.png` | A search that finds words inside a picture, light and dark | Website (`/iphone-and-ipad/`) |
| `ios-store-iphone-06-copy-as-web-light.png`, `ios-store-iphone-06-copy-as-dark.png` | The Copy As transform menu on a clip, light and dark | Website (`/iphone-and-ipad/`) |
| `ios-store-iphone-07-snippet-fill-web-light.png`, `ios-store-iphone-07-snippet-fill-dark.png` | A snippet's fill-in sheet with a name typed in, light and dark | Website (`/iphone-and-ipad/`) |
| `ios-store-iphone-08-handoff-web-light.png`, `ios-store-iphone-08-handoff-dark.png` | Gate B7 showing the source app and Mac in clip details | Website sync section |
| `ios-store-ipad-01-library-web-light.png`, `ios-store-ipad-01-library-dark.png` | The library with the sidebar, light and dark, landscape | Website (home, `/iphone-and-ipad/`, `/features/#mobile`) |
| `ios-store-ipad-03-inspector-web-light.png`, `ios-store-ipad-03-inspector-dark.png` | A clip's detail in the inspector, light and dark | Website (`/iphone-and-ipad/`) |
| `ios-store-ipad-04-smart-collection-rules-web-light.png`, `ios-store-ipad-04-smart-collection-rules-dark.png` | A smart collection's rules, light and dark | Website (`/iphone-and-ipad/`) |
| `ios-store-iphone-02-keyboard.png`, `ios-store-iphone-02-keyboard-dark.png` | Optional Pesto keyboard in Messages (light and dark) | Website |
| `ios-store-iphone-04-widget.png`, `ios-store-iphone-04-widget-dark.png` | The widget on the Home Screen (light and dark) | Website |
| `ios-store-iphone-06-autofill.png`, `ios-store-iphone-06-autofill-dark.png` | AutoFill text-insertion sheet in Notes (light and dark) | Website |

The Simulator does not offer Pesto in the AutoFill menu, even with Pesto turned on under *AutoFill & Passwords* in iOS Settings, so `StoreExtensionScreenshotTests` (`Tests/PestoMobileTests`) draws the AutoFill picture from the real extension view.

`make pictures` also runs `node scripts/render-app-store-artwork.mjs` (`make render-app-store-artwork`) to write App Store Connect's Creative Assets from the photographs in `design/app-store/` (`universal.png` at `5244 × 2950`, `header.png` at `3840 × 1646`, and `search.png` at `3840 × 2560`) as opaque 24-bit RGB PNGs in `.build/app-store/artwork/`.


## The sample photos

The photos, the GIF and the video in the sample library are files in `design/sample-clips/`: a leaf, a mortar, pine nuts, a table,
a boarding pass, `pounding.gif` and `pounding.mp4`. We rendered them ourselves, so they are free to use. A debug build reads them from the checkout it was
built in. `video/pictures/make.sh photos` in the website repo makes them again.

## The film in the README

`docs/video/film-light.jpg` and `docs/video/film-dark.jpg` are the website's film posters (`public/video/film-poster.jpg` and `film-poster-dark.jpg` in the website repo). When the film changes there, copy both here again. GitHub plays a video only when someone uploads it to a README on github.com, so the poster links to the film on copypesto.net.

## Website videos

The website's short videos come from `video/pictures/make.sh web record` in the website repo. It runs `scripts/web-film.sh light|dark` for the Mac scenes (`WebFilmTests`) and `scripts/store-film.sh` for the iPhone and iPad (`StoreFilmTests`). Both write each recording beside a log of when and where every click, key and touch landed, and the website repo cuts them by that log. The recorders below stay for the README's search video and the older films.

## Search recording

Run `scripts/search-movie.sh` on an unlocked Retina Mac with Xcode, XcodeGen, FFmpeg, WebP and screen recording permission. Quit the Mac app, silence notifications and keep the keyboard and pointer free. The test opens the isolated Lunch Rush shelf over the marketing backdrop and reads the boarding pass with OCR. It types “gate,” checks the only match and closes search. ScreenCaptureKit requests 60 frames per second from a region of the display, so keep other windows and notifications out of that region.

Each take has its own `.build/motion/search.*` directory with the original recording, test log, app revision, poster and silent nine-second loop. The source is variable rate during still holds. The script requires a 2× capture, a 60 Hz burst and a 540-frame 60 fps export. It checks the frame count, a changed result and the return to the opening shot. Watch the complete MP4 for unexpected content, check the search and gate at phone width, and compare the poster with the result before copying anything.

The website and the README no longer use this recording: `docs/video/search.webp` is a copy of the website's `src/assets/demos/search.webp` (see *Website videos*). When that clip changes, copy its picture here again.

## Mac workflow recordings

The website's videos come from `scripts/web-film.sh` now (see *Website videos*). These commands still work and make single takes.

With the search recording prerequisites, run one take at a time on a 1512 × 982 point Retina display with the menu bar visible. Each command launches the isolated app, records only Pesto over the marketing backdrop, then writes a silent 1280 × 720 MP4 at 60 fps and a WebP poster beside the original under `.build/motion/`.

| Command | What to check |
| --- | --- |
| `scripts/feature-movie.sh stacks` | Three ingredients selected in order, then Pasting 2/3, Pasting 3/3 and All pasted. The test sends the successive paste events through the stack test command. |
| `scripts/feature-movie.sh fill-in` | Order reply opens, Maya and 6 appear, Thursday stays selected and Paste submits. The test checks the full reply in its private paste log. |
| `scripts/feature-movie.sh sync` | A second local process joins the temporary encrypted folder. The Gate B7 message arrives beside the flight and pastes verbatim. This exercises Pesto sync locally. It does not measure iCloud latency. |

The recorder needs a 3024 × 1898 pixel backdrop for these crops. The editor keeps the original if geometry, frame rate, duration or a sampled transition fails. To recut an existing recording run `scripts/edit-feature-movie.sh sync <take-directory>`, substituting `stacks` or `fill-in` as needed. Inspect the whole edit, including the cut to the stack indicator or form. Timing and crops can shift with Xcode, display settings and app changes. Only copy approved pairs into the website’s `src/assets/demos/`. Match chapter times in `public/video/` and durations in `ClipMovie.astro` to the new edit.

For website pairs, run the search, stacks and fill-in commands once each with the default Light appearance and again with `PESTO_MOVIE_APPEARANCE=dark`. Set the variable on the recording command. Each run keeps a separate take. Finish both stack takes together with the website’s `scripts/finish-mac-clips.mjs`. The website’s Sync chapter uses a static illustration of the shared folder. Keep the local sync movie for testing.
