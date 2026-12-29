// SPDX-License-Identifier: MIT
#if DEBUG || PESTO_TEST_HOOKS
import Foundation

extension RealisticSeed {
    struct PayloadDraft {
        let payload: Payload
        let app: String
        var forcedType: ClipboardType?
        var forcedLanguage: String?
        var isSnippet = false
        var customTitle: String?
        var linkPreview: LinkPreviewSpec?
        var recognizedText: String?
        var forceSecretCategory: SensitivityCategory?
        var isAlwaysCovered = false
        var isNSFW = false
        var isConcealedCopy = false
        var isRemoteFile = false
        var fieldMemory: [String: String]?
    }

    static func makeEntry(at index: Int, now: Date) -> Entry {
        let draft = payloadDraft(at: index)
        let bucket = index % 24
        let isVaultClip = !draft.isSnippet && (bucket == 11) && (index / 24) % 7 == 6
        let collectionID: UUID? = if isVaultClip {
            lockedCollectionID
        } else if index % 3 == 0 {
            manualCollections[(index / 3) % manualCollections.count].id
        } else {
            nil
        }
        let isPinned = draft.isSnippet || (index < 20 && index % 4 == 1 && !isVaultClip)
        let hotkeyIndex: Int? = if draft.isSnippet, (index / 24) < 6 {
            (index / 24) + 1
        } else if isPinned, index < 12 {
            min(9, 7 + (index % 3))
        } else {
            nil
        }
        let allMarks = ClipMark.allCases
        let mark: ClipMark? = (index % 7 == 2 && !isVaultClip) ? allMarks[(index / 7) % allMarks.count] : nil
        let customTitle = draft.customTitle ?? (index % 13 == 0 ? realisticTitle(at: index) : nil)
        let userNote: String? = index % 11 == 3 ? realisticNote(at: index) : nil
        let tags: [String] = index % 9 == 4 ? realisticTags(at: index) : []
        let pasteCount = isPinned ? (4 + (index % 20)) : (index % 5 == 0 ? (1 + index % 7) : 0)
        let expiresInSeconds: TimeInterval? = (!isPinned && index % 29 == 5) ? 7200 : nil
        let methods: [CaptureMethod] = [.paste, .note, .share, .drop, .shortcut]

        return Entry(
            id: makeID(group: 1, number: index + 1),
            index: index,
            timestamp: distributedTimestamp(for: index, now: now),
            payload: draft.payload,
            appBundleID: draft.app,
            collectionID: collectionID,
            isPinned: isPinned,
            pinnedHotkeyIndex: hotkeyIndex,
            forcedType: draft.forcedType,
            forcedLanguage: draft.forcedLanguage,
            customTitle: customTitle,
            userNote: userNote,
            tags: tags,
            mark: mark,
            pasteCount: pasteCount,
            expiresInSeconds: expiresInSeconds,
            linkPreview: draft.linkPreview,
            recognizedText: draft.recognizedText,
            forceSecretCategory: draft.forceSecretCategory,
            isAlwaysCovered: draft.isAlwaysCovered,
            isNSFW: draft.isNSFW,
            isConcealedCopy: draft.isConcealedCopy,
            isRemoteSync: draft.isRemoteFile || (index % 3 == 1),
            isUniversalClipboard: !draft.isRemoteFile && (index % 19 == 2),
            captureMethod: methods[index % methods.count],
            fieldMemory: draft.fieldMemory
        )
    }

