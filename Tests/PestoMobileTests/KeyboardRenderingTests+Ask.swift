// SPDX-License-Identifier: MIT
import Foundation
import PestoMobileUI
import SwiftUI
import Testing
import UIKit
@testable import PestoCore

/// The Ask control on the search page and the asked chip on the shelf (ADR 0022, design A).
extension KeyboardRenderingTests {
    @Test("Ask leads the matches at every size: plain for words, accented for a question, spinning while asking")
    func whenAskIsOffered_thenItDrawsInEveryModeAndState() async throws {
        let menu = Self.menus[3].1
        for size in KeyboardSize.allCases {
            for (device, width, regular) in [("iphone", CGFloat(402), false), ("ipad", CGFloat(820), true)] {
                for dark in [false, true] {
                    var drawn: [String: Data] = [:]
                    for (state, text, asks) in [
                        ("word", "basil", false),
                        ("question", "links from last week", false),
                        ("asking", "links from last week", true)
                    ] {
                        var asked: KeyboardModel?
                        let image = try await render(
                            menu, width: width, regular: regular, dark: dark, search: text,
                            configure: { model in
                                model.keyboardSize = size
                                guard asks else { return }
                                model.asker = KeyboardAsk { _, _ in
                                    try? await Task.sleep(for: .seconds(60))
                                    return AskPestoQuery(keywords: "", types: [], range: .all)
                                }
                                model.ask()
                                asked = model
                            }
                        )
                        asked?.closeSearch()
                        drawn[state] = try RenderedImage.pixels(image)
                        RenderedImage.saveForReview(
                            image,
                            to: Self.output.appendingPathComponent(
                                "ask-\(state)-\(size.rawValue)-\(device)-\(dark ? "dark" : "light").png"
                            )
                        )
                    }
                    #expect(drawn["asking"] != drawn["question"], "\(size) \(device) dark: \(dark)")
                }
            }
        }
    }

    @Test("an Ask that found filters keeps its matches on the shelf under a sparkles chip naming them")
    func whenAskFinished_thenTheShelfDrawsTheAskedChip() async throws {
        let menu = Self.menus[3].1
        for dark in [false, true] {
            let image = try await render(menu, width: 402, regular: false, dark: dark, configure: { model in
                model.openSearch()
                model.typeInSearch("links from last week")
                model.finishAsk(with: AskPestoQuery(keywords: "", types: [.url], range: .week))
            })
            _ = try RenderedImage.pixels(image)
            RenderedImage.saveForReview(
                image, to: Self.output.appendingPathComponent("shelf-asked-iphone-\(dark ? "dark" : "light").png")
            )
        }
    }

    @Test("the Ask card's word and spinner stay inside its width at every text size, asking or not")
    func whenTheAskCardIsMeasured_thenItsLabelFitsTheCard() {
        let card = KeyboardAskControl.cardWidth
        for size in DynamicTypeSize.allCases {
            for asking in [false, true] {
                let host = UIHostingController(
                    rootView: KeyboardAskLabel(isCard: true, isAsking: asking, ink: .green)
                        .environment(\.dynamicTypeSize, size)
                )
                let fitted = host.sizeThatFits(in: CGSize(width: card, height: 200)).width
                #expect(fitted <= card, "\(size) asking: \(asking) takes \(fitted) pt of \(card)")
                if size <= .large {
                    let natural = host.sizeThatFits(in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: 200))
                    #expect(natural.width <= card, "\(size) asking: \(asking) shrinks at the default size")
                }
            }
        }
    }
}
