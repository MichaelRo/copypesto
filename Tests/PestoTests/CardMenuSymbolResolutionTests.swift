// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import Testing
@testable import Pesto

@Suite("Every Mac card menu and transform SF Symbol resolves on macOS")
@MainActor
struct CardMenuSymbolResolutionTests {
    @Test("every CardMenuSymbols constant resolves to a non-nil SF Symbol image")
    func whenCardMenuSymbolsResolved_thenNoneAreMissing() {
        for name in CardMenuSymbols.all {
            #expect(
                NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil,
                "Missing SF Symbol in CardMenuSymbols: \(name)"
            )
        }
    }

    @Test("every TextTransform symbol resolves to a non-nil SF Symbol image")
    func whenTextTransformSymbolsResolved_thenNoneAreMissing() {
        for transform in TextTransform.allCases {
            #expect(
                NSImage(systemSymbolName: transform.symbolName, accessibilityDescription: nil) != nil,
                "Missing SF Symbol in TextTransform.\(transform): \(transform.symbolName)"
            )
        }
    }

    @Test("every AIAction and ClipboardType symbol resolves to a non-nil SF Symbol image")
    func whenAIActionAndClipboardTypeSymbolsResolved_thenNoneAreMissing() {
        for action in AIAction.allCases {
            #expect(
                NSImage(systemSymbolName: action.symbolName, accessibilityDescription: nil) != nil,
                "Missing SF Symbol in AIAction.\(action): \(action.symbolName)"
            )
        }
        for type in ClipboardType.allCases {
            let symbol = type.presentation.symbolName
            #expect(
                NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil,
                "Missing SF Symbol in ClipboardType.\(type): \(symbol)"
            )
        }
    }
}