    // swiftlint:disable:next cyclomatic_complexity
    private static func payloadDraft(at index: Int) -> PayloadDraft {
        switch index % 24 {
        case 0: pictureDraft(at: index, offset: 0)
        case 1: linkDraft(at: index)
        case 2: jsonObjectDraft(at: index)
        case 3: fileDraft(at: index)
        case 4: diffOrTraceDraft(at: index)
        case 5: markdownDraft(at: index)
        case 6: colorDraft(at: index)
        case 7: snippetDraft(at: index)
        case 8: cliOrHTTPDraft(at: index)
        case 9:
            if index % 48 == 9 {
                gifDraft(at: index)
            } else {
                pictureDraft(at: index, offset: 5)
            }
        case 10: tableDraft(at: index)
        case 11: secretOrCoveredDraft(at: index)
        case 12: rtlOrMultilingualDraft(at: index)
        case 13: structuredCodeDraft(at: index)
        case 14: jsonArrayOrHeavyJSONDraft(at: index)
        case 15: entityDraft(at: index)
        case 16: glyphOrShortTextDraft(at: index)
        case 17: longProseOrLogDraft(at: index)
        case 18: pictureDraft(at: index, offset: 2)
        case 19: linkDraft(at: index + 7)
        case 20: fileDraft(at: index + 11)
        case 21: structuredCodeDraft(at: index + 5)
        case 22: entityDraft(at: index + 3)
        default: markdownDraft(at: index + 9)
        }
    }

    private static func pictureDraft(at index: Int, offset: Int) -> PayloadDraft {
        let archetypes = PictureArchetype.allCases
        let archetype = archetypes[(index / 24 + offset) % archetypes.count]
        let isCapture = archetype == .portraitScreenshot || archetype == .wideScreenshot
            || archetype == .tallReceiptOCR || archetype == .highResDesktop
        var draft = PayloadDraft(
            payload: .picture(archetype, seed: index),
            app: isCapture ? "com.apple.screencaptureui" : "com.figma.Desktop"
        )
        switch archetype {
        case .tallReceiptOCR:
            draft.customTitle = "Farmer's Market Receipt #\(index)"
            draft.recognizedText = receiptOCRText(at: index)
        case .portraitScreenshot, .wideScreenshot:
            draft.recognizedText = receiptOCRText(at: index)
        case .secretCardPhoto:
            draft.forceSecretCategory = .creditCard
            draft.customTitle = "Corporate Card Scan"
        case .transparentLightLogo:
            draft.customTitle = "White Logo Mark #\(index)"
        case .transparentDarkLogo:
            draft.customTitle = "Dark Brand Crest #\(index)"
        case .ultrawideBanner:
            draft.isNSFW = (index / 24) % 5 == 4
        default:
            break
        }
        return draft
    }

    private static func gifDraft(at index: Int) -> PayloadDraft {
        PayloadDraft(
            payload: .gif(variant: (index / 48) % 6, seed: index),
            app: "com.apple.MobileSMS"
        )
    }

    // swiftlint:disable:next cyclomatic_complexity
    private static func linkDraft(at index: Int) -> PayloadDraft {
        let slot = (index / 12) % 12
        let url: String
        let preview: LinkPreviewSpec?
        switch slot {
        case 0:
            url = "https://github.com/copypesto/recipes/pull/\(40 + index)"
            preview = LinkPreviewSpec(
                ogTitle: "Smooth 120 Hz grid scroll (#\(40 + index))", ogSiteName: "GitHub", hasImage: false
            )
        case 1:
            url = "https://www.youtube.com/watch?v=pesto114v\(String(format: "%02d", index % 99))"
            preview = LinkPreviewSpec(
                ogTitle: "Ligurian Mortar Pesto in 90 Seconds", ogSiteName: "YouTube", hasImage: true
            )
        case 2:
            url = "https://www.figma.com/file/pestoKit\(index)/Pesto-Card-Specimens-v114"
            preview = LinkPreviewSpec(ogTitle: "Pesto Card Specimens v1.14", ogSiteName: "Figma", hasImage: true)
        case 3:
            url = "https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPW\(String(format: "%02d", index % 99))"
            preview = LinkPreviewSpec(ogTitle: "Genova Sunset (Acoustic)", ogSiteName: "Spotify", hasImage: false)
        case 4:
            url = "https://maps.apple.com/place/Piazza+De+Ferrari+Genova"
            preview = nil
        case 5:
            url = "https://www.google.com/maps/place/Tel+Aviv+Port/@32.0968,34.7734,16z"
            preview = nil
        case 6:
            url = "https://linear.app/pesto/issue/PES-\(100 + index)/smooth-120hz-scrolling"
            preview = LinkPreviewSpec(
                ogTitle: "PES-\(100 + index) Smooth 120 Hz scrolling", ogSiteName: "Linear", hasImage: false
            )
        case 7:
            url = "https://zoom.us/j/84219304\(String(format: "%03d", index % 999))"
            preview = nil
        case 8:
            url = "https://meet.google.com/abc-defg-hij"
            preview = nil
        case 9:
            url = "http://localhost:5173/settings/batch-\(index)"
            preview = nil
        case 10:
            url = "https://www.notion.so/pesto/Launch-Checklist-v114-\(index)"
            preview = LinkPreviewSpec(ogTitle: "Launch Checklist v1.14", ogSiteName: "Notion", hasImage: true)
        default:
            url = "https://copypesto.net/guide/privacy-and-security/#batch-\(index)"
            preview = LinkPreviewSpec(
                ogTitle: "Privacy & On-Device Encryption", ogSiteName: "copypesto.net", hasImage: true
            )
        }
        var draft = PayloadDraft(payload: .text(url), app: "com.apple.Safari")
        draft.linkPreview = preview
        if slot == 11 { draft.customTitle = "Privacy Guide Notes" }
        return draft
    }

