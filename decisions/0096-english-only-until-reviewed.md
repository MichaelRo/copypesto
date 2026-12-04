# 0096. Pesto ships in English only until a native-reviewed language is ready

Status: Accepted

## Context

The String Catalogs held 13 languages, all marked translated. In use they were not good enough. The App Store listing
in Hebrew read badly. In the app some screens showed nothing, some were half English and half Hebrew, and others
were poor translations. Nobody who reads those languages had reviewed them. No earlier ADR governs localization.

## Decision

Release in English only, on every surface: the macOS app, the iPhone and iPad apps and their extensions, the App
Store listing and the website.

- `scripts/park-locales.py` moves every non-English localization out of the three catalogs into
  `localization/parked/<Catalog>.xcstrings`, outside every target. `--restore` merges them back, and park then restore
  reproduces the catalogs byte for byte.
- `LocalizationRoutingTests` fails when a live catalog holds a language other than `en`, and when a parked key no longer
  exists in the live catalog.
- `scripts/upload-app-store-metadata.mjs` uploads only the locales in `ASC_LOCALES` (default `en-US`). The
  `--remove-other-locales` mode lists, and with `CONFIRM=1` deletes, the other localizations of the editable version.
  Running it against App Store Connect is a separate step the maintainer approves.
- A language returns only after a native speaker reviewed it, through a new ADR that supersedes this one.

## Consequences

Every build shows English whatever the device language. The catalogs shrink to the English text. The translations stay
in git history and in `localization/parked/`, so nothing is lost. A new string needs no translation work. Translations
of strings added after parking do not exist, so a restored language needs a new pass.

## Docs affected

- `docs/development.md` (Languages)
- `docs/copy-guide.md`
- `docs/app-store-ios.md`
- `docs/app-store-localizations.md`
