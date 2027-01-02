DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
BUILD_DIR      = .build/xcode
ARCHIVE_PATH   = $(BUILD_DIR)/Pesto.xcarchive
EXPORT_PATH    = $(BUILD_DIR)/export
# Set APPLE_TEAM_ID in your environment or pass it on the command line.
APPLE_TEAM_ID ?= $(shell security find-identity -v -p codesigning 2>/dev/null \
	| grep 'Developer ID Application' \
	| head -1 \
	| sed -n 's/.*(\([A-Z0-9]*\))".*/\1/p')

XCODEBUILD = DEVELOPER_DIR=$(DEVELOPER_DIR) xcodebuild \
	-project Pesto.xcodeproj \
	-scheme Pesto \
	-configuration Debug \
	-destination 'platform=macOS' \
	-derivedDataPath $(BUILD_DIR) \
	CODE_SIGNING_ALLOWED=NO \
	CODE_SIGNING_REQUIRED=NO

# The iPhone and iPad app (ADR 0020). It has its own derived data, so a Mac build and an iOS build never share one.
MOBILE_BUILD_DIR = .build/xcode-ios-app
MOBILE_SIZE_DIR = .build/size
IPHONE_SIMULATOR ?= iPhone 17
IPAD_SIMULATOR   ?= iPad Air 11-inch (M4)
MOBILE_SCHEME   ?= PestoMobile
XCODEBUILD_MOBILE = DEVELOPER_DIR=$(DEVELOPER_DIR) xcodebuild \
	-project Pesto.xcodeproj \
	-scheme $(MOBILE_SCHEME) \
	-configuration Debug \
	-derivedDataPath $(MOBILE_BUILD_DIR)

APP              = $(BUILD_DIR)/Build/Products/Debug/Pesto.app
SELF_SIGNED_IDENTITY = Pesto Development
# A Developer ID certificate in the keychain signs development builds too: its designated requirement is the team, so a
# rebuild keeps the Accessibility grant and the Keychain "Always Allow" that a self-signed build loses after every install.
DEV_SIGN_IDENTITY ?= $(or $(shell security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1),$(SELF_SIGNED_IDENTITY))
RELEASE_SIGN_IDENTITY = Pesto Release
ENTITLEMENTS      = Sources/Resources/Pesto.entitlements
# Set SYNC_PROFILE to the name of the Developer ID provisioning profile to sign the release for the iCloud Keychain sync
# key (docs/release.md). Unset, nothing about the release changes.
SYNC_ENTITLEMENTS = Sources/Resources/PestoSync.entitlements
SYNC_PROFILE     ?=
# Set WIDGET_PROFILE too (the Developer ID profile of net.copypesto.pesto.controls) to ship the Mac's Recent Clips widget
# (ADR 0023, docs/release.md "The Mac widget"): the app takes PestoSyncWidget.entitlements, the Controls extension its
# own profile and PestoControlsWidget.entitlements, the widget is compiled into it and the extension's minimum drops from
# macOS 26 to 15. Unset, nothing changes.
WIDGET_PROFILE   ?=
SYNC_WIDGET_ENTITLEMENTS     = Sources/Resources/PestoSyncWidget.entitlements
CONTROLS_WIDGET_ENTITLEMENTS = Sources/Controls/PestoControlsWidget.entitlements
RELEASE_SIGNING = \
	CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Developer ID Application" \
	$(if $(SYNC_PROFILE),PESTO_ENTITLEMENTS=$(if $(WIDGET_PROFILE),$(SYNC_WIDGET_ENTITLEMENTS),$(SYNC_ENTITLEMENTS)) PESTO_PROFILE="$(SYNC_PROFILE)",) \
	$(if $(WIDGET_PROFILE),PESTO_CONTROLS_ENTITLEMENTS=$(CONTROLS_WIDGET_ENTITLEMENTS) PESTO_CONTROLS_PROFILE="$(WIDGET_PROFILE)" PESTO_WIDGET_CONDITION=PESTO_MAC_WIDGET PESTO_CONTROLS_MIN_MACOS=15.0,)

.DEFAULT_GOAL := help

# ── Targets ──────────────────────────────────────────────────────────────────

.PHONY: help
help: ## [Develop] Show this help
	@awk -F':[^#]*## ' '/^[a-zA-Z_-]+:[^#]*## \[/ { match($$2,/^\[[^]]+\]/); g=substr($$2,2,RLENGTH-2); d=substr($$2,RLENGTH+2); line[g]=line[g] sprintf("  \033[36m%-20s\033[0m %s\n",$$1,d) } END { n=split("Develop Test Benchmarks Release Maintenance",o," "); for(i=1;i<=n;i++) if (line[o[i]]!="") printf "\n\033[1m%s\033[0m\n%s",o[i],line[o[i]] }' $(MAKEFILE_LIST)

.PHONY: generate
generate: ## [Develop] Regenerate Pesto.xcodeproj from Pesto.yml (and restore the committed package pins)
ifeq ($(PESTO_SKIP_GENERATE),1)
	@true
else
	scripts/clear-stale-module-cache.sh
	APPLE_TEAM_ID="$(APPLE_TEAM_ID)" xcodegen generate --spec Pesto.yml
	mkdir -p Pesto.xcodeproj/project.xcworkspace/xcshareddata/swiftpm
	cp Pesto.resolved Pesto.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
endif

.PHONY: update-resolved
update-resolved: generate ## [Develop] Re-resolve packages and save the exact revisions to Pesto.resolved (review the diff, commit it)
	rm -f Pesto.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
	DEVELOPER_DIR=$(DEVELOPER_DIR) xcodebuild -project Pesto.xcodeproj -scheme Pesto -derivedDataPath $(BUILD_DIR) -resolvePackageDependencies
	cp Pesto.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved Pesto.resolved

.PHONY: build
build: generate ## [Develop] Build the app (debug, no signing)
	$(XCODEBUILD) PESTO_DEV_BUILD=YES build

.PHONY: check-signing
check-signing:
	@if ! security find-identity -v -p codesigning 2>/dev/null | grep -q "$(DEV_SIGN_IDENTITY)"; then \
		echo ""; \
		echo "  error: '$(DEV_SIGN_IDENTITY)' code-signing cert not found."; \
		echo ""; \
		echo "  Pesto needs a stable signing identity so macOS treats every rebuild"; \
		echo "  as the SAME app. Without it the Accessibility grant and Keychain"; \
		echo "  'Always Allow' will reset on every 'make run'."; \
		echo ""; \
		echo "  Fix: run 'make setup-signing' once."; \
		echo ""; \
		exit 1; \
	fi

