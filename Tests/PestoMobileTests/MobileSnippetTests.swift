// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore
@testable import PestoMobile

extension MobilePasteboardGlobals {
    @Suite("A snippet is filled in before it is copied, and a text clip can become one")
    @MainActor
    struct MobileSnippetTests {
        private func snippet(_ library: MobileTestLibrary, _ text: String) async throws -> ClipboardItem {
            let item = try await library.add(text)
            _ = try await library.service.togglePinned(id: item.id)
            try await library.refreshed()
            return try #require(library.store.item(for: item.id))
        }

        @Test("a snippet with a field asks first and copies nothing until the sheet answers")
        func whenSnippetAsks_thenTheSheetIsRequested() async throws {
            let library = try await MobileTestLibrary()
            let item = try await snippet(library, "Dear {{input:Name}}, today is {{isodate}}")

            #expect(!library.state.copy(item))
            let request = try #require(library.state.pendingFill)
            #expect(request.id == item.id)
            #expect(request.plan.fields.map(\.label) == ["Name"])

            var fills = request.initial
            fills.values["Name"] = "Ana"
            #expect(library.state.copyFilled(request, fills: fills, pastedClipboard: ""))
            let copied = try #require(AppPasteboard.general.string)
            #expect(copied.hasPrefix("Dear Ana, today is 20"))
            #expect(library.state.pendingFill == nil)
        }

        @Test("a snippet of dates and IDs copies at once, expanded")
        func whenSnippetFillsItself_thenItCopiesAtOnce() async throws {
            let library = try await MobileTestLibrary()
            let item = try await snippet(library, "Ref {{isodate}}")

            #expect(library.state.copy(item))
            #expect(library.state.pendingFill == nil)
            #expect(try #require(AppPasteboard.general.string).hasPrefix("Ref 20"))
        }

        @Test("an unpinned clip with braces is plain text and copies as it is")
        func whenNotPinned_thenItIsNotASnippet() async throws {
            let library = try await MobileTestLibrary()
            let item = try await library.add("{{input:Name}}")

            #expect(library.state.copy(item))
            #expect(AppPasteboard.general.string == "{{input:Name}}")
        }

        @Test("the clipboard placeholder is filled from what the sheet pasted, not from the clipboard")
        func whenClipboardPlaceholder_thenOnlyThePastedTextIsUsed() async throws {
            let library = try await MobileTestLibrary()
            let item = try await snippet(library, "Re: {{clipboard}}")
            AppPasteboard.general.string = "secret on the board"

            #expect(!library.state.copy(item))
            let request = try #require(library.state.pendingFill)
            #expect(request.plan.usesClipboard)
            library.state.copyFilled(request, fills: request.initial, pastedClipboard: "invoice 7")
            #expect(AppPasteboard.general.string == "Re: invoice 7")
        }

        @Test("a filled-in value is remembered for next time, and a secret-looking one is not")
        func whenCopiedFilled_thenTheValuesAreRemembered() async throws {
            let library = try await MobileTestLibrary()
            let item = try await snippet(library, "Hi {{input:Name}} {{input:Key}}")
            #expect(!library.state.copy(item))
            let request = try #require(library.state.pendingFill)
            var fills = request.initial
            fills.values["Name"] = "Ana"
            fills.values["Key"] = "ghp_8fK2mQ9xLr4TzW7nB1vC6yH3sJ5dE0aGpU2i"
            library.state.copyFilled(request, fills: fills, pastedClipboard: "")
            await library.service.waitForBackgroundWork()
            try await Task.sleep(for: .milliseconds(300))
            try await library.refreshed()

            let again = try #require(library.store.item(for: item.id))
            #expect(again.metadata.fieldMemory?["Name"] == "Ana")
            #expect(again.metadata.fieldMemory?["Key"] == nil)
            #expect(!library.state.copy(again))
            #expect(library.state.pendingFill?.initial.values["Name"] == "Ana")
        }

        private func ana() -> NSRange {
            NSRange(location: 6, length: 3)
        }

        @Test("Make Question turns a clip into a snippet in one write named by the model, and one Undo takes it back")
        func whenQuestionMade_thenTheSameClipBecomesASnippet() async throws {
            let library = try await MobileTestLibrary()
            library.state.aiAvailability = { .available }
            library.state.questionNamer = { _, _ in "First name." }
            let item = try await library.add("Hello Ana, welcome")
            #expect(library.state.canMakeSnippet(item))

            let made = try #require(await library.state.makeQuestion(
                in: item, text: "Hello Ana, welcome", revision: item.contentHash, selection: ana(),
                isStillAsked: { true }
            ))

