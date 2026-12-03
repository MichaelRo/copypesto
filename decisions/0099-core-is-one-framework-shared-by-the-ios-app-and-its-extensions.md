# 0099. Core is one framework shared by the iOS app and its extensions

Status: Accepted (owner, 2026-12-03)

Amends ADR 0046 (Core is shared, not copied) on how Core is linked on iOS. Nothing else in it changes, and ADR 0005's rule that no extension carries network code is kept.

## Context
The iPhone app showed about 46 MB, more than the Mac app. `PestoCore` was a static library, so each of the app and its four extensions (share, AutoFill, keyboard, widget) carried its own full copy: about 4.5 MB each, stripped, in an unsigned Release archive.

## Decision
- **iOS links one dynamic framework.** `PestoCoreFramework` (Pesto.yml, product `PestoCore.framework`, module `PestoCore`) compiles `Sources/Core`. The app embeds it once in `Pesto.app/Frameworks`; each extension links it without embedding (`embed: false`) and finds it through its `@executable_path/../../Frameworks` run path. It is built with `APPLICATION_EXTENSION_API_ONLY`, so an extension may link it.
- **Networking stays out of it.** `PestoCoreNetworkingLibrary` compiles `Sources/CoreNetworking` as a static library linked by the app alone. `ExtensionBinaryNetworkTests` still scans the extension targets for it, and `scripts/check-ios-size.sh` fails on a network symbol in the framework.
- **The Mac is unchanged.** It still builds Core through `Package.swift` (`PestoCore`, `PestoCoreExtension`, `PestoCoreNetworking`), and `PestoControls` still links `PestoCoreExtension`. One source tree, two ways of building it.
- **A size budget.** `make check-mobile-size` archives the app unsigned and runs `scripts/check-ios-size.sh`: it fails when the bundle is over its budget, when the framework is not exactly once in `Frameworks`, or when an extension binary defines a `PestoCore` symbol of its own.
- **No separate iPhone and iPad builds.** App Store thinning already delivers each device its own half of the icon bitmaps and its own slice.

## Consequences
- The app went from 47.6 MB to 29.0 MB in the unsigned archive (sum of file sizes). The icons (17.6 MB, four icons at three appearances for both idioms) are untouched: they cannot shrink without changing how they look, and an iPhone download already leaves out the iPad half.
- A new iOS target that needs Core depends on `PestoCoreFramework`, never on the package product. A test target compiled with the app links it with `embed: false`.
- The framework is loaded when the extension starts. A dynamic library is mapped, not copied, and is shared by the app and its extensions in memory, but the keyboard's memory limit is a hand check on a device.
- Core types are not `public` across a module boundary any more than before: the app, extensions and tests already imported `PestoCore` as a module.

## Docs affected
- `docs/development.md`, `docs/architecture.md`, `Sources/Mobile/CLAUDE.md`, `decisions/README.md`
