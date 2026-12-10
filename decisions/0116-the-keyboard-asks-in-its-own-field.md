# 0116. The keyboard asks in its own field: a question becomes filters on the shelf

Status: Proposed (owner choices recorded 2026-12-09, Done and the design settled 2026-12-10, accepted when the
owner merges it). Builds on ADR 0063 (the search page), 0112 (Done keeps the matches under a term chip), 0113 (the measurement), 0114 (one height) and 0058 (Ask on
iOS). Closes ADR 0063's deferral of Ask.

## Context
The December 8 iOS test list said Ask was missing from the keyboard's search. It never shipped there. ADR 0063 put it
off until someone measured whether Apple's on-device model fits in a keyboard extension's memory.

A throwaway probe on
an iPhone 16 Pro (December 9, ADR 0113, not kept) asked "the address I copied last week". The answer took 1046 ms and
gave the keyword "address". The keyboard's footprint went from 33.8 to 34.9 MB, with a 35.3 MB peak, and its headroom
went from 143.2 to 142.1 MB. Memory no longer rules Ask out.

In the app and on the Mac, Ask does not search by meaning. `OnDeviceQueryInterpreter` sends the **question alone** to
the model and gets back filters (`AskPestoQuery`: keywords, kinds, a date range). `FallbackQueryInterpreter` merges
that answer with `RuleBasedQueryInterpreter`'s, and the rules take over when the model is off, unavailable or fails.
The app then filters its history. Nothing of a clip reaches the model.

Search by meaning (`SemanticSearch`) is a
separate feature that needs each clip's sealed vector from the store. The keyboard has no store, only the sealed
quick-insert set (ADR 0051, 0113).

That set already holds what Ask's filters need. Each `QuickInsertEntry` has its kind, its date of last use, its text,
title and recognized text. The keyboard's word search runs over rows that `KeyboardSearchIndex` normalizes once.

## Decision
- **Where.** Ask lives only on the search page, and the person types the question in Pesto's own field (ADR 0063).
  Ask reads no text from the app. Once the field holds words (`AskHeuristic.offersAsk`), an **Ask** control leads the matches.
  It sits inside the match area: the first card in the cards mode, the first pill in the strip and inline modes of
  `KeyboardSearchLayout`. The page and its keys keep the height ADR 0114 gives them. The control is the app's Ask chip,
  sparkles and "Ask". It is plain while the words look like a search, accent-filled once they read like a question
  (`AskHeuristic.looksLikeQuestion`), and a spinner with "Asking…" while it asks (`KeyboardAskControl`). It stays in
  the lead slot while the matches scroll beside it. In the row beside the field, where there is no room for both, it
  replaces "No clips match.". **Only the control asks. Done always means Done**: it
  keeps the word matches under the term chip, as ADR 0112 says, even when they are none. The owner chose this on
  2026-12-10. The alternative was the Mac's Return rule (`AskHeuristic.returnAsks`): Done asks when a question finds
  nothing, with or without the key relabelled Ask. With the control in the match area, asking from Done saves no tap.
  A key whose meaning depends on the text surprises someone who presses Done to close. Ask has no long press
  and no control on the shelf.
- **What it returns: filters, never an answer.** The question becomes an `AskPestoQuery`.
  `KeyboardMenu.entries(keywords:types:range:now:calendar:)` applies it to the set by kind and by date range. The
  edges are the shelf's (`ShelfFilter`): a clip counts from the range's start, and before its end only for Yesterday
  and a chosen range. It takes Model types because `Core/Paste` may not import `Core/Search` (ADR 0007).
  Keywords match as the word search does, label matches first. The page closes, and
  the shelf shows the matches under ADR 0112's term chip. The chip names the filters (`AskPestoQuery.summary`, for
  example Links · past 7 days · “address”) and VoiceOver reads it as "Asked: …".
  When the page closes, VoiceOver says "Filters applied: …", the app's words, or that no filters were found and the
  words' matches are shown. A tap reopens the page with the
  question in the field. The chip's clear button, another chip, hiding the keyboard, the set going away and a pick
  from the page drop it, as for a word search. One value carries both kinds of filter
  (`KeyboardShelfFilter` in the keyboard target: words, or a question with its query) and replaces
  `KeyboardModel.shelfFilter: String?`. An answer that arrives after the page closed changes nothing.
  ADR 0112's lifecycle stays one lifecycle. A question that yields neither filters nor keywords searches its words
  as typed.
