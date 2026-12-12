# Record an insertion from Pesto Keyboard

Run `scripts/keyboard-movie.sh iphone` or `scripts/keyboard-movie.sh ipad` on a Mac with Xcode, XcodeGen, the iOS 27.2 Simulator runtime and FFmpeg. Use an English Simulator. The script creates a disposable device, compiles a small local draft app and installs Pesto. It prints the take directory under `.build/motion`. Run one device at a time.

The test saves “Gate B7 at noon” in Pesto. It adds the keyboard in Settings and accepts Allow Full Access for Pesto only inside the newly created simulator. It checks the device name and identifier before setup. Keep the simulator free of accounts and personal data. The test needs the app’s normal shared container to exercise the actual extension.

The recipient and subject are fictional. The draft app has a text field and no send action. The test rehearses the insertion and dismisses the system keyboard tutorial before filming. It checks the new draft starts empty, taps the saved clip through the keyboard and verifies the complete text. Recording starts after setup. Inspect both appearances for an unobstructed keyboard, the inserted line and a clean ending. Discard a take containing Settings, system prompts or an unrelated screen.

The five-second silent cuts are for review. The separate Store previews have their own duration, orientation and encoding requirements in [App Store previews](app-store-preview.md).

Each take keeps the native variable-rate MOV and a 60 fps MP4. Simulator can skip frames while the view is still. The export holds those frames and preserves the speed of the keyboard change. It adds no interpolated motion. The iPhone output is 880 × 1912 and iPad is 1080 × 1440 portrait. Check the source if the keyboard transition looks abrupt.
