# 0085. Settings opens fixed feedback destinations

Status: Accepted; extends the user-open link list in ADR 0005.

## Context

People need a way to send bug reports, feature requests and private security reports from iOS and macOS Settings.

## Decision

Open the project's GitHub bug and feature issue forms and private security advisory form in the system browser from
the corresponding Settings buttons. Contact Support opens a blank message addressed to the project's support mailbox.
The links carry no clip data, diagnostics or device information. `NetworkGuardTests` allows the exact three HTTPS
destinations in `FeedbackLinks.swift`. The set of files allowed to initiate network requests stays the same.

## Consequences

The browser or mail client handles feedback and any sign-in. People decide what to submit and can report security
issues privately.

## Docs affected

- `AGENTS.md`
- `docs/guide/privacy-and-security.md`
