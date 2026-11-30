# 0084. Use iOS privacy redaction in Lock Screen widgets

Status: Accepted. Supersedes the widget disclosure choice in ADR 0065.

## Context

WidgetKit lets the device owner control access to private widget content while locked. A second switch in each widget
made the preview hard to discover.

## Decision

Use the existing widget kind, source and tap choices. Keep the legacy disclosure parameter in the intent schema for
installed widgets. Omit it from the editor and ignore its value. Mark a real clip preview privacy-sensitive. For
WidgetKit’s privacy or placeholder state, render generic content with no clip metadata in VoiceOver or clip URL.

The accessory still reads only the sealed widget snapshot. Snapshot protection, eligibility, the content cover, History
Lock and expiry rules continue to apply. Verify redaction and migration for all accessory families on a physical
device before the change ships.

## Consequences

Installed widgets use their existing source and action. The device settings control which clip previews can appear
before unlock. Verify both previous disclosure values during the upgrade check.

## Docs affected

- README.md
- docs/design/ios-library.md
- docs/guide/privacy-and-security.md
- docs/testing.md
