---
name: fact-check-docs
description: Pre-release and pre-deploy two-way fact-check of README, docs/guide, docs/feature-reference.md, and copypesto-website against shipped code.
---

# Fact-Check Docs (Pre-Release & Pre-Deploy)

Run this read-only audit before every macOS/iOS release (`docs/release.md`) and before any `copypesto-website` deploy that follows app changes.

## Step 1 — Generate the Ground-Truth Packet

```bash
python3 scripts/docs_fact_check_packet.py
```

Pass `--since <tag>` if checking against a specific release tag.

## Step 2 — Two-Way Audit

Inspect the packet and read the changed `Sources/` files and `decisions/` ADRs, then audit **both directions**:

1. **Direction A — Coverage (Code → Docs):**
   - Every user-visible feature, ADR, and `Setting` key added or changed since the last release must be represented in `docs/guide/`, `docs/feature-reference.md`, `README.md` (if headline-worthy), and `copypesto-website` (`/features/`, `/iphone-and-ipad/`, `/privacy/`).
   - Output any missing feature/setting with exact code path and line number.

2. **Direction B — Accuracy (Docs → Code):**
   - Verify every factual claim across `README.md`, `docs/guide/*.md`, `docs/feature-reference.md`, `SECURITY.md`, `CHANGELOG.md`, and `copypesto-website` pages:
     - Setting defaults, names, and UI labels
     - Size/count/retention limits and caps
     - Minimum OS versions (`MACOSX_DEPLOYMENT_TARGET`, `IPHONEOS_DEPLOYMENT_TARGET`)
     - Keyboard, AutoFill, Sync, Backup, and Privacy guarantees
     - Shortcut defaults and importer capabilities
   - Output any false or stale claim with `doc_file:line` vs `code_file:line`.

## Step 3 — Report & Lock In

Group findings by severity:
- `Wrong Claim`
- `Stale Default or Limit`
- `Missing Feature`
- `Website Drift`

For any numeric limit, default, or invariant that could silently regress again, add a permanent assertion to `Tests/PestoRegressionTests/GuideClaimsTests.swift` (app) or `tests/copy-consistency.test.ts` (website).
