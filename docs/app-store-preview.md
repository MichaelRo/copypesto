# Record the iPhone and iPad app previews

The App Store previews and the website's short videos now come from `video/pictures/make.sh` in the website repo, which records with `scripts/store-film.sh` and `scripts/web-film.sh` here. The recorder below stays for the older teaser film, whose iPad scene it recorded.

Run `scripts/app-store-preview.sh` on a Mac with Xcode, the iOS 27.2 Simulator runtime, XcodeGen, FFmpeg with AudioToolbox support, ripgrep, and Python 3. Pass `iphone` or `ipad` to regenerate one preview. The script builds the Debug app and its UI tests, creates a disposable simulator for each layout, and deletes the created simulators when it exits. It does not need the Simulator window open.

- **iPhone** shows the clipboard offer, taps the system Paste button, confirms the new note appears, and searches for “Gate” to find it again alongside the gate number and the matching boarding pass. The Pictures filter isolates the pass. A long press opens its menu, then Edit shows the pass.
- **iPad** opens Trip in the landscape library sidebar, then searches for “Gate” to show the text and the picture together and opens the boarding pass in the inspector.

The videos are recordings of the working app. The Store previews extend the screenshot library with 15 fictional clips. Trip starts with 18 items. The Pesto guide belongs to Work in this fixture. Searching for “Gate” returns four text clips plus the scanned pass, and the iPhone also finds the newly saved note. The web walkthroughs keep the smaller library. The fictional clipboard text is supplied to the disposable iPhone simulator. The boarding pass is processed by the app’s picture text recognition. The footage does not claim to demonstrate keyboard insertion or a live sync exchange.

The script writes `.build/motion/app-store-iphone.mp4` and `.build/motion/app-store-ipad.mp4`. They are 886 × 1920 portrait and 1600 × 1200 landscape, respectively, encoded as H.264 High Profile Level 4 at 30 fps with a silent stereo AAC track. The script checks that each export falls in the 15.25–25 second range. It retains each run’s simulator recordings, UI test results, and logs in a unique `.build/motion/app-store-take.*` folder.

The editor samples the raw recording four times per second to locate the first and last substantial changes. It keeps about a second before the first action and two after the last, holding the final frame if needed. It rejects incomplete or unusually long runs. It keeps the actions at their original speed. To edit the same take again, run `python3 scripts/preview_edit.py <take>/iphone.raw.mov <output>.mp4 iphone` or use `ipad` for the tablet. Each MP4 has a PNG poster beside it, taken at 5 seconds for iPhone or 1 second for iPad.

## Organize clips with collections

Run `scripts/app-store-preview.sh all --trip` for the second story in light appearance. The test saves a fictional flight before recording, adds it to Trip, opens the collection, selects the flight and Gate B7, taps Copy All and checks for “Copied”. Look for `.build/motion/app-store-trip-iphone.mp4` and `.build/motion/app-store-trip-ipad.mp4`. These are full-screen cuts. The screenshot framing and combined edit are separate review experiments.

XCTest can wait a minute for the open context menu to settle. This edit samples eight times per second and shortens gaps over 15 seconds between visible changes. Check the raw MOV and test log before adding touch indicators. The TAP lines use screen points and describe the target before XCTest waits for the app, so align each cue to the recorded response. Confirm that both selections, the Copy All action and the confirmation remain visible.

## Website sources

For matching website source material, run `scripts/app-store-preview.sh all --store-both`. It records the Store sequence in each appearance, keeping the dark outputs under the same names with a `-dark` suffix. Use `iphone --store-dark` or `ipad --store-dark` to retake just the dark version. The website editor uses the original MOV files, before conversion to 30 fps.

Search waits for the software keyboard and checks the field after every character. Store runs also save a screenshot per letter in the test result. Check the actual encoded video for G, Ga, Gat and Gate. A passing UI assertion cannot tell you whether the recorder dropped a state. Trim stationary waits only after confirming that every typed state and the keyboard transitions survive. Retake if a state is missing.

Review each export in its intended orientation. The search story ends on the pass, and the collections story ends with “Copied”. Choose a poster frame that shows the results clearly. `make upload-app-store-previews` does not send these: it sends the previews from `video/pictures/make.sh` (see `docs/app-store-ios.md`).

## Web editions

Run `scripts/app-store-preview.sh all --web` with `cwebp` installed to record both layouts in Light and Dark. Use `iphone` or `ipad` for one layout, and add `light` or `dark` after `--web` for one appearance. Each take sets the simulator and Pesto to the requested appearance. On iPhone, the nine-second web cut follows the saved note. It searches for “noon” one character at a time and verifies that the new note is the only result. The iPad cut keeps the Trip search and inspector. The Store cuts still end on the boarding pass.

Set `PESTO_PREVIEW_DATE=2026-11-04` to show that day in the iPad's status bar. The website film uses it so the iPad and the Mac show the same day. The clips' own dates still come from the real clock, so end the cut before the inspector opens.

The silent H.264 editions in `.build/motion/web-<layout>-<appearance>.mp4` preserve the simulator’s full display at 880 × 1912 for iPhone and 1440 × 1080 for iPad. The editor shortens still holds and preserves the original speed of each action. It checks the source timestamps and decodes the 60 fps output to confirm that the images change at that cadence during motion. Each companion WebP poster uses the opening frame of its own take.

To edit a web take again, run `python3 scripts/preview_edit.py <take>/iphone-dark.raw.mov <output>.mp4 iphone --web`. Review the opening, actions and ending in each appearance before copying the web editions to the website. [Apple’s preview specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/app-preview-specifications/) limit the Store files to 30 fps.