            try await library.refreshed()
            let snippet = try #require(library.store.item(for: item.id))
            #expect(library.store.items.count == 1, "the clip becomes the snippet; no copy is left beside it")
            #expect(snippet.isPinned)
            #expect(snippet.isTemplate)
            let text = try #require(ClipContent.of(snippet)?.plainText)
            #expect(text == made.text)
            let field = try #require(FillInParser.fields(in: text).first)
            #expect(field.label == "First name")
            #expect(field.defaultValue == "Ana", "the selected words are the starting value, never the name")
            #expect((text as NSString).substring(with: made.nameRange) == "First name")
            #expect(library.state.undoOffer == .makeSnippet)

            await library.state.undo()
            try await library.refreshed()
            let undone = try #require(library.store.item(for: item.id))
            #expect(!undone.isPinned)
            #expect(ClipContent.of(undone)?.plainText == "Hello Ana, welcome")
        }

        @Test("Make Snippet on a card being typed into leaves no draft, so leaving the card saves nothing more")
        func whenMadeWhileTyping_thenNoDraftIsLeftBehind() async throws {
            let library = try await MobileTestLibrary()
            library.state.aiAvailability = { .unavailable(.turnedOff) }
            let item = try await library.add("Hello Ana")
            let model = LibraryModel()
            library.state.connectTextEdits(to: model)
            model.open(item.id)
            model.type("Hello Ana, welcome", in: item.id, original: "Hello Ana", revision: item.contentHash)

            let made = try #require(await library.state.makeQuestion(
                of: item, stored: "Hello Ana", selection: ana(), in: model
            ))

            #expect(model.textEdit == nil, "the conversion wrote the draft")
            model.finishTextEdit()
            await library.state.pendingTextEditSave?.value
            try await library.refreshed()
            #expect(library.state.notice == nil, "nothing is saved over the old revision")
            #expect(try ClipContent.of(#require(library.store.item(for: item.id)))?.plainText == made.text)
        }

        @Test("a Make Snippet that writes nothing keeps what was typed")
        func whenConversionRefused_thenTheDraftStays() async throws {
            let library = try await MobileTestLibrary()
            library.state.aiAvailability = { .unavailable(.turnedOff) }
            let item = try await library.add("Hello Ana")
            let model = LibraryModel()
            library.state.connectTextEdits(to: model)
            model.type("Hello Ana, welcome", in: item.id, original: "Hello Ana", revision: "older")

            let made = await library.state.makeQuestion(of: item, stored: "Hello Ana", selection: ana(), in: model)

            #expect(made == nil)
            #expect(model.textEdit?.draft == "Hello Ana, welcome")
        }

        @Test("without the model a question is named for what was selected, else plainly")
        func whenModelUnavailable_thenTheQuestionIsNamedWithoutIt() async throws {
            let library = try await MobileTestLibrary()
            library.state.aiAvailability = { .unavailable(.turnedOff) }
            library.state.questionNamer = { _, _ in Issue.record("the model must not be asked")
                return "x"
            }
            let item = try await library.add("Hello Ana, welcome")

            let made = try #require(await library.state.makeQuestion(
                in: item, text: "Hello Ana, welcome", revision: item.contentHash, selection: ana(),
                isStillAsked: { true }
            ))

            #expect(FillInParser.fields(in: made.text).first?.label == "question")
        }

        @Test("in a snippet Make Question changes only the draft; the save is the card's")
        func whenSnippet_thenMakeQuestionWritesNothing() async throws {
            let library = try await MobileTestLibrary()
            library.state.aiAvailability = { .unavailable(.turnedOff) }
            let item = try await snippet(library, "Hello Ana, it is {{date}}")
            let before = item.contentHash

            let made = try #require(await library.state.makeQuestion(
                in: item, text: "Hello Ana, it is {{date}}", revision: before, selection: ana(),
                isStillAsked: { true }
            ))

            #expect(made.text.hasPrefix("Hello {{input:question"))
            try await library.refreshed()
            #expect(library.store.item(for: item.id)?.contentHash == before)
            #expect(library.state.undoOffer == nil)
        }

        @Test("a clip changed since its card was drawn, or a draft typed while the model answered, makes nothing")
        func whenStaleOrRetyped_thenNothingIsMade() async throws {
            let library = try await MobileTestLibrary()
            library.state.aiAvailability = { .unavailable(.turnedOff) }
            let item = try await library.add("Hello Ana, welcome")

            let stale = await library.state.makeQuestion(
                in: item, text: "Hello Ana, welcome", revision: "an older revision", selection: ana(),
                isStillAsked: { true }
            )
            let retyped = await library.state.makeQuestion(
                in: item, text: "Hello Ana, welcome", revision: item.contentHash, selection: ana(),
                isStillAsked: { false }
            )

            #expect(stale == nil)
            #expect(retyped == nil)
            #expect(library.state.notice?.isProblem == true)
            try await library.refreshed()
            let kept = try #require(library.store.item(for: item.id))
            #expect(!kept.isPinned)
            #expect(ClipContent.of(kept)?.plainText == "Hello Ana, welcome")
        }

        @Test("a selection that touches a question is refused and said")
        func whenSelectionTouchesAToken_thenRefused() async throws {
            let library = try await MobileTestLibrary()
            let item = try await snippet(library, "Hi {{input:Name}}")

            let made = await library.state.makeQuestion(
                in: item, text: "Hi {{input:Name}}", revision: item.contentHash,
                selection: NSRange(location: 5, length: 3), isStillAsked: { true }
            )

            #expect(made == nil)
            #expect(library.state.notice?.isProblem == true)
        }

        @Test("while the history is locked nothing is made a snippet")
        func whenLocked_thenTheClipIsLeftAlone() async throws {
            let lock = MobileHistoryLock(
                authenticator: StubUserAuthenticator(available: true, grants: true), grace: AuthenticationGrace(),
                isEnabled: { true }
            )
            let library = try await MobileTestLibrary(lock: lock)
            await library.state.unlockHistory()
            let item = try await library.add("Hi Ana")
            library.state.lockHistory()
            #expect(library.state.isHistoryLockedNow())

            let made = await library.state.makeQuestion(
                in: item, text: "Hi Ana", revision: item.contentHash, selection: NSRange(location: 3, length: 3),
                isStillAsked: { true }
            )

            #expect(made == nil)
            await library.state.unlockHistory()
            try await library.refreshed()
            #expect(try #require(library.store.item(for: item.id)).isPinned == false)
        }

        @Test("a secret is never offered Make Snippet")
        func whenSecret_thenMakeSnippetIsNotOffered() async throws {
            let library = try await MobileTestLibrary()
            try await library.service.ingest(#require(
                ClipCapture.text("sk-ant-api03-EXAMPLEEXAMPLEEXAMPLEEXAMPLE1234567890abcdef")
            ))
            let item = try await library.settle()

            #expect(item.sensitivityRaw != nil)
            #expect(!library.state.canMakeSnippet(item))
        }

        @Test("createSnippet saves a pinned snippet with its title, refreshes the library, and offers Undo")
        func whenSnippetCreated_thenLibraryRefreshesAndUndoIsOffered() async throws {
            let library = try await MobileTestLibrary()

            let created = await library.state.createSnippet(
                title: "Greeting",
                text: "Hello {{input:Name}}, today is {{date}}"
            )

            #expect(created)
            let saved = try #require(library.store.items.first { $0.isTemplate })
            #expect(saved.isPinned)
            #expect(saved.customTitle == "Greeting")
            #expect(ClipContent.of(saved)?.plainText == "Hello {{input:Name}}, today is {{date}}")
            #expect(library.state.undoOffer == .addClips(.snippet, 1))

            await library.state.undo()
            try await library.refreshed()
            #expect(library.store.items.isEmpty)
        }

        @Test("createSnippet refuses empty text")
        func whenCreateSnippetEmpty_thenRefused() async throws {
            let library = try await MobileTestLibrary()

            let created = await library.state.createSnippet(title: "Empty", text: "  \n")

            #expect(!created)
            #expect(library.store.items.isEmpty)
            #expect(library.state.notice?.isProblem == true)
        }

        private func saveDraft(
            _ draft: String, of item: ClipboardItem, stored: String, in library: MobileTestLibrary
        ) async throws {
            let model = LibraryModel()
            library.state.connectTextEdits(to: model)
            model.type(draft, in: item.id, original: stored, revision: item.contentHash)
            model.finishTextEdit()
            await library.state.pendingTextEditSave?.value
            try await library.refreshed()
        }

        @Test("a snippet's text saves in place, {name} becomes a question, and Undo takes it back (ADR 0016)")
        func whenSnippetDraftSaved_thenItIsWrittenInPlace() async throws {
            let library = try await MobileTestLibrary()
            let item = try await snippet(library, "Hi {{input:Name}}")

            try await saveDraft("Hey {Name} on {{isodate}}", of: item, stored: "Hi {{input:Name}}", in: library)

            let saved = try #require(library.store.item(for: item.id))
            #expect(ClipContent.of(saved)?.plainText == "Hey {Name} on {{isodate}}", "a real token keeps braces")
            #expect(saved.isPinned)
            #expect(library.state.undoOffer == .editText)
            #expect(library.state.undoOfferNote == nil)

            await library.state.undo()
            try await library.refreshed()
            #expect(try ClipContent.of(#require(library.store.item(for: item.id)))?.plainText == "Hi {{input:Name}}")
        }

        @Test("a snippet draft of only {name} turns it into a question before it is written")
        func whenOnlyBracedNames_thenTheyBecomeQuestions() async throws {
            let library = try await MobileTestLibrary()
            let item = try await snippet(library, "Hi {{input:Name}}")

            try await saveDraft("Hey {Name}", of: item, stored: "Hi {{input:Name}}", in: library)

            let saved = try #require(library.store.item(for: item.id))
            #expect(ClipContent.of(saved)?.plainText == "Hey {{input:Name}}")
        }

        @Test("removing the last placeholder saves a plain pinned clip and the Undo banner says so")
        func whenLastPlaceholderRemoved_thenNoLongerASnippet() async throws {
            let library = try await MobileTestLibrary()
            let item = try await snippet(library, "Today is {{date}}")

            try await saveDraft("Today is Tuesday", of: item, stored: "Today is {{date}}", in: library)

            let saved = try #require(library.store.item(for: item.id))
            #expect(ClipContent.of(saved)?.plainText == "Today is Tuesday")
            #expect(saved.isPinned)
            #expect(!saved.isTemplate)
            #expect(library.state.undoOffer == .editText)
            #expect(library.state.undoOfferNote == String(localized: "No longer a snippet"))
        }

        @Test("a draft over a revision that changed meanwhile is not written")
        func whenRevisionChanged_thenTheDraftIsRefused() async throws {
            let library = try await MobileTestLibrary()
            let item = try await snippet(library, "Hi {{input:Name}}")
            let model = LibraryModel()
            library.state.connectTextEdits(to: model)
            model.type("Hey {{input:Name}}", in: item.id, original: "Hi {{input:Name}}", revision: "older")
            model.finishTextEdit()
            await library.state.pendingTextEditSave?.value
            try await library.refreshed()

            #expect(try ClipContent.of(#require(library.store.item(for: item.id)))?.plainText == "Hi {{input:Name}}")
            #expect(library.state.notice?.isProblem == true)
        }

        @Test("iOS automatic fills include selection and exclude Mac-only app placeholder")
        func whenAutomaticFillsListed_thenSelectionIncludedAndAppExcluded() {
            let tokens = MobileSnippetPlaceholders.automaticFills.map(\.token)

            #expect(tokens == [
                "{{date}}", "{{date:dmy}}", "{{date:mdy}}", "{{time}}", "{{datetime}}", "{{isodate}}", "{{weekday}}",
                "{{date+1d}}", "{{clipboard}}", "{{selection}}", "{{uuid}}", "{{cursor}}"
            ])
            #expect(tokens.contains("{{selection}}"))
            #expect(!tokens.contains("{{app}}"))
        }

        @Test("snippets smart collection detection matches predicate rule regardless of name or id")
        func whenCollectionUsesSnippetsRule_thenDetectedByPredicate() throws {
            let data = try SmartCollectionPredicate.encodeRuleSet(PredicateRuleSet.snippets)
            let renamed = Pinboard(
                id: UUID(),
                name: "Templates",
                symbolName: "curlybraces",
                colorHex: "#2F8B4C",
                sortOrder: 0,
                isSmart: true,
                smartPredicateData: data
            )
            let manual = Pinboard(name: "Snippets", symbolName: "folder", colorHex: "#2F8B4C", sortOrder: 1)

            #expect(renamed.isSnippetsSmartCollection)
            #expect(!manual.isSnippetsSmartCollection)
        }

        @Test("note drafts with placeholders suggest editing as a snippet and hand off draft text")
        func whenNoteHasPlaceholder_thenSuggestsSnippetHandoff() {
            #expect(!MobileSnippetPlaceholders.suggestsSnippet(for: "Buy basil and pine nuts"))
            #expect(MobileSnippetPlaceholders.suggestsSnippet(for: "Today is {{date}}"))
            #expect(MobileSnippetPlaceholders.suggestsSnippet(for: "Hi {Name}"))

            let model = LibraryModel()
            model.beginNewSnippet(initialText: "Hi {{date}}")
            #expect(model.snippetEditor == .new(initialText: "Hi {{date}}"))

            model.switchFromComposeToSnippet(initialText: "Draft {{name}}")
            #expect(!model.isComposing)
            #expect(model.pendingSnippetAfterComposing == .new(initialText: "Draft {{name}}"))
            model.presentPendingSnippetIfNeeded()
            #expect(model.pendingSnippetAfterComposing == nil)
            #expect(model.snippetEditor == .new(initialText: "Draft {{name}}"))
        }
    }
}