    private static func jsonObjectDraft(at index: Int) -> PayloadDraft {
        let text = "{\"basil\":\(60 + index % 15),\"garlic\":\(2 + index % 4),"
            + "\"oliveOil\":\"\(45 + index % 10)ml\",\"batch\":\(index),"
            + "\"device\":\"iPhone 16 Pro\",\"verified\":true,\"hitchBudgetMs\":5}"
        return PayloadDraft(
            payload: .text(text), app: "com.apple.Terminal", forcedType: .code, forcedLanguage: "json"
        )
    }

    private static func jsonArrayOrHeavyJSONDraft(at index: Int) -> PayloadDraft {
        if (index / 24) % 4 == 0 {
            let entries = (0..<160).map { row in
                "{\"id\":\(row),\"batch\":\(index),\"fps\":\(118 - row % 7),\"hitchMs\":\(row % 4),\"ok\":true}"
            }.joined(separator: ",")
            let heavy = "{\"version\":\"1.14.0\",\"batch\":\(index),\"samples\":[\(entries)]}"
            return PayloadDraft(
                payload: .text(heavy), app: "com.apple.Terminal", forcedType: .code, forcedLanguage: "json"
            )
        }
        let array = "[\"pesto-v1.14\",\"batch-\(index)\",\"basil\",\"pine-nuts\",\"pecorino\",\"sea-salt\"]"
        return PayloadDraft(
            payload: .text(array), app: "com.apple.Terminal", forcedType: .code, forcedLanguage: "json"
        )
    }

    private static func diffOrTraceDraft(at index: Int) -> PayloadDraft {
        if (index / 24) % 2 == 0 {
            let diff = """
            diff --git a/Sources/Mobile/LibraryGrid.swift b/Sources/Mobile/LibraryGrid.swift
            --- a/Sources/Mobile/LibraryGrid.swift
            +++ b/Sources/Mobile/LibraryGrid.swift
            @@ -74,4 +74,4 @@
            -    let stride = \(index)
            +    let stride = \(index + 1)
                 return stride
            """
            return PayloadDraft(
                payload: .text(diff), app: "com.apple.dt.Xcode", forcedType: .code, forcedLanguage: "diff"
            )
        }
        let trace = """
        Fatal error: Unexpectedly found nil while unwrapping batch #\(index)
            at PestoCore.HistoryStore.refresh() (HistoryStore.swift:\(120 + index % 80))
            at PestoMobile.LibraryGrid.relist() (LibraryGrid.swift:292)
            at PestoMobile.ClipCard.body (ClipCard.swift:142)
        """
        return PayloadDraft(
            payload: .text(trace), app: "com.apple.dt.Xcode", forcedType: .code, forcedLanguage: "swift"
        )
    }

