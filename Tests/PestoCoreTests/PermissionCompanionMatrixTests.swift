// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import Testing
@testable import PestoCore

/// Every start (what is known about this Mac, and which list its macOS has) with everything that can happen there.
@Suite("PermissionCompanion, every case")
struct PermissionCompanionMatrixTests {
    typealias Stage = PermissionCompanion.Stage
    typealias History = PermissionCompanion.History

    enum Event: Equatable {
        case waits(TimeInterval)
        case switchedOn
        case switchedOff
        case listChanges
        case settings(PermissionCompanion.Settings)
    }

    struct Case: CustomTestStringConvertible {
        let name: String
        let events: [Event]
        /// What it says on a new install, on one with no record, on one that was on before, and on macOS 27.3.
        let fresh, unknown, wasOn, override: Stage?
        var helps: Set<String> = []

        var testDescription: String {
            name
        }
    }

    static let window = CGRect(x: 100, y: 200, width: 715, height: 600)
    static let inFront = PermissionCompanion.Settings.running(window: window, isInFront: true)
    static let behind = PermissionCompanion.Settings.running(window: window, isInFront: false)
    static let minimised = PermissionCompanion.Settings.running(window: nil, isInFront: true)
    static let opens = Event.settings(inFront)

    /// nil is "nothing on screen".
    static let cases = [
        Case(
            name: "asked, System Settings not up yet",
            events: [.waits(1)],
            fresh: nil,
            unknown: nil,
            wasOn: nil,
            override: nil
        ),
        Case(
            name: "System Settings never opens",
            events: [.waits(5)],
            fresh: .openTheList,
            unknown: .openTheList,
            wasOn: .openTheList,
            override: .openTheList
        ),
        Case(
            name: "it opens late",
            events: [.waits(5), opens],
            fresh: .listedOff,
            unknown: .findSwitch,
            wasOn: .checkSwitch,
            override: .add,
            helps: ["wasOn"]
        ),
        Case(
            name: "System Settings is open",
            events: [opens],
            fresh: .listedOff,
            unknown: .findSwitch,
            wasOn: .checkSwitch,
            override: .add,
            helps: ["wasOn"]
        ),
        Case(
            name: "its window cannot be found",
            events: [.settings(minimised), .waits(5)],
            fresh: .listedOff,
            unknown: .findSwitch,
            wasOn: .checkSwitch,
            override: .add,
            helps: ["wasOn"]
        ),
        Case(
            name: "nothing for forty seconds",
            events: [opens, .waits(41)],
            fresh: .checkSwitch,
            unknown: .checkSwitch,
            wasOn: .checkSwitch,
            override: .add,
            helps: ["fresh", "unknown", "wasOn", "override"]
        ),
        Case(
            name: "the list just changed",
            events: [opens, .listChanges, .waits(0.5)],
            fresh: .listedOff,
            unknown: .findSwitch,
            wasOn: .findSwitch,
            override: .add
        ),
        Case(
            name: "the list changed, Pesto still off",
            events: [opens, .listChanges, .waits(2)],
            fresh: .stillOff,
            unknown: .stillOff,
            wasOn: .stillOff,
            override: .stillOff
        ),
        Case(
            name: "the list changed, then forty seconds",
            events: [opens, .listChanges, .waits(41)],
            fresh: .stillOff,
            unknown: .stillOff,
            wasOn: .stillOff,
            override: .stillOff,
            helps: ["fresh", "unknown", "wasOn", "override"]
        ),
        Case(
            name: "switched on",
            events: [opens, .listChanges, .switchedOn],
            fresh: .granted,
            unknown: .granted,
            wasOn: .granted,
            override: .granted
        ),
        Case(
            name: "switched on after the list changed",
            events: [opens, .listChanges, .waits(3), .switchedOn],
            fresh: .granted,
            unknown: .granted,
            wasOn: .granted,
            override: .granted
        ),
        Case(
            name: "switched on and off again",
            events: [opens, .switchedOn, .waits(1), .switchedOff],
            fresh: .turnedOff,
            unknown: .turnedOff,
            wasOn: .turnedOff,
            override: .turnedOff
        ),
        Case(
            name: "on, off and on",
            events: [opens, .switchedOn, .switchedOff, .waits(2), .switchedOn],
            fresh: .granted,
            unknown: .granted,
            wasOn: .granted,
            override: .granted
        ),
        Case(
            name: "already on",
            events: [.switchedOn],
            fresh: .alreadyOn,
            unknown: .alreadyOn,
            wasOn: .alreadyOn,
            override: .alreadyOn
        ),
        Case(
            name: "already on, then switched off",
            events: [.switchedOn, opens, .switchedOff],
            fresh: .turnedOff,
            unknown: .turnedOff,
            wasOn: .turnedOff,
            override: .turnedOff
        ),
        Case(
            name: "already on and off again, System Settings closed",
            events: [.switchedOn, .switchedOff],
            fresh: .openTheList,
            unknown: .openTheList,
            wasOn: .openTheList,
            override: .openTheList
        ),
        Case(
            name: "already on, off and on again",
            events: [.switchedOn, opens, .switchedOff, .switchedOn],
            fresh: .granted,
            unknown: .granted,
            wasOn: .granted,
            override: .granted
        ),
        Case(
            name: "another app comes in front",
            events: [opens, .settings(behind)],
            fresh: nil,
            unknown: nil,
            wasOn: nil,
            override: nil
        ),
        Case(
            name: "the window is minimised",
            events: [opens, .settings(minimised)],
            fresh: nil,
            unknown: nil,
            wasOn: nil,
            override: nil
        ),
        Case(
            name: "switched on behind another app",
            events: [opens, .settings(behind), .switchedOn],
            fresh: .granted,
            unknown: .granted,
            wasOn: .granted,
            override: .granted
        ),
        Case(
            name: "System Settings quits",
            events: [opens, .settings(.notRunning)],
            fresh: nil,
            unknown: nil,
            wasOn: nil,
            override: nil
        ),
        Case(
            name: "switched on, System Settings quits",
            events: [opens, .switchedOn, .settings(.notRunning)],
            fresh: .granted,
            unknown: .granted,
            wasOn: .granted,
            override: .granted
        ),
        Case(
            name: "ten minutes",
            events: [opens, .waits(600)],
            fresh: nil,
            unknown: nil,
            wasOn: nil,
            override: nil
        )
    ]

