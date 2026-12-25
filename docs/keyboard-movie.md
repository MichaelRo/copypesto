# Record a Pesto Keyboard insertion in Calendar

The website shows the keyboard in Messages, recorded by `scripts/store-film.sh`. This recorder makes the Calendar version.

Run `scripts/keyboard-movie.sh iphone` or `scripts/keyboard-movie.sh ipad` on a Mac with Xcode, XcodeGen, the iOS 27.2 Simulator runtime, Python 3 and FFmpeg. Use an English Simulator. Each command creates one disposable device and prints the take directory under `.build/motion`. Run one device at a time.

The UI test saves “Boarding at Gate B7” in Pesto. It verifies the generated device name and identifier, adds the keyboard in Settings and accepts Allow Full Access for Pesto only within that Simulator. Keep the guest free of accounts and personal data. The app uses its normal shared container so that the actual extension receives the clip.

Calendar provides the editable title of a new event on both devices. Apple Notes was absent from the iOS 27.2 Simulator runtime used for these takes. Messages showed sample conversations without a Compose button. Calendar needs no invitees. The script denies Calendar access to contacts and the test leaves the event unsaved.

A rehearsal dismisses the system keyboard tutorial. The test opens a fresh event, checks the title is empty, measures the clip card’s position, taps it and verifies the entire title. Recording begins after setup. The editor locates the change away from the Pesto keyboard and centers a short green tap indicator on the measured card. The native MOV stays untouched. Check the card, timing, inserted title and ending in both appearances before using the MP4. Discard takes showing system prompts or an unrelated screen.

Each silent five-second MP4 contains 300 frames. The Simulator can skip frames during still moments. The export holds those frames while preserving the speed of the keyboard change. The iPhone output is 880 × 1912 and iPad is 1080 × 1440 portrait. The separate [App Store previews](app-store-preview.md) use their own timing and encoding.

To recut a take with its matching log beside it, use `python3 scripts/keyboard_edit.py <take>/light.mov 880` for iPhone or change the width to 1080 for iPad. Run `python3 scripts/test_keyboard_edit.py` to check cue timing and placement.
