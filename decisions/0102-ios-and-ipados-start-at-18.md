# 0102. iOS and iPadOS start at 18

Status: Accepted (owner, 2026-12-03)

Amends the minimum OS in ADR 0046. Core still ships once as a shared iOS framework (ADR 0099).

## Context

iOS 18 is the earliest release that supports both text AutoFill and Control Center controls. Liquid Glass and
Foundation Models arrived later. The current Xcode SDK builds one app for both device families at the lower minimum.

## Decision

- The app, its four extensions, the embedded Core framework and the test targets all inherit iOS 18.0 from the
  project. SwiftPM declares the same floor for Core.
- On iOS 18, floating controls use native material or an opaque surface under Reduce Transparency. Chips
  use their filled and outlined style. The toolbar and keyboard scroll views use native defaults for effects that
  arrived with iOS 26. The app uses Liquid Glass where available.
- Keep the four Icon Composer sources. Xcode emits flat renditions for older iPhone and iPad releases and
  layered renditions for newer releases. The existing icon names also identify the fallback artwork.
- The Open Pesto control uses an intent in both the app and widget targets. The system foregrounds the app when
  it runs. The intent reads no clip.
- AI actions still need iOS 26 plus Apple Intelligence. Describe Image and picture screening still need iOS 27.
  The bundle identities, app groups, storage and sync formats stay the same.

## Consequences

A current SDK remains necessary to build. The mobile tests check the installed bundle minimum, and the unsigned
device archive checks that the one shared framework and its privacy manifest ship with the app and extensions.

## Docs affected

README, getting-started guide, development and architecture docs, and the website’s platform requirements.