# A development build is the shipped app: the same bundle identifier, store, preferences and Keychain key. Starting it
# quits any Pesto that is running, so it refuses to quit one that is not a development build of this checkout.
.PHONY: check-other-pesto
check-other-pesto:
	@scripts/with-locks.sh screen -- true
	@for pid in $$(pgrep -x Pesto); do \
		exe=$$(ps -p $$pid -o comm=); \
		case "$$exe" in */CoreSimulator/*) continue ;; esac; \
		app="$${exe%/Contents/MacOS/*}"; \
		kind=$$(defaults read "$$app/Contents/Info" PestoDevelopmentBuild 2>/dev/null || true); \
		if [ "$$kind" != "YES" ] && [ -z "$$PESTO_REPLACE" ]; then \
			echo ""; \
			echo "  error: $$app is running and is not a development build."; \
			echo "  A development build uses the same store, preferences and Keychain key as the installed Pesto,"; \
			echo "  and make run quits the one that is open. Quit it yourself, or run: PESTO_REPLACE=1 make run"; \
			echo ""; \
			exit 1; \
		fi; \
	done

.PHONY: run
run: check-signing check-other-pesto build ## [Develop] Build, sign for stable Accessibility permission, and launch Pesto.app
	codesign -f -s "$(DEV_SIGN_IDENTITY)" \
		"$(APP)/Contents/Frameworks/PestoCore.framework"
	codesign -f -s "$(DEV_SIGN_IDENTITY)" \
		--entitlements Sources/MediaHelper/PestoMediaHelper.entitlements \
		"$(APP)/Contents/XPCServices/PestoMediaHelper.xpc"
	codesign -f -s "$(DEV_SIGN_IDENTITY)" \
		--entitlements Sources/ImageDecoder/PestoImageDecoder.entitlements \
		"$(APP)/Contents/XPCServices/PestoImageDecoder.xpc"
	codesign -f -s "$(DEV_SIGN_IDENTITY)" \
		--entitlements Sources/Controls/PestoControls.entitlements \
		"$(APP)/Contents/PlugIns/PestoControls.appex"
	codesign -f -s "$(DEV_SIGN_IDENTITY)" \
		--entitlements "$(ENTITLEMENTS)" \
		"$(APP)"
	@pkill -x Pesto 2>/dev/null || true
	@sleep 0.4
	open $(APP)

RELEASE_BUILD_DIR = .build/xcode-release
RELEASE_APP       = $(RELEASE_BUILD_DIR)/Build/Products/Release/Pesto.app

.PHONY: install
install: check-signing check-other-pesto generate ## [Develop] Build an optimised copy, sign, put it in ~/Applications and launch it (launch at login needs an installed copy)
	DEVELOPER_DIR=$(DEVELOPER_DIR) xcodebuild -project Pesto.xcodeproj -scheme Pesto -configuration Release \
		-destination 'platform=macOS' -derivedDataPath $(RELEASE_BUILD_DIR) \
		PESTO_DEV_BUILD=YES CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
	rm -rf "$(RELEASE_APP)"/Contents/PlugIns/*.xctest "$(RELEASE_APP)"/Contents/PlugIns/*.xctest.dSYM
	codesign -f -s "$(DEV_SIGN_IDENTITY)" \
		"$(RELEASE_APP)/Contents/Frameworks/PestoCore.framework"
	codesign -f -s "$(DEV_SIGN_IDENTITY)" \
		--entitlements Sources/MediaHelper/PestoMediaHelper.entitlements \
		"$(RELEASE_APP)/Contents/XPCServices/PestoMediaHelper.xpc"
	codesign -f -s "$(DEV_SIGN_IDENTITY)" \
		--entitlements Sources/ImageDecoder/PestoImageDecoder.entitlements \
		"$(RELEASE_APP)/Contents/XPCServices/PestoImageDecoder.xpc"
	codesign -f -s "$(DEV_SIGN_IDENTITY)" \
		--entitlements Sources/Controls/PestoControls.entitlements \
		"$(RELEASE_APP)/Contents/PlugIns/PestoControls.appex"
	codesign -f -s "$(DEV_SIGN_IDENTITY)" \
		--entitlements "$(ENTITLEMENTS)" \
		"$(RELEASE_APP)"
	@pkill -x Pesto 2>/dev/null || true
	@sleep 0.4
	@mkdir -p "$$HOME/Applications"
	rm -rf "$$HOME/Applications/Pesto.app"
	ditto "$(RELEASE_APP)" "$$HOME/Applications/Pesto.app"
	open "$$HOME/Applications/Pesto.app"

MARKETING_TESTS = -only-testing:PestoUITests/MarketingScreenshotTests

# A UI-test runner built unsigned is refused by macOS ("is damaged").
# With an Apple Development certificate the project's own signing is used, as in scripts/verify.sh: macOS blocks an ad-hoc signed
# Pesto from the test runner's folder, and the tests then wait for an app that never gets ready.
AD_HOC_SIGNING = CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
UI_SIGNING = $(if $(CI),$(AD_HOC_SIGNING),$(if $(shell security find-identity -v -p codesigning 2>/dev/null | grep "Apple Development"),CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES,$(AD_HOC_SIGNING)))

.PHONY: marketing-images
marketing-images: generate ## [Maintenance] Take the website screenshots into .build/marketing/ (the website repo copies them from there); quit other apps first
	scripts/with-locks.sh heavy screen -- $(MAKE) marketing-images-unlocked

.PHONY: marketing-images-unlocked
marketing-images-unlocked:
	@# A test that fails (the Ask picture needs Apple Intelligence) must not stop the pictures that were taken from
	@# being exported; the run still ends with the tests' own status.
	@status=0; \
	env $(XCODEBUILD) $(UI_SIGNING) $(MARKETING_TESTS) test || status=$$?; \
	scripts/export-marketing-images.sh; \
	exit $$status

.PHONY: pictures
pictures: generate ## [Maintenance] Retake every picture of the README, guide and website from one build (docs/pictures.md); quit other apps first
	scripts/take-pictures.sh

.PHONY: render-app-store-artwork
render-app-store-artwork: ## [Release] Render App Store Connect Creative Assets (5244x2950 universal, 3840x1646 header, 3840x2560 search)
	node scripts/render-app-store-artwork.mjs

.PHONY: upload-app-store-artwork
upload-app-store-artwork: ## [Release] Upload Creative Assets to App Store Connect Asset Library (requires ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY_PATH; pass DRY_RUN=1 to validate, REPLACE=1 to replace existing, SUFFIX=<tag> to append suffix)
	node scripts/upload-app-store-artwork.mjs $(if $(filter 1 true,$(DRY_RUN)),--dry-run,) $(if $(filter 1 true,$(REPLACE)),--replace,) $(if $(SUFFIX),--suffix $(SUFFIX),)

.PHONY: upload-app-store-screenshots
upload-app-store-screenshots: ## [Release] Upload the App Store pictures via App Store Connect API (requires ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY_PATH; pass DRY_RUN=1 to validate)
	node scripts/upload-app-store-screenshots.mjs $(if $(filter 1 true,$(DRY_RUN)),--dry-run,)

.PHONY: send-app-store-media
send-app-store-media: ## [Release] Check the App Store pictures and previews made on this Mac and hand them to the iOS App Store workflow, in a draft GitHub release
	scripts/app-store-media.sh send

.PHONY: upload-app-store-previews
upload-app-store-previews: ## [Release] Upload the App Store preview videos and place them on the editable version (requires ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY_PATH; pass DRY_RUN=1 to validate)
	node scripts/upload-app-store-previews.mjs $(if $(filter 1 true,$(DRY_RUN)),--dry-run,)

.PHONY: upload-app-store-motion
upload-app-store-motion: ## [Release] Upload the moving header and place it on the product page of the version being prepared (requires ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY_PATH; pass DRY_RUN=1 to validate)
	node scripts/upload-app-store-motion.mjs $(if $(filter 1 true,$(DRY_RUN)),--dry-run,)

.PHONY: upload-app-store-metadata
upload-app-store-metadata: ## [Release] Upload App Store listing metadata (en-US; ASC_LOCALES widens it), age rating, and reviewer notes via ASC API (pass DRY_RUN=1 to validate)
	node scripts/upload-app-store-metadata.mjs $(if $(filter 1 true,$(DRY_RUN)),--dry-run,)

.PHONY: remove-app-store-locales
remove-app-store-locales: ## [Release] List the App Store localizations outside ASC_LOCALES (default en-US); deletes them only with CONFIRM=1 (needs ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY_PATH)
	node scripts/upload-app-store-metadata.mjs --remove-other-locales $(if $(filter 1 true,$(CONFIRM)),,--dry-run)

.PHONY: park-locales
park-locales: ## [Maintenance] Move non-English translations out of the String Catalogs (ADR 0001); RESTORE=1 merges them back
	python3 scripts/park-locales.py $(if $(filter 1 true,$(RESTORE)),--restore,)

.PHONY: test-scripts
test-scripts: ## [Test] Run every script test: scripts/**/test_*.py and scripts/*.test.mjs
	python3 -m unittest discover -s scripts
	python3 -m unittest discover -s scripts/profile-scroll
	python3 -m unittest discover -s scripts/handchecks
	node --test scripts/*.test.mjs

.PHONY: teaser-frames
teaser-frames: generate ## [Maintenance] Retake the website film's shelf frames (light and dark) and pictures into the website checkout (docs/teaser.md); quit other apps first
	scripts/teaser.sh --frames-only

.PHONY: teaser-mobile-frames
teaser-mobile-frames: generate ## [Maintenance] Capture unified Genoa-trip iPhone and iPad frames (light and dark) into the website checkout
	scripts/teaser-mobile.sh

.PHONY: teaser
teaser: generate ## [Maintenance] Retake the film's frames, then render, mix and finish both films in the website checkout (uses tracked track or TEASER_MUSIC=<file>)
	scripts/teaser.sh $(if $(TEASER_MUSIC),--music "$(TEASER_MUSIC)",)

.PHONY: marketing-loops
marketing-loops: generate ## [Maintenance] Take the frames of the website's scenes into .build/marketing/loops/ and make the MP4, WebM and GIF for the README and launch posts in .build/marketing/video/ (needs ffmpeg and gifski); quit other apps first
	scripts/with-locks.sh heavy screen -- $(MAKE) marketing-loops-unlocked

.PHONY: marketing-loops-unlocked
marketing-loops-unlocked:
	@status=0; \
	env $(XCODEBUILD) $(UI_SIGNING) -only-testing:PestoUITests/MarketingLoopTests test || status=$$?; \
	scripts/export-marketing-images.sh; \
	scripts/encode-marketing-loops.sh; \
	exit $$status

.PHONY: capture-real
capture-real: generate ## [Maintenance] Retake the Touch ID lock and the Ask pictures with the real Touch ID view and the on-device model (needs Touch ID and Apple Intelligence; stay at the Mac; docs/testing.md)
	@status=0; \
	scripts/with-locks.sh heavy screen -- env TEST_RUNNER_PESTO_REAL_DEVICE_CAPTURE=1 $(XCODEBUILD) $(UI_SIGNING) -only-testing:PestoUITests/RealDeviceCaptureTests test || status=$$?; \
	[ $$status -ne 75 ] || exit 75; \
	scripts/export-real-device-images.sh; \
	exit $$status

.PHONY: setup-signing
setup-signing: ## [Develop] Create a local dev signing cert so Accessibility permission survives rebuilds (run once; says what it changes)
	@DEV_SIGN_IDENTITY="$(SELF_SIGNED_IDENTITY)" scripts/setup-signing.sh

.PHONY: setup-merge-drivers
setup-merge-drivers: ## [Develop] Register the String Catalog merge driver for this clone (run once; .gitattributes names it)
	git config merge.xcstrings.name "String Catalog, entry by entry"
	git config merge.xcstrings.driver "python3 scripts/merge-xcstrings.py %O %A %B"
	@echo "String Catalogs now merge entry by entry; decisions/README.md keeps both sides' rows (merge=union)."

.PHONY: setup-release-signing
setup-release-signing: ## [Release] Create the self-signed "Pesto Release" identity that signs the unsigned 1.0 disk image (run once; says what it changes)
	@SETUP_TARGET=setup-release-signing DEV_SIGN_IDENTITY="$(RELEASE_SIGN_IDENTITY)" scripts/setup-signing.sh

.PHONY: check-packages
check-packages: ## [Release] Compare the Pesto.yml package pins with the latest releases and known advisories (read-only; run before every release)
	@scripts/check-package-updates.sh

APP_SUPPORT_DIR = $(HOME)/Library/Application Support/net.copypesto.pesto

# A development build shares the shipped identity (bundle ID, Keychain item, preferences, store), so a reset deletes the
# real history of the Mac it runs on. Targets that delete such state depend on this one.
.PHONY: require-dev-reset
require-dev-reset:
	@if [ "$$PESTO_DEV_RESET" != "1" ]; then \
		echo "error: this deletes state of the installed Pesto (Keychain key, preferences, history) on this Mac."; \
		echo "       Run it as: PESTO_DEV_RESET=1 make $(MAKECMDGOALS)"; \
		exit 1; \
	fi

.PHONY: reset-onboarding
reset-onboarding: require-dev-reset ## [Maintenance] Clear the onboarding flag and the Accessibility grant so the welcome screen shows again; keeps your history and its key (use reset-fresh-install for an empty first run)
	@echo "Resetting Pesto first-run state…"
	@pkill -x Pesto 2>/dev/null || true
	@xcrun tccutil reset Accessibility net.copypesto.pesto 2>/dev/null || true
	@if [ -e "$(APP_SUPPORT_DIR)/clips.store" ]; then \
		echo "  keeping the Keychain key: a history exists in $(APP_SUPPORT_DIR) and would become unreadable"; \
	else \
		security delete-generic-password -s net.copypesto.pesto -a net.copypesto.pesto.blobKey 2>/dev/null || true; \
	fi
	@defaults delete net.copypesto.pesto hasOnboarded 2>/dev/null || true
	@echo "✓ Onboarding state cleared. Run 'make run' to see the first-run flow."

.PHONY: reset-fresh-install
reset-fresh-install: require-dev-reset ## [Maintenance] A first run with an empty history: moves the history aside (never deletes it, the key stays so it can be moved back), clears the onboarding flag, welcome samples and Accessibility grant
	@echo "Preparing a fresh first run…"
	@pkill -x Pesto 2>/dev/null || true
	@xcrun tccutil reset Accessibility net.copypesto.pesto 2>/dev/null || true
	@if [ -e "$(APP_SUPPORT_DIR)" ]; then \
		aside="$(APP_SUPPORT_DIR).aside-$$(date +%Y%m%d-%H%M%S)"; \
		mv "$(APP_SUPPORT_DIR)" "$$aside"; \
		echo "  history moved to $$aside (move it back to restore it)"; \
	fi
	@defaults delete net.copypesto.pesto hasOnboarded 2>/dev/null || true
	@defaults delete net.copypesto.pesto samplesSeeded 2>/dev/null || true
	@echo "✓ Run 'make run' to see the first-run flow with an empty shelf."

.PHONY: test-core
test-core: ## [Test] Run Core/ unit tests via SPM — fast, no Xcode project needed
	DEVELOPER_DIR=$(DEVELOPER_DIR) swift test

.PHONY: handchecks
handchecks: ## [Test] Run the local file-backed hand-checks board on http://127.0.0.1:8787
	python3 scripts/handchecks/server.py

.PHONY: build-mobile
build-mobile: generate ## [Develop] Build the iPhone and iPad app for the simulator
	$(XCODEBUILD_MOBILE) -destination 'generic/platform=iOS Simulator' build

MACOS_SIZE_DIR ?= .build/size-mac

.PHONY: check-mobile-size
check-mobile-size: generate ## [Develop] Archive the iOS app unsigned (Release, device) and check its size budget and that Core is one shared framework (docs/development.md, "iOS app size")
	rm -rf $(MOBILE_SIZE_DIR)/Pesto.xcarchive
	DEVELOPER_DIR=$(DEVELOPER_DIR) xcodebuild -project Pesto.xcodeproj -scheme PestoMobile -configuration Release \
		-destination 'generic/platform=iOS' -archivePath $(MOBILE_SIZE_DIR)/Pesto.xcarchive \
		-derivedDataPath $(MOBILE_SIZE_DIR)/derived CODE_SIGNING_ALLOWED=NO archive
	MOBILE_SIZE_DIR=$(MOBILE_SIZE_DIR) scripts/check-ios-size.sh

.PHONY: check-macos-size
check-macos-size: generate ## [Develop] Archive the macOS app unsigned (Release) and check size budget, shared PestoCore.framework, and networkless helpers
	rm -rf $(MACOS_SIZE_DIR)/Pesto.xcarchive
	DEVELOPER_DIR=$(DEVELOPER_DIR) xcodebuild -project Pesto.xcodeproj -scheme Pesto -configuration Release \
		-archivePath $(MACOS_SIZE_DIR)/Pesto.xcarchive \
		-derivedDataPath $(MACOS_SIZE_DIR)/derived CODE_SIGNING_ALLOWED=NO archive
	MACOS_SIZE_DIR=$(MACOS_SIZE_DIR) scripts/check-macos-size.sh

.PHONY: build-mobile-device
build-mobile-device: generate ## [Develop] Build the iPhone and iPad app for a connected device, signed for APPLE_TEAM_ID (DEVICE="name" or DEVICE_ID=<udid>; docs/ios-signing.md)
	@DEVELOPER_DIR="$(DEVELOPER_DIR)" APPLE_TEAM_ID="$(APPLE_TEAM_ID)" MOBILE_SCHEME="$(MOBILE_SCHEME)" MOBILE_BUILD_DIR="$(MOBILE_BUILD_DIR)" scripts/build-mobile-device.sh

.PHONY: archive-mobile
archive-mobile: generate ## [Release] Archive the iPhone and iPad app for App Store Connect, signed for APPLE_TEAM_ID (docs/ios-signing.md, "Uploading to App Store Connect")
	@echo "$(APPLE_TEAM_ID)" | grep -Eq '^[A-Z0-9]{10}$$' || { \
		echo "error: APPLE_TEAM_ID is '$(APPLE_TEAM_ID)'. Install the Developer ID Application certificate or pass APPLE_TEAM_ID=XXXXXXXXXX."; \
		exit 1; }
	@set -e; \
	set -- -project Pesto.xcodeproj -scheme PestoMobile -configuration Release \
		-destination 'generic/platform=iOS' -archivePath "$(MOBILE_BUILD_DIR)/Pesto-iOS.xcarchive" \
		-allowProvisioningUpdates "DEVELOPMENT_TEAM=$(APPLE_TEAM_ID)" CODE_SIGN_STYLE=Automatic; \
	if [ -n "$(ASC_KEY_ID)$(ASC_ISSUER_ID)$(ASC_PRIVATE_KEY_PATH)" ]; then \
		test -n "$(ASC_KEY_ID)" -a -n "$(ASC_ISSUER_ID)" -a -n "$(ASC_PRIVATE_KEY_PATH)" || { \
			echo "error: set all of ASC_KEY_ID, ASC_ISSUER_ID, and ASC_PRIVATE_KEY_PATH when using ASC API signing"; exit 1; }; \
		test -f "$(ASC_PRIVATE_KEY_PATH)" || { echo "error: ASC_PRIVATE_KEY_PATH not found: $(ASC_PRIVATE_KEY_PATH)"; exit 1; }; \
		set -- "$$@" -authenticationKeyPath "$(ASC_PRIVATE_KEY_PATH)" -authenticationKeyID "$(ASC_KEY_ID)" -authenticationKeyIssuerID "$(ASC_ISSUER_ID)"; \
	fi; \
	if [ -n "$(MOBILE_BUILD_NUMBER)" ]; then \
		echo "$(MOBILE_BUILD_NUMBER)" | grep -Eq '^[0-9]+$$' || { \
			echo "error: MOBILE_BUILD_NUMBER must be numeric, got '$(MOBILE_BUILD_NUMBER)'"; exit 1; }; \
		set -- "$$@" "CURRENT_PROJECT_VERSION=$(MOBILE_BUILD_NUMBER)"; \
	fi; \
	DEVELOPER_DIR=$(DEVELOPER_DIR) xcodebuild "$$@" archive
	@echo "Archived: $(MOBILE_BUILD_DIR)/Pesto-iOS.xcarchive. Open it to upload: open $(MOBILE_BUILD_DIR)/Pesto-iOS.xcarchive"

.PHONY: upload-mobile
upload-mobile: ## [Release] Upload .build/xcode-ios-app/Pesto-iOS.xcarchive to App Store Connect via ASC API (requires ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY_PATH; pass DRY_RUN=1 to validate)
	@echo "$(APPLE_TEAM_ID)" | grep -Eq '^[A-Z0-9]{10}$$' || { \
		echo "error: APPLE_TEAM_ID is '$(APPLE_TEAM_ID)'. Pass APPLE_TEAM_ID=XXXXXXXXXX."; \
		exit 1; }
	@test -d "$(MOBILE_BUILD_DIR)/Pesto-iOS.xcarchive" || { \
		echo "error: missing archive at $(MOBILE_BUILD_DIR)/Pesto-iOS.xcarchive. Run 'make archive-mobile' first."; exit 1; }
	@set -e; \
	PLIST=$$(mktemp /tmp/pesto-export-options.XXXXXX.plist); \
	trap 'rm -f "$$PLIST"' EXIT; \
	scripts/render-ios-export-options.sh "$(APPLE_TEAM_ID)" "$$PLIST"; \
	if [ "$(DRY_RUN)" = "1" ] || [ "$(DRY_RUN)" = "true" ]; then \
		plutil -lint "$$PLIST"; \
		echo "Dry run complete (archive and ExportOptions.plist validated; no upload performed)."; \
		exit 0; \
	fi; \
	test -n "$(ASC_KEY_ID)" -a -n "$(ASC_ISSUER_ID)" -a -n "$(ASC_PRIVATE_KEY_PATH)" || { \
		echo "error: set ASC_KEY_ID, ASC_ISSUER_ID, and ASC_PRIVATE_KEY_PATH (or pass DRY_RUN=1)"; exit 1; }; \
	test -f "$(ASC_PRIVATE_KEY_PATH)" || { echo "error: ASC_PRIVATE_KEY_PATH not found: $(ASC_PRIVATE_KEY_PATH)"; exit 1; }; \
	rm -rf $(MOBILE_BUILD_DIR)/export; \
	DEVELOPER_DIR=$(DEVELOPER_DIR) xcodebuild -exportArchive \
		-archivePath $(MOBILE_BUILD_DIR)/Pesto-iOS.xcarchive \
		-exportOptionsPlist "$$PLIST" \
		-exportPath $(MOBILE_BUILD_DIR)/export \
		-allowProvisioningUpdates \
		-authenticationKeyPath "$(ASC_PRIVATE_KEY_PATH)" \
		-authenticationKeyID "$(ASC_KEY_ID)" \
		-authenticationKeyIssuerID "$(ASC_ISSUER_ID)"

.PHONY: test-mobile
test-mobile: generate ## [Test] Run the iOS unit tests on an iPhone and then an iPad simulator
	scripts/with-locks.sh heavy -- $(MAKE) test-mobile-unlocked

.PHONY: test-mobile-unlocked
test-mobile-unlocked: MOBILE_SCHEME = PestoMobileCITests
test-mobile-unlocked:
	$(XCODEBUILD_MOBILE) -destination 'platform=iOS Simulator,name=$(IPHONE_SIMULATOR)' test
	$(XCODEBUILD_MOBILE) -destination 'platform=iOS Simulator,name=$(IPAD_SIMULATOR)' test

.PHONY: test-mobile-ui
test-mobile-ui: generate ## [Test] Run the iOS UI smoke tests on an iPhone and then an iPad simulator, one at a time
	scripts/with-locks.sh heavy -- $(MAKE) test-mobile-ui-unlocked

.PHONY: test-mobile-ui-unlocked
test-mobile-ui-unlocked:
	$(XCODEBUILD_MOBILE) -destination 'platform=iOS Simulator,name=$(IPHONE_SIMULATOR)' -only-testing:PestoMobileUITests test
	$(XCODEBUILD_MOBILE) -destination 'platform=iOS Simulator,name=$(IPAD_SIMULATOR)' -only-testing:PestoMobileUITests test

.PHONY: test
test: generate ## [Test] Run integration tests via xcodebuild (snapshot + UI tests skipped)
	-@caffeinate -u -t 3
	scripts/with-locks.sh heavy screen -- caffeinate -dis env $(XCODEBUILD) \
		-skip-testing:PestoSnapshotTests \
		-skip-testing:PestoUITests \
		test

.PHONY: test-snapshots
test-snapshots: generate ## [Test] Record/verify snapshot baselines (only on the macOS in Tests/PestoSnapshotTests/baseline-macos; run locally)
	scripts/with-locks.sh heavy screen -- $(MAKE) test-snapshots-unlocked

.PHONY: test-snapshots-unlocked
test-snapshots-unlocked:
	@scripts/snapshot-os.sh || { [ "$$PESTO_SNAPSHOT_OS_OVERRIDE" = 1 ] || { echo "Run on the recorded macOS, or re-record on this one with PESTO_SNAPSHOT_OS_OVERRIDE=1 and update baseline-macos"; exit 1; }; }
	DEVELOPER_DIR=$(DEVELOPER_DIR) xcodebuild \
		-project Pesto.xcodeproj \
		-scheme PestoSnapshotTests \
		-configuration Debug \
		-destination 'platform=macOS' \
		-derivedDataPath $(BUILD_DIR) \
		CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
		test

.PHONY: test-ui
test-ui: generate ## [Test] Run XCUITest flows (PestoUITests target)
	-@caffeinate -u -t 3
	scripts/with-locks.sh heavy screen -- caffeinate -dis env $(XCODEBUILD) $(UI_SIGNING) -only-testing:PestoUITests test

.PHONY: lint
lint: ## [Develop] Check formatting (swiftformat) and lint (swiftlint --strict)
	swiftformat --lint --cache ignore .
	DEVELOPER_DIR=$(DEVELOPER_DIR) swiftlint --strict

.PHONY: lint-analyze
lint-analyze: generate ## [Develop] Find unused imports (a full Debug build first, so it is not part of the gate)
	$(XCODEBUILD) clean build > .build/lint-analyze.log 2>&1
	DEVELOPER_DIR=$(DEVELOPER_DIR) swiftlint analyze --strict --compiler-log-path .build/lint-analyze.log

.PHONY: format
format: ## [Develop] Auto-format all Swift sources with swiftformat
	swiftformat .

.PHONY: check-release-placeholders
check-release-placeholders:
	@if grep -q "REPLACE_WITH_EDDSA_PUBLIC_KEY\|YOUR_APPCAST_URL" Sources/Resources/Info.plist; then \
		echo "error: Info.plist still contains placeholder values. Run generate_keys and set SUFeedURL before archiving."; \
		exit 1; \
	fi

.PHONY: require-team
require-team:
	@echo "$(APPLE_TEAM_ID)" | grep -Eq '^[A-Z0-9]{10}$$' || { \
		echo "error: APPLE_TEAM_ID is '$(APPLE_TEAM_ID)'. Install the Developer ID Application certificate or pass APPLE_TEAM_ID=XXXXXXXXXX."; \
		exit 1; \
	}

.PHONY: check-verify-receipt
check-verify-receipt:
	scripts/check-verify-receipt.sh

# The widget's profile only ever comes with the sync profile: the app's half of the widget is in PestoSyncWidget.entitlements.
.PHONY: check-widget-profile
check-widget-profile:
	@if [ -n "$(WIDGET_PROFILE)" ] && [ -z "$(SYNC_PROFILE)" ]; then \
		echo "error: WIDGET_PROFILE needs SYNC_PROFILE too (docs/release.md, \"The Mac widget\")."; exit 1; \
	fi

.PHONY: archive
archive: check-widget-profile check-verify-receipt check-release-placeholders require-team generate ## [Release] Build a release archive (requires Developer ID certificate and a passing 'make verify' receipt)
	DEVELOPER_DIR=$(DEVELOPER_DIR) xcodebuild \
		-project Pesto.xcodeproj \
		-scheme Pesto \
		-configuration Release \
		-destination 'platform=macOS' \
		-archivePath $(ARCHIVE_PATH) \
		DEVELOPMENT_TEAM=$(APPLE_TEAM_ID) \
		$(RELEASE_SIGNING) \
		archive

.PHONY: export
export: archive ## [Release] Export and sign the archive for Developer ID distribution
	scripts/render-export-options.sh "$(APPLE_TEAM_ID)" $(BUILD_DIR)/exportOptions.plist "$(SYNC_PROFILE)" "$(WIDGET_PROFILE)"
	DEVELOPER_DIR=$(DEVELOPER_DIR) xcodebuild \
		-exportArchive \
		-archivePath $(ARCHIVE_PATH) \
		-exportPath $(EXPORT_PATH) \
		-exportOptionsPlist $(BUILD_DIR)/exportOptions.plist
	@# A sync or widget build whose entitlements a profile does not authorize would fail to launch or lose iCloud sync: stop here.
	$(if $(SYNC_PROFILE),scripts/check-sync-signing.sh "$(EXPORT_PATH)/Pesto.app",)
	$(if $(WIDGET_PROFILE),scripts/check-widget-signing.sh "$(EXPORT_PATH)/Pesto.app",)

.PHONY: notarize
notarize: export ## [Release] Notarize, wait for Apple's response, and staple the ticket
	$(MAKE) notarize-app

.PHONY: notarize-app
notarize-app: ## [Release] The notarize step alone, on an app already exported to .build/xcode/export (release.yml's notarize job: no archive, no export)
	ditto -c -k --keepParent $(EXPORT_PATH)/Pesto.app $(EXPORT_PATH)/Pesto.app.zip
	xcrun notarytool submit $(EXPORT_PATH)/Pesto.app.zip \
		--keychain-profile pesto-notarytool \
		--wait
	xcrun stapler staple $(EXPORT_PATH)/Pesto.app
	spctl --assess --type execute --verbose $(EXPORT_PATH)/Pesto.app

VERSION = $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' $(EXPORT_PATH)/Pesto.app/Contents/Info.plist 2>/dev/null)
DMG      = $(EXPORT_PATH)/Pesto-$(VERSION).dmg
SIGN_ID ?= Developer ID Application

.PHONY: dmg
dmg: notarize ## [Release] Package the notarized app into a signed, notarized, stapled DMG (the file Sparkle serves)
	$(MAKE) dmg-package

.PHONY: dmg-package
dmg-package: ## [Release] The DMG step alone, on an app already notarized and stapled in .build/xcode/export (release.yml's notarize job)
	rm -f $(EXPORT_PATH)/Pesto-*.dmg $(EXPORT_PATH)/Pesto-*.dmg.sha256
	scripts/make-dmg.sh $(EXPORT_PATH)/Pesto.app $(DMG)
	codesign --force --sign "$(SIGN_ID)" --timestamp $(DMG)
	xcrun notarytool submit $(DMG) --keychain-profile pesto-notarytool --wait
	xcrun stapler staple $(DMG)
	spctl --assess --type open --context context:primary-signature --verbose $(DMG)
	(cd $(EXPORT_PATH) && shasum -a 256 Pesto-$(VERSION).dmg > Pesto-$(VERSION).dmg.sha256)

.PHONY: release-check
release-check: ## [Release] Build the Release configuration unsigned, ad-hoc sign it with the hardened runtime and verify the bundle
	scripts/check-release-build.sh

.PHONY: release-unsigned
release-unsigned: generate ## [Release] Build Release, sign it with "Pesto Release" (no hardened runtime), write .build/release-unsigned/Pesto-<version>.dmg and its .sha256
	PESTO_RELEASE_IDENTITY="$(RELEASE_SIGN_IDENTITY)" scripts/release-unsigned.sh

.PHONY: bench-latency
bench-latency: ## [Benchmarks] Measure paste and copy latency per kind of clip with a real target app; uses the real clipboard (restored), Mac left alone
	scripts/bench-latency.sh

.PHONY: bench-undo
bench-undo: generate ## [Benchmarks] Measure what Undo costs over a 5,000-clip store (recording, restoring, edits, the full stack's memory); prints PERF lines and fails over budget
	scripts/with-locks.sh heavy screen -- $(MAKE) bench-undo-unlocked

.PHONY: bench-undo-unlocked
bench-undo-unlocked:
	@mkdir -p $(BUILD_DIR)
	caffeinate -dis env $(XCODEBUILD) \
		-only-testing:PestoTests/UndoPerformanceTests \
		-only-testing:PestoTests/UndoHistoryMemoryTests \
		test 2>&1 | tee $(BUILD_DIR)/bench-undo.log | grep -E "PERF|error:|Test Case .*(passed|failed)|TEST (SUCCEEDED|FAILED)"

.PHONY: bench-sync
bench-sync: ## [Benchmarks] Measure what sync costs over 5,000 clips (a copy with it off and on, the first send and receive, an idle pass); prints PERF lines and fails over budget
	scripts/with-locks.sh heavy -- $(MAKE) bench-sync-unlocked

.PHONY: bench-sync-unlocked
bench-sync-unlocked:
	@mkdir -p $(BUILD_DIR)
	env DEVELOPER_DIR=$(DEVELOPER_DIR) PESTO_SYNC_PERF_CLIPS=5000 swift test --filter SyncPerformanceTests 2>&1 | tee $(BUILD_DIR)/bench-sync.log | grep -E "PERF|error:|Test run with|✘"

.PHONY: bench-shelf
bench-shelf: ## [Benchmarks] Measure an arrow press, a held arrow and a collection switch (commit time, view bodies run, link previews on, stubbed) on an imported-shaped history; the Mac must be unlocked
	scripts/bench-shelf.sh

.PHONY: bench-scroll
bench-scroll: ## [Benchmarks] Measure shelf scrolling (hitches) on a mixed history and a long text history; the Mac must be unlocked
	scripts/bench-scroll.sh

.PHONY: bench-sustained
bench-sustained: ## [Benchmarks] Measure sustained ultra-fast one-way scrolling across 5,000 complicated clips (Q1..Q4 cadence + RAM); the Mac must be unlocked
	scripts/bench-sustained.sh

.PHONY: bench-ios-device
bench-ios-device: ## [Benchmarks] Run isolated Profile (-O) smoothness & hitch benchmarks on a connected physical iPhone/iPad (DEVICE="name" or DEVICE_ID=<udid>; TRACE=1 records Animation Hitches)
	scripts/bench-ios-device.sh

.PHONY: soak-memory
soak-memory: ## [Benchmarks] Run multi-cycle Profile soak test (footprint < 150 MB, 0 leaks, flat slope, MallocLargeCache=0)
	scripts/soak-memory.sh

.PHONY: bench-ci
bench-ci: ## [Benchmarks] Run headless CPU, memory, and latency benchmarks and check scripts/bench-thresholds.json
	scripts/bench-ci.sh

.PHONY: check-flash
check-flash: ## [Test] Capture OverlayPanel at 120 Hz while cycling collections (⌘]/⌘[) to catch blank/stale frames
	scripts/check-collection-switch-flash.sh

.PHONY: test-drag-hover
test-drag-hover: ## [Test] Run standalone CGEvent + AXObserver drag-and-hover suite against Profile build
	scripts/drag-and-hover/run.sh

.PHONY: test-virtual-display
test-virtual-display: ## [Test] Run CGVirtualDisplay multi-screen, notch, Stage Manager, and menu-bar contrast suite
	scripts/virtual-display/run.sh

.PHONY: test-multi-app
test-multi-app: ## [Test] Run multi-app live paste, Paste As…, entry-point, snippet, and drag suite
	scripts/multi-app/run.sh

.PHONY: test-sleep-paste
test-sleep-paste: ## [Test] Verify zero paste on sleep/wake via pmset schedule wake + sleepnow
	scripts/test-sleep-paste.sh

.PHONY: test-real-paste-import
test-real-paste-import: ## [Test] Stress-test Paste.app import against an isolated PESTO_REAL_PASTE_DB fixture
	scripts/test-real-paste-import.sh

.PHONY: test-voiceover
test-voiceover: ## [Test] Run live VoiceOver.sdef osascript announcement sweep on OverlayPanel
	scripts/test-voiceover.sh

.PHONY: dmg-preview
dmg-preview: generate ## [Release] Build an unsigned installer disk image from a Release build, and open it to look at its window (.build/Pesto-preview.dmg)
	DEVELOPER_DIR=$(DEVELOPER_DIR) xcodebuild -project Pesto.xcodeproj -scheme Pesto -configuration Release \
		-destination 'platform=macOS' -derivedDataPath $(RELEASE_BUILD_DIR) \
		CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
	rm -rf "$(RELEASE_APP)"/Contents/PlugIns/*.xctest "$(RELEASE_APP)"/Contents/PlugIns/*.xctest.dSYM
	scripts/make-dmg.sh "$(RELEASE_APP)" .build/Pesto-preview.dmg
	open .build/Pesto-preview.dmg

.PHONY: release-cask
release-cask: ## [Release] After the appcast is live: run the Homebrew tap's bump workflow now and print its pull request (scripts/bump-cask.sh)
	scripts/bump-cask.sh

.PHONY: release
release: dmg ## [Release] Full release pipeline: archive → export → notarize app → DMG → notarize + staple DMG
	@echo "✓ $(DMG) ready. Next: docs/release.md (sign the appcast item, publish)."

.PHONY: publish-release
publish-release: ## [Release] Run checks and package the release DMG
	scripts/publish-release.sh


.PHONY: build-cli
build-cli: ## [Develop] Build the pesto CLI via SPM
	DEVELOPER_DIR=$(DEVELOPER_DIR) swift build --product PestoCLI

.PHONY: verify-download
verify-download: ## [Release] Check a downloaded DMG in seconds: SHA-256 against its .sha256 file, signature and Team ID, Gatekeeper, stapled tickets; DMG=~/Downloads/Pesto-<version>.dmg
	scripts/verify-download.sh "$(DMG)"

.PHONY: install-cli
install-cli: build-cli ## [Develop] Build and link the pesto CLI into /usr/local/bin, or ~/.local/bin when that cannot be written
	.build/debug/PestoCLI install
	@echo "Installed pesto CLI → /usr/local/bin/pesto"

.PHONY: logs
logs: ## [Develop] Stream Pesto's log output; CATEGORY=paste narrows it to one logger category
	log stream --predicate 'subsystem == "net.copypesto.pesto"$(if $(CATEGORY), AND category == "$(CATEGORY)")' --level debug --color always

.PHONY: reset-dev-state
reset-dev-state: require-dev-reset ## [Maintenance] Clear all macOS dev-state pollution for net.copypesto.pesto — TCC, UserDefaults, stale bundles, menu-bar registry
	@echo "→ Killing any running Pesto processes…"
	-@killall Pesto 2>/dev/null; true
	@echo "→ Resetting TCC entries for net.copypesto.pesto (Accessibility, AppleEvents, etc.)…"
	-@tccutil reset All net.copypesto.pesto 2>/dev/null; true
	@echo "→ Clearing preferences…"
	-@defaults delete net.copypesto.pesto 2>/dev/null; true
	@echo "→ Removing app-state directories…"
	-@rm -rf ~/Library/Caches/net.copypesto.pesto 2>/dev/null
	-@rm -rf ~/Library/HTTPStorages/net.copypesto.pesto 2>/dev/null
	-@rm -rf ~/Library/Saved\ Application\ State/net.copypesto.pesto.savedState 2>/dev/null
	@echo "→ Looking for stale Pesto.app bundles outside this project…"
	@stale="$$(find ~/Applications /Applications -maxdepth 2 -name "Pesto.app" 2>/dev/null | grep -v "$(PWD)" || true)"; \
		if [ -n "$$stale" ]; then \
			echo "$$stale"; \
			echo ""; \
			echo "  Stale bundles listed above. Remove them manually if any are unwanted —"; \
			echo "  duplicate signed copies are a common source of menu-bar ghost entries."; \
			echo ""; \
		else \
			echo "  (none found — good)"; \
		fi
	@echo "→ Restarting Control Center to force menu-bar registry refresh…"
	-@killall ControlCenter 2>/dev/null; true
	@echo ""
	@echo "✓ Dev state reset."
	@echo ""
	@echo "  Next steps:"
	@echo "  1. Run 'make setup-signing' if you haven't already."
	@echo "  2. Run 'make run' — Pesto will prompt for Accessibility once."
	@echo "  3. Grant Accessibility in System Settings → Privacy & Security."
	@echo ""

.PHONY: doctor
doctor: ## [Develop] Print dev-environment diagnostics — signing identity, CDHash, Accessibility grant, a few preferences
	@echo "Pesto dev-environment diagnostics"
	@echo "================================="
	@echo ""
	@echo "→ Signing identity"
	@if security find-identity -v -p codesigning 2>/dev/null | grep -q "$(DEV_SIGN_IDENTITY)"; then \
		echo "  ✓ '$(DEV_SIGN_IDENTITY)' cert present"; \
	else \
		echo "  ✗ '$(DEV_SIGN_IDENTITY)' cert MISSING — run 'make setup-signing'"; \
	fi
	@echo ""
	@echo "→ Last-built bundle"
	@if [ -d "$(APP)" ]; then \
		echo "  Path: $(APP)"; \
		echo "  CDHash:"; \
		codesign -dvvv "$(APP)" 2>&1 | grep -E 'CDHash|TeamIdentifier|Identifier=' | sed 's/^/    /'; \
	else \
		echo "  (no build yet — run 'make build')"; \
	fi
	@echo ""
	@echo "→ Accessibility permission for current bundle"
	@if [ -d "$(APP)" ]; then \
		BID=$$(defaults read "$(APP)/Contents/Info" CFBundleIdentifier 2>/dev/null); \
		echo "  Bundle ID: $$BID"; \
		echo "  (AX grant is per-CDHash; if you see permission prompts on every run, signing is unstable)"; \
	fi
	@echo ""
	@echo "→ A few preferences"
	@echo "  showMenuBarIcon:       $$(defaults read net.copypesto.pesto showMenuBarIcon 2>/dev/null || echo '<unset, defaults to true>')"
	@echo "  appearanceMode:        $$(defaults read net.copypesto.pesto appearanceMode 2>/dev/null || echo '<unset, defaults to system>')"
	@echo "  appTheme:              $$(defaults read net.copypesto.pesto appTheme 2>/dev/null || echo '<unset, defaults to basil>')"
	@echo ""
	@echo "→ Running Pesto processes"
	@pgrep -lf Pesto.app 2>/dev/null | sed 's/^/  /' || echo "  (none)"
	@echo ""
	@echo "→ Stale Pesto.app bundles (outside this project)"
	@find ~/Applications /Applications -maxdepth 2 -name "Pesto.app" 2>/dev/null \
		| grep -v "$(PWD)" | sed 's/^/  /' || true
	@echo ""
	@echo "If something looks wrong, run 'PESTO_DEV_RESET=1 make reset-dev-state' (it deletes this Mac's Pesto preferences)."

.PHONY: audit-converge
audit-converge: ## [Test] Audit working tree and git diff against SDD invariants (scripts/audit-converge.py)
	scripts/audit-converge.py

.PHONY: review-grid
review-grid: ## [Test] Build scoped multi-agent review grid and run static diff guards (scripts/review_grid.py)
	python3 scripts/review_grid.py --base origin/main --check

.PHONY: verify
verify: ## [Test] Full gate: lint, Core tests, build, hosted + UI tests, screenshots (scripts/verify.sh; about an hour with the UI tests)
	scripts/verify.sh

.PHONY: verify-since-pass
verify-since-pass: ## [Test] Full gate without the steps that no change since the last whole pass can reach (scripts/verify.sh --since-pass)
	scripts/verify.sh --since-pass

.PHONY: verify-local
verify-local: ## [Test] Local-only release gate: Mac + iOS UI tests, snapshots and memory budget (scripts/verify.sh --local-only)
	scripts/verify.sh --local-only

.PHONY: verify-changed
verify-changed: ## [Test] Lint, Core and hosted tests, plus only the UI suites the changed files can affect (scripts/verify-changed.sh)
	scripts/verify-changed.sh

.PHONY: verify-fast
verify-fast: ## [Test] Lint, Core tests and a Debug build only (scripts/verify.sh --fast)
	scripts/verify.sh --fast

.PHONY: test-cross-platform-sync
test-cross-platform-sync: ## [Test] Live folder sync relay across real Mac, iPhone, and iPad UI builds
	scripts/test-cross-platform-sync.sh

.PHONY: test-icloud-delivery
test-icloud-delivery: ## [Test] Real iCloud Drive delivery & deletion check (requires PESTO_ICLOUD_TEST_ACCOUNT_ACK=1)
	DEVELOPER_DIR="$(DEVELOPER_DIR)" swift build --product SyncPeerTool
	python3 scripts/icloud_delivery_check.py $(ICLOUD_CHECK_ARGS)

.PHONY: clean
clean: ## [Maintenance] Delete local build artifacts (.build/xcode, xcode-release, xcode-profile)
	rm -rf $(BUILD_DIR) .build/xcode-release .build/xcode-profile

.PHONY: clean-caches
clean-caches: ## [Maintenance] Remove Pesto's local .build outputs and Pesto DerivedData caches
	@echo "Cleaning Pesto local build directories and DerivedData caches..."
	rm -rf .build/xcode .build/xcode-release .build/xcode-profile .build/size .build/benchmarks .build/verify
	@for dir in ~/Library/Developer/Xcode/DerivedData/Pesto-*; do \
		[ -d "$$dir" ] || continue; \
		echo "  removing $$dir"; \
		rm -rf "$$dir"; \
	done

.PHONY: prune
prune: ## [Maintenance] List old worktrees and build output that could go (APPLY=1 deletes them)
	python3 scripts/prune.py $(if $(filter 1,$(APPLY)),--apply)

.PHONY: clean-test-defaults
clean-test-defaults: ## [Maintenance] Remove leftover test preference files from ~/Library/Preferences
	scripts/clean-test-defaults.sh

.PHONY: clean-test-keychain
clean-test-keychain: ## [Maintenance] Remove leftover test Keychain items from the login keychain
	scripts/clean-test-keychain.sh --delete

.PHONY: sort-decisions
sort-decisions: ## [Maintenance] Sort decisions/README.md index rows by ADR number (after merge=union)
	python3 scripts/sort-decisions-readme.py