    private static func cliOrHTTPDraft(at index: Int) -> PayloadDraft {
        if (index / 24) % 2 == 0 {
            let req = "curl -X POST -H \"Content-Type: application/json\" "
                + "-d '{\"batch\":\(index)}' https://api.copypesto.net/v1/batches"
            return PayloadDraft(
                payload: .text(req), app: "com.apple.Terminal", forcedType: .code, forcedLanguage: "shell"
            )
        }
        let cli = "git status --short\nswift test --filter MobileScrollPerformanceTests\n"
            + "make bench-ios-device # batch \(index)"
        return PayloadDraft(
            payload: .text(cli), app: "com.apple.Terminal", forcedType: .code, forcedLanguage: "shell"
        )
    }

    private static func markdownDraft(at index: Int) -> PayloadDraft {
        let text = switch (index / 24) % 3 {
        case 0:
            """
            # Release \(index) Checklist
            - [x] Verify **Mac & iOS** builds in `Profile`
            - [x] Measure 120 Hz scroll hitches on iPhone 16 Pro
            - [ ] Trim keyboard cold-start decrypt latency
            """
        case 1:
            """
            ## Kitchen & Sync Notes #\(index)
            > Crush the leaves gently; never overheat the basil.
            - Use `AES.GCM` per-clip associated data
            - Keep **Zero** third-party telemetry (`NetworkGuardTests`)
            """
        default:
            """
            # Sprint \(index) Review
            1. Isolate `scrollPosition` state from `LibraryGrid`
            2. Cache `AppIconImages` without main-thread SHA-256
            3. Run [Bench Guide](https://copypesto.net/guide/)
            """
        }
        return PayloadDraft(payload: .text(text), app: "com.apple.Notes")
    }

    private static func colorDraft(at index: Int) -> PayloadDraft {
        let text = switch (index / 24) % 7 {
        case 0: "rgba(\(50 + (index * 17) % 150), \(110 + (index * 19) % 110), \(75 + (index * 23) % 120), 0.45)"
        case 1: String(format: "#%06X", (index * 2_654_435 + 0x2F7A49) & 0xFFFFFF)
        case 2: String(format: "#%06XCC", (index * 1_618_033 + 0x3A88E5) & 0xFFFFFF)
        case 3: "oklch(0.62 0.14 \((140 + index * 11) % 360))"
        case 4: "hsl(\((135 + index * 13) % 360), 48%, 38%)"
        case 5: "#FAF8F2"
        default: "#121614"
        }
        return PayloadDraft(payload: .text(text), app: "com.apple.ColorSyncUtility")
    }

    private static func snippetDraft(at index: Int) -> PayloadDraft {
        let variant = (index / 24) % 4
        let text: String
        let title: String
        let memory: [String: String]?
        switch variant {
        case 0:
            title = "Dinner Invite #\(index)"
            text = "Hi {{input:Guest}}, pesto night is on {{choice:Day options=\"Thursday|Friday|Saturday\" "
                + "default=\"Friday\"}} at {{input:Time default=\"7:30 PM\"}}. "
                + "{{optional:Allergies}}Let us know about any dietary notes.{{/optional}}"
            memory = ["Guest": "Dana", "Time": "7:30 PM"]
        case 1:
            title = "Release Standup #\(index)"
            text = "Update ({{isodate}}, {{weekday}}): {{input:Summary multiline}}\n"
                + "Follow-up due {{date+3d}} (ref {{uuid}})."
            memory = nil
        case 2:
            title = "Paste Context Reply #\(index)"
            text = "Copied from {{app}}:\n{{clipboard}}\n\nNotes: {{cursor}}"
            memory = nil
        default:
            title = "הזמנה לפגישה #\(index)"
            text = "שלום {{input:שם}}, נקבע ביום {{choice:יום options=\"ראשון|שני|שלישי\" default=\"שני\"}} "
                + "בשעה {{input:שעה default=\"10:00\"}}."
            memory = ["שם": "מאיה"]
        }
        return PayloadDraft(
            payload: .text(text), app: "com.apple.mail", isSnippet: true, customTitle: title, fieldMemory: memory
        )
    }

