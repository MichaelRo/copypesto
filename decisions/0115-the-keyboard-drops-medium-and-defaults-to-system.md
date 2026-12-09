# 0115. The keyboard drops Medium and defaults to System

Status: Accepted (owner request, 2026-12-09). Amends ADR 0114 on where search matches show. With Medium gone, an
upright iPhone shows them as cards on Large and beside the field on Small and System.

## Context
The iOS keyboard had four sizes, and Medium was the default. On an upright iPhone, Medium is 278 points with two rows
of 88-point cards. System is 260 points with two rows of 79-point cards, the system keyboard's own height. The two
looked almost the same. Because Medium was the default, most people got a keyboard taller than the system's, and the
app behind it moved each time they switched keyboards with the globe key.

## Decision
- **Three sizes:** Small, System and Large, in that order, in Pesto's settings and in the keyboard's own panel
  (`KeyboardSize.allCases`).
- **System is the default** (`Setting.keyboardSize`, `KeyboardModel`, the quick-insert set and its selection).
- **A stored Medium reads as System:** `KeyboardSize(rawValue: "medium")` is `.system`. The setting, the shared
  `keyboard-size.json` record and an older quick-insert set all open as System.
  `migrateQuickInsertSettingsIfNeeded` rewrites the stored setting, so Settings' picker shows a selected row.
- `KeyboardSize.next` goes, because nothing used it.

## Consequences
- `KeyboardSizeStoreTests` and `QuickInsertBatch4ATests` check the three sizes, the default and that Medium reads as
  System. `MobileQuickInsertTests` checks the rewritten setting.
- The keyboard pictures for the App Store and the website show the default size, so they change when retaken.

## Docs affected
`docs/guide/using-pesto.md`, `decisions/README.md`.
