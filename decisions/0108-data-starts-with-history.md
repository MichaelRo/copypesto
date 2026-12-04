# 0108. Data starts with History

Status: Accepted

## Context

History controls apply as soon as Pesto keeps clips. Backup and Sync are optional and each has its own setup.

## Decision

Start the Data form with History, followed by the adjacent Backup and Sync cards from ADR 0022.

## Consequences

History is the first group when someone opens Data. Backup and Sync remain together beneath it.

## Docs affected

- `docs/guide/settings.md`
- `docs/images/settings-data.png` and its website companion