    private static func tableDraft(at index: Int) -> PayloadDraft {
        switch (index / 24) % 3 {
        case 0:
            let header = "Clip\tType\tKB\tFPS\tHitch\tStatus"
            let rows = (1...24).map { r in
                "Row-\(index)-\(r)\tText\t\(r * 2)\t\(119 - r % 9)\t\(r % 3)ms\tok"
            }
            return PayloadDraft(
                payload: .text(([header] + rows).joined(separator: "\n")), app: "com.apple.iWork.Numbers"
            )
        case 1:
            let pipe = """
            | Surface | p50 | p95 | Memory |
            | --- | ---: | ---: | ---: |
            | Mac Shelf | 8.2 ms | 14.1 ms | 112 MB |
            | iOS Grid | 8.3 ms | 16.4 ms | 62 MB |
            | Keyboard #\(index) | 12.0 ms | 28.0 ms | 34 MB |
            """
            return PayloadDraft(payload: .text(pipe), app: "com.apple.Notes")
        default:
            let csv = "Item,Qty,Unit,Total\nBasil,4,$3.50,$14.00\nPine Nuts,2,$8.25,$16.50\n"
                + "Parmigiano,1,$12.00,$12.00\nBatch \(index),1,$0.00,$0.00"
            return PayloadDraft(payload: .text(csv), app: "com.apple.iWork.Numbers")
        }
    }

    private static func secretOrCoveredDraft(at index: Int) -> PayloadDraft {
        switch (index / 24) % 8 {
        case 0:
            return PayloadDraft(
                payload: .text("ghp_8fK2mQ9xLr4TzW7nB1vC6yH3sJ5dE0\(String(format: "%06d", index))"),
                app: "com.apple.Safari", customTitle: "CI Release Token #\(index)"
            )
        case 1:
            return PayloadDraft(
                payload: .text(validCreditCard(seed: index)),
                app: "com.apple.Safari"
            )
        case 2:
            let payloadJSON = Data("{\"sub\":\"pesto-\(index)\",\"role\":\"admin\"}".utf8)
                .base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            let jwt = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.\(payloadJSON).c2lnbmF0dXJlLWJ5dGVz"
            return PayloadDraft(payload: .text(jwt), app: "com.apple.Terminal")
        case 3:
            let key = "-----BEGIN OPENSSH PRIVATE KEY-----\nb3BlbnNzaC1rZXktdjEAAAABG5vbmU=\n"
                + "batch-\(index)-synthetic-key-fixture\n-----END OPENSSH PRIVATE KEY-----"
            return PayloadDraft(payload: .text(key), app: "com.apple.Terminal")
        case 4:
            let ssn = "123-45-\(String(format: "%04d", 6000 + index % 3999))"
            return PayloadDraft(payload: .text(ssn), app: "com.apple.Notes")
        case 5:
            return PayloadDraft(payload: .text("password: S3cur3Pesto!\(2026 + index)"), app: "com.apple.Notes")
        case 6:
            return PayloadDraft(
                payload: .text("User-marked private note #\(index): gate code 8841"),
                app: "com.apple.Notes", forceSecretCategory: .markedSecret, isAlwaysCovered: true, isNSFW: true
            )
        default:
            return PayloadDraft(
                payload: .text("Vault entry #\(index): temporary staging credential"),
                app: "com.apple.Safari", forceSecretCategory: .credential, isConcealedCopy: true
            )
        }
    }

    private static func rtlOrMultilingualDraft(at index: Int) -> PayloadDraft {
        switch (index / 24) % 4 {
        case 0:
            let hebrew = "רשימת קניות לשבת #\(index):\n"
                + "- [x] בזיליקום טרי\n- [ ] צנוברים קלויים\n- [ ] שמן זית כתית מעולה"
            return PayloadDraft(payload: .text(hebrew), app: "com.apple.Notes")
        case 1:
            let arabic = "ملاحظات اجتماع التصميم رقم \(index): مراجعة سلاسة التمرير على الشاشة 120 هرتز."
            return PayloadDraft(payload: .text(arabic), app: "com.apple.MobileSMS")
        case 2:
            let mixed = "לפני שחרור v1.14.\(index % 9) להריץ `make bench-ios-device` ולבדוק 120 Hz + Keyboard launch"
            return PayloadDraft(payload: .text(mixed), app: "com.tinyspeck.slackmacgap")
        default:
            let bidi = "Release \u{202E}note\u{202C} #\(index) — テスト 🌿👨‍👩‍👧‍👦 café naïve"
            return PayloadDraft(payload: .text(bidi), app: "com.apple.Notes")
        }
    }

