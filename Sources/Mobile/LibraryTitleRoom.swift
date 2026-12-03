// SPDX-License-Identifier: MIT
import CoreGraphics

/// A bar item gets only the width its content asks for: a frame that grows asks for nothing (the collection name was
/// cut to its first letter), and when the items ask for more than the bar has, iOS 26 moves all of them into one "…"
/// menu. The trailing items cannot report where they sit (each is hosted in its own coordinate space), so the name
/// asks for its own width, cut a clearance before the bar's fixed-size controls. Measured on iOS 26 (December 4): two
/// controls take 92 points plus a 20-point margin, Paste adds 61; a clearance of 30 overflowed, 40 did not.
enum LibraryTitleRoom {
    static let barMargin: CGFloat = 20
    static let controlWidth: CGFloat = 36
    static let pasteWidth: CGFloat = 41
    static let controlSpacing: CGFloat = 20
    static let clearance: CGFloat = 48
    static let unmeasuredLimit: CGFloat = 100

    static func controlsMinX(barMaxX: CGFloat, showsPaste: Bool) -> CGFloat {
        let selectAndNew = 2 * controlWidth + controlSpacing
        let paste = showsPaste ? pasteWidth + controlSpacing : 0
        return barMaxX - barMargin - selectAndNew - paste
    }

    static func width(ideal: CGFloat, titleMinX: CGFloat?, barMaxX: CGFloat?, showsPaste: Bool) -> CGFloat {
        guard let titleMinX, let barMaxX else { return min(ideal, unmeasuredLimit) }
        let room = controlsMinX(barMaxX: barMaxX, showsPaste: showsPaste) - clearance - titleMinX
        return max(0, min(ideal, room).rounded(.down))
    }
}