    /// The app looks four times a second; the walk looks once after every event.
    struct Run {
        var companion: PermissionCompanion
        var trusted = false
        var settings = PermissionCompanion.Settings.notRunning
        var elapsed: TimeInterval = 0

        init(_ history: History, _ style: AccessibilityPaneStyle) {
            companion = PermissionCompanion(history: history, style: style)
        }

        mutating func handle(_ event: Event) {
            switch event {
            case let .waits(time): elapsed += time
            case .switchedOn: trusted = true
            case .switchedOff: trusted = false
            case .listChanges: companion.listChanged(elapsed: elapsed)
            case let .settings(new): settings = new
            }
            elapsed += 0.25
            companion.observe(trusted: trusted, settings: settings, elapsed: elapsed)
        }
    }

    @Test("what the panel says fits what happened", arguments: cases)
    func whenItHappens_thenThePanelSaysSo(example: Case) {
        let starts = [
            "fresh": Run(.fresh, .list), "unknown": Run(.unknown, .list), "wasOn": Run(.wasOn, .list),
            "override": Run(.fresh, .override)
        ]
        let stages = [
            "fresh": example.fresh, "unknown": example.unknown, "wasOn": example.wasOn, "override": example.override
        ]
        for (name, start) in starts {
            var run = start
            let expected = stages[name].flatMap(\.self)
            example.events.forEach { run.handle($0) }
            let shown = run.companion.isVisible ? run.companion.stage : nil
            #expect(shown == expected, "\(name)")
            if expected != nil { #expect(run.companion.offersHelp == example.helps.contains(name), "help, \(name)") }
        }
    }

    @Test("no order of events makes it claim something untrue", arguments: History.allCases, [
        AccessibilityPaneStyle.list, .override
    ])
    func whenAnythingHappensInAnyOrder_thenItNeverMisleads(history: History, style: AccessibilityPaneStyle) {
        let alphabet: [Event] = [
            .waits(0), .waits(2), .waits(41), .switchedOn, .switchedOff, .listChanges,
            .settings(.notRunning), .settings(Self.inFront), .settings(Self.behind), .settings(Self.minimised)
        ]
        var broken: [String] = []
        var looked = 0
        func walk(_ run: Run, _ past: [Event], wasEverOn: Bool, changed: Bool) {
            guard past.count < 5, broken.count < 5 else { return }
            for event in alphabet {
                var next = run
                next.handle(event)
                looked += 1
                let events = past + [event]
                let everOn = wasEverOn || next.trusted
                let listMoved = changed || event == .listChanges
                let says = next.companion
                func rule(_ holds: Bool, _ name: String) {
                    if !holds { broken.append("\(name): \(events) says \(says.stage)") }
                }
                let saysOn = says.stage == .granted || says.stage == .alreadyOn
                if says.isVisible {
                    rule(saysOn == next.trusted, "on is on, off is off")
                    if says.stage == .listedOff {
                        rule(history == .fresh && style == .list && !everOn, "listed and off is a new install")
                    }
                    rule(says.stage != .turnedOff || everOn, "off again was on")
                    rule(says.stage != .stillOff || listMoved, "a change is a change")
                    rule(says.stage != .openTheList || next.settings == .notRunning, "the list is not open")
                    rule(!(saysOn && says.offersHelp), "no help once on")
                }
                if run.companion.phase == .ended {
                    rule(says.phase == .ended && !says.isVisible, "closed stays closed")
                    continue
                }
                if next.trusted { rule(says.isVisible || says.phase == .ended, "good news is shown") }
                walk(next, events, wasEverOn: everOn, changed: listMoved)
            }
        }
        walk(Run(history, style), [], wasEverOn: false, changed: false)
        #expect(broken.isEmpty, "\(broken)")
        #expect(looked > 50_000, "the walk ended early: \(looked)")
    }
}