    private static func structuredCodeDraft(at index: Int) -> PayloadDraft {
        switch (index / 12) % 8 {
        case 0:
            let yaml = "---\nname: pesto-\(index)\nversion: 1.14.0\n"
                + "platform: ios\nfeatures:\n  - smooth-scroll\n  - keyboard"
            return PayloadDraft(
                payload: .text(yaml), app: "com.apple.dt.Xcode", forcedType: .code, forcedLanguage: "yaml"
            )
        case 1:
            let docker = "FROM swift:6.0-noble\nWORKDIR /app/batch-\(index)\nCOPY . .\nRUN swift test --parallel"
            return PayloadDraft(
                payload: .text(docker), app: "com.apple.dt.Xcode", forcedType: .code, forcedLanguage: "dockerfile"
            )
        case 2:
            let gql = "query SmoothnessReport($batch: Int = \(index)) {\n"
                + "  device { model fps hitchRatio }\n  clips(limit: 24) { id kind }\n}"
            return PayloadDraft(
                payload: .text(gql), app: "com.apple.dt.Xcode", forcedType: .code, forcedLanguage: "graphql"
            )
        case 3:
            let css = ":root {\n  --pesto-basil: #2f7a49;\n  --pesto-radius: \(12 + index % 6)px;\n"
                + "  --pesto-glow: rgba(47, 122, 73, 0.22);\n}"
            return PayloadDraft(
                payload: .text(css), app: "com.figma.Desktop", forcedType: .code, forcedLanguage: "css"
            )
        case 4:
            let sql = "SELECT c.id, c.type_raw, COUNT(*) AS hits\nFROM clips c\n"
                + "JOIN collections b ON b.id = c.collection_id\nWHERE c.seq > \(index)\nGROUP BY c.id;"
            return PayloadDraft(
                payload: .text(sql), app: "com.apple.Terminal", forcedType: .code, forcedLanguage: "sql"
            )
        case 5:
            let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 120 120\">"
                + "<rect width=\"120\" height=\"120\" rx=\"24\" fill=\"#2F7A49\"/>"
                + "<circle cx=\"60\" cy=\"60\" r=\"\(24 + index % 20)\" fill=\"#F5EED0\"/></svg>"
            return PayloadDraft(
                payload: .text(svg), app: "com.figma.Desktop",
                forcedType: .code, forcedLanguage: ClipboardType.svgLanguage
            )
        case 6:
            let swift = """
            struct ScrollWindow\(index): Equatable {
                let ids: [UUID]
                let columns: Int
                func capacity() -> Int { ids.count * max(1, columns) }
            }
            """
            return PayloadDraft(
                payload: .text(swift), app: "com.apple.dt.Xcode", forcedType: .code, forcedLanguage: "swift"
            )
        default:
            let py = "def summarize_hitches(samples: list[float], batch: int = \(index)) -> dict:\n"
                + "    return {\"p50\": sorted(samples)[len(samples)//2], \"batch\": batch}"
            return PayloadDraft(
                payload: .text(py), app: "com.apple.dt.Xcode", forcedType: .code, forcedLanguage: "python"
            )
        }
    }

    private static func entityDraft(at index: Int) -> PayloadDraft {
        switch (index / 12) % 7 {
        case 0:
            let event = "Pesto night at Dana's, Friday at 7:00 pm (batch \(index))"
            return PayloadDraft(payload: .text(event), app: "com.apple.MobileSMS")
        case 1:
            let addr = "\(120 + index % 800) Market St, San Francisco, CA 94105"
            return PayloadDraft(payload: .text(addr), app: "com.apple.Notes")
        case 2:
            return PayloadDraft(payload: .text(validUPSTracking(seed: index)), app: "com.apple.mail")
        case 3:
            return PayloadDraft(payload: .text(validUSPSTracking(seed: index)), app: "com.apple.mail")
        case 4:
            return PayloadDraft(payload: .text("maya.levy+\(index)@copypesto.net"), app: "com.apple.mail")
        case 5:
            let phone = "+1 (415) 555-\(String(format: "%04d", 1000 + index % 8999))"
            return PayloadDraft(payload: .text(phone), app: "com.apple.MobileSMS")
        default:
            let lat = 32.05 + Double(index % 40) * 0.001
            let lon = 34.77 + Double(index % 30) * 0.001
            return PayloadDraft(
                payload: .text(String(format: "%.4f, %.4f", lat, lon)), app: "com.apple.Notes"
            )
        }
    }

