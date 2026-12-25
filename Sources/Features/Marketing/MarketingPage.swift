// SPDX-License-Identifier: MIT
#if DEBUG
import PestoCore
import SwiftUI

/// A plain page behind the shelf in the website's videos, standing in for the app you paste into (not any real app's
/// window). It shows what Pesto pasted, read from the UI test's paste log, so a video can end on the result.
struct MarketingPage: View {
    @Environment(\.colorScheme) private var scheme
    @State private var pasted: [String] = []

    private let title = ProcessInfo.processInfo.environment["PESTO_UITEST_PAGE_TITLE"] ?? ""
    private let recorder = PasteRecorder.current

    private var isDark: Bool {
        scheme == .dark
    }

    private var ink: Color {
        Color(hex: isDark ? "F6EFD9" : "2B2F2A") ?? .primary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle().fill(Color(hex: isDark ? "55594F" : "C9C3B3") ?? .gray).frame(width: 12, height: 12)
                }
            }
            Text(verbatim: title).font(.system(size: 26, weight: .semibold))
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(pasted.enumerated()), id: \.offset) { index, text in
                    HStack(alignment: .bottom, spacing: 3) {
                        Text(verbatim: text)
                        // Beside a text of several lines the caret would not follow the last word.
                        if index == pasted.count - 1, text.count < 50 { caret }
                    }
                }
                if pasted.isEmpty { caret }
            }
            .font(.system(size: 22))
        }
        .foregroundStyle(ink)
        .padding(26)
        .frame(width: 640, height: 270, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(Color(hex: isDark ? "2B2F2A" : "FFFEFA") ?? .white)
                .shadow(color: .black.opacity(isDark ? 0.45 : 0.16), radius: 30, y: 18)
        )
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(ink.opacity(0.10)))
        .task {
            while !Task.isCancelled {
                pasted = recorder?.entries().compactMap(\.text) ?? []
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
    }

    private var caret: some View {
        Rectangle().fill(Color(hex: isDark ? "6DBE85" : "2F7A49") ?? .green).frame(width: 2, height: 27)
    }
}
#endif
