# Record the iPhone and iPad app previews

Run `scripts/app-store-preview.sh` on a Mac with Xcode, the iOS 27.2 Simulator runtime, XcodeGen, FFmpeg with AudioToolbox support, cwebp, ripgrep, and Python 3. Pass `iphone` or `ipad` to regenerate one preview. The script builds the Debug app and its UI tests, creates a disposable simulator for each layout, and deletes the created simulators when it exits. It does not need the Simulator window open.

- **iPhone** shows the clipboard offer, taps the system Paste button, confirms the new note appears, and searches for “Gate” to find it again alongside the gate number and the matching boarding pass. The Pictures filter isolates the pass.
- **iPad** opens Trip in the landscape library sidebar, then searches for “Gate” to show the text and the picture together and opens the boarding pass in the inspector.

The videos are recordings of the working app. The Debug UI-test launch uses an isolated copy of the same fictional library and owned artwork as the store screenshots. The fictional clipboard text is supplied to the disposable iPhone simulator. The boarding pass is processed by the app’s picture text recognition. The footage does not claim to demonstrate keyboard insertion or a live sync exchange.

The script writes `.build/motion/app-store-iphone.mp4` and `.build/motion/app-store-ipad.mp4`. They are 886 × 1920 portrait and 1600 × 1200 landscape, respectively, encoded as H.264 High Profile Level 4 at 30 fps with a silent stereo AAC track. The script checks that each export falls in the 16–25 second range. It retains each run’s simulator recordings, UI test results, and logs in a unique `.build/motion/app-store-take.*` folder.

The editor samples the raw recording four times per second to locate the first and last substantial changes. It keeps about two seconds before the first action and three after the last, holding the final frame if needed. It rejects incomplete or unusually long runs. It keeps the actions at their original speed. To edit the same take again, run `python3 scripts/preview_edit.py <take>/iphone.raw.mov <output>.mp4 iphone` or use `ipad` for the tablet. Each MP4 has a PNG poster beside it, taken at 5 seconds for iPhone or 1 second for iPad.

Before uploading, play both exports from beginning to end and confirm that each opens on Pesto, preserves the intended orientation, and ends on the boarding pass. Choose a poster frame that shows the results clearly. App Store Connect handles submission separately.

## Web editions

The same run also produces silent `.web.mp4` and `.web.webp` siblings. The Simulator writes variable-rate frames as the display changes. The editor checks for a burst at 60 Hz in the original and creates a 60 fps web cut directly from that recording. Still images hold until the next change. A failed web check leaves the 30 fps App Store export intact. To repeat the web step, use the same editing command as above and append `--web` after generating the Store MP4 and PNG.

Review both sizes before copying the web editions to the website's `src/assets/demos/` as `iphone.mp4`, `iphone.webp`, `ipad.mp4` and `ipad.webp`. Keep the App Store files separate. [Apple’s preview specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/app-preview-specifications/) limit them to 30 fps.