    private static func glyphOrShortTextDraft(at index: Int) -> PayloadDraft {
        switch (index / 24) % 8 {
        case 0: PayloadDraft(payload: .text("🌿"), app: "com.apple.MobileSMS")
        case 1: PayloadDraft(payload: .text("🌿🧄🍝"), app: "com.apple.MobileSMS")
        case 2: PayloadDraft(payload: .text("—"), app: "com.apple.Notes")
        case 3: PayloadDraft(payload: .text("⌘"), app: "com.apple.Notes")
        case 4: PayloadDraft(payload: .text("Gate B\(1 + index % 20)\nBoarding 18:40"), app: "com.apple.MobileSMS")
        case 5: PayloadDraft(payload: .text("192.168.1.\(10 + index % 220):8080"), app: "com.apple.Terminal")
        case 6: PayloadDraft(payload: .text(String(format: "a0f4%04x", index & 0xFFFF)), app: "com.apple.Terminal")
        default:
            PayloadDraft(
                payload: .text(String(format: "%03d %03d", 100 + index % 899, 200 + index % 799)),
                app: "com.apple.MobileSMS"
            )
        }
    }

    private static func longProseOrLogDraft(at index: Int) -> PayloadDraft {
        if (index / 24) % 3 == 0 {
            let line = "[2026-12-29T18:00:00Z] [INFO] PestoBench batch=\(index) "
                + "frame=8.31ms hitch=0.0ms cacheHit=true items=1200 memoryMB=62.4\n"
            // ~20 KB so it stays under QuickInsertPolicy.maxEntryBytes (32 KB) and saturates the 1 MB text budget.
            return PayloadDraft(
                payload: .text(String(repeating: line, count: 180)), app: "com.apple.Terminal"
            )
        }
        let para1 = "Batch \(index) field notes: Toast the pine nuts gently until golden, crush fresh Ligurian "
            + "basil leaves with coarse sea salt and garlic in a cold marble mortar, then fold in aged Parmigiano."
        let para2 = "Every clip preview, title, note, tag, and search vector stays sealed on-device with AES-GCM-256 "
            + "bound to its clip identifier, while multi-device sync writes encrypted per-device logs."
        let para3 = "Smooth scrolling at 120 Hz depends on stable view identity, off-main bitmap decoding, and "
            + "avoiding full-grid invalidation when scrolling across heavy mixed cards."
        let text = ([para1, para2, para3] + Array(repeating: para1, count: 4)).joined(separator: "\n\n")
        return PayloadDraft(payload: .text(text), app: "com.apple.Notes")
    }

    // swiftlint:disable:next cyclomatic_complexity
    private static func fileDraft(at index: Int) -> PayloadDraft {
        let spec: FileSpec = switch (index / 12) % 17 {
        case 0: .localPDF(index)
        case 1: .localCode(index)
        case 2: .localBracesCode(index)
        case 3: .localDocument(index)
        case 4: .localSpreadsheet(index)
        case 5: .localPresentation(index)
        case 6: .localVectorDesign(index)
        case 7: .localRasterDesign(index)
        case 8: .localVideo(index)
        case 9: .localAudio(index)
        case 10: .localArchive(index)
        case 11: .localGeneric(index)
        case 12: .localAnimatedGIF(index)
        case 13: .localFolder(index)
        case 14: .stack(count: (index % 3 == 0) ? 12 : 4, index: index)
        case 15: .missingLocal(index)
        default: .remoteMac(index)
        }
        var draft = PayloadDraft(payload: .file(spec), app: "com.apple.finder")
        if case .remoteMac = spec { draft.isRemoteFile = true }
        return draft
    }
}
#endif