- **Without the model, the rules answer**, as in the app (ADR 0058). Ask works with Apple Intelligence off and on iOS
  18 to 25. It also works on a device that cannot run the model, and when the model fails. The keyboard cannot read Pesto's
  settings, so the set carries the person's switch: `QuickInsertSet.asksWithModel`, written from
  `Setting.appleIntelligenceEnabled`. A set written before this change decodes as false. The keyboard runs the model
  only when that flag is on and `AIAvailability.system` says the model is available. The rules read English. With no
  model, a question in another layout becomes keywords only, which is the plain word search. The model reads the
  languages Apple's model supports.
- **When there is nothing to ask.** With no set (restricted, unavailable, or emptied by the History Lock, ADR 0055)
  there is no search key, and so no Ask. Being offline changes nothing, because all of Ask runs on the device.
- **Privacy** (`AGENTS.md` security invariants 1, 2 and 4). Only the question goes to Apple's on-device model: at most
  64 characters, typed in Pesto's field. No clip text, title, recognized text or source goes to it, and nothing goes
  to any network. Matching runs on the set, which already leaves out secrets and hidden, pending, flagged and
  expiring clips (`ShortcutClipSearch.isOfferedOutsidePesto`). The question and its filters stay in memory. Nothing
  is logged or written. `KeyboardSearchTests`' scan grows to check that the interpreter's input comes only from
  `KeyboardQuery`.
- **Lifetime.** Each question gets its own `LanguageModelSession`, as in the app. The keyboard cancels it when the
  field changes, when the page closes and when the keyboard hides. A generation number drops an answer that arrives
  after any of these. The page does not prewarm the model when it opens. Prewarming comes back only if a cold
  first question measures slow.
- **Visual design first.** Claude Design drew three options for the Ask control in each match mode, light and dark,
  with its asking state and the asked term chip. On 2026-12-10 the owner chose option A, where Ask leads the matches. The asked chip shows sparkles where the word chip shows a magnifying glass.
- **Built after the keyboard PRs merge.** This needs #353, #356 and #357 (the model's filter, the term chip, the page
  and its layout) and #354 (`KeyboardSearchIndex`). All four merge to `main` first, with no integration branch.

## Build order
1. Core matching. `KeyboardMenu.entries(keywords:types:range:now:calendar:)`, and `KeyboardShelfFilter`.
   Tests cover each filter alone and combined, range edges at midnight and at seven days, empty keywords, no match,
   and Hebrew normalization kept. The existing Done, reopen, clear and hide tests pass unchanged for words.
2. The set's `asksWithModel`. Tests cover encoding, an old set decoding as false (`QuickInsertEnvelopeTests`), and a
   rewritten set when the switch flips.
3. The `KeyboardAsk` state machine. States: idle, asking (generation), applied (query). An edit, a close, a hide, the
   set going away or a pick returns it to idle. Invariants: a stale generation never applies, nothing applies after a
   hide or once the set is gone, and an applied query always produces the term chip. Tests use a fake
   `QueryInterpreting`. Two planted defects (no generation check, no cancel on hide) must each fail a test.
4. The keyboard's views, following the design. Tests: `KeyboardSearchTests`, `KeyboardRenderingTests` for every mode,
   light and dark, and the asking state, and `KeyboardSearchMetricsTests` unchanged.
5. Measurement and docs. One signpost interval named "Ask" (`PerfSignposts.ask`), from the tap until the filters
   apply or something drops the question. It is set in `KeyboardModel`, because Core/Search may not reach
   Core/Runtime. It is local and carries no content. A hand check on an iPhone and an iPad asks a cold and a warm
   question at the largest set (ADR 0113), reads memory in Xcode's gauge, and tries the switch off and iOS 18 (the
   steps are in `docs/testing.md`). Then this record becomes Accepted.

## Consequences
- The December 8 gap closes with the app's own Ask and its own words. The keyboard reuses `FallbackQueryInterpreter`,
  `AskPestoQuery` and `AskHeuristic` unchanged.
- Cost: about one second for a warm question (a cold one is not yet measured) and about 1.1 MB more memory while it
  runs. The Ask control shows progress, and the word matches stay on screen meanwhile. If iOS ends the keyboard under
  memory pressure, nothing is lost: the question was only in memory.
- No probe code remains. To measure memory and time again, use the signpost and the hand check in
  `docs/testing.md`.
- Search by meaning stays out of the keyboard. It would need the clips' vectors in the set, which would cost memory
  and sealed bytes, and would need its own record.

## Docs affected
`AGENTS.md` (security invariant 1: where Ask runs), `Sources/Mobile/CLAUDE.md`, `docs/guide/iphone-and-ipad.md`,
`docs/guide/privacy-and-security.md`, `docs/design/ios-keyboard.md`, `docs/testing.md`, `decisions/README.md`, and
ADR 0063's status line once this is accepted.
