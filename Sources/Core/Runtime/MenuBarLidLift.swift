// SPDX-License-Identifier: MIT

/// When the menu bar jar lifts its lid (ADR 0101). A capture is an event, so it may move although a menu bar state
/// change stays instant. This decides the schedule and the guards; the app draws the frames. It holds a lift in
/// progress
/// and when the last one began, so a burst of copies is one lift.
public struct MenuBarLidLift: Sendable, Equatable {
    public enum Frame: Sendable, Equatable {
        case rising
        case peak
        case settling
        /// The image the current state calls for, not a frame of its own.
        case rest
    }

    public struct Step: Sendable, Equatable {
        public let frame: Frame
        public let offset: Duration

        public init(frame: Frame, offset: Duration) {
            self.frame = frame
            self.offset = offset
        }
    }

    /// What is true when a clip is stored. A lift needs none of the first five and an icon a person can see.
    public struct Conditions: Sendable, Equatable {
        public var reduceMotion: Bool
        public var historyLocked: Bool
        public var contentHidden: Bool
        public var capturePaused: Bool
        public var menuOpen: Bool
        public var iconOnScreen: Bool

        public init(
            reduceMotion: Bool = false,
            historyLocked: Bool = false,
            contentHidden: Bool = false,
            capturePaused: Bool = false,
            menuOpen: Bool = false,
            iconOnScreen: Bool = true
        ) {
            self.reduceMotion = reduceMotion
            self.historyLocked = historyLocked
            self.contentHidden = contentHidden
            self.capturePaused = capturePaused
            self.menuOpen = menuOpen
            self.iconOnScreen = iconOnScreen
        }

        /// A badged state never shows the lifted base image, so it never lifts.
        var allowsLift: Bool {
            !reduceMotion && !historyLocked && !contentHidden && !capturePaused && !menuOpen && iconOnScreen
        }
    }

    public enum Phase: Sendable, Equatable {
        case idle
        case lifting
    }

    /// The lid rises 1 pt at 0 to 80 ms (eased out), holds to 140 ms and settles by 260 ms (eased in); the image
    /// changes
    /// only on whole pixels: the first frame at 0 ms, the peak at 40, the settling frame at 200, the resting image at
    /// 244.
    public static let steps: [Step] = [
        Step(frame: .rising, offset: .milliseconds(0)),
        Step(frame: .peak, offset: .milliseconds(40)),
        Step(frame: .settling, offset: .milliseconds(200)),
        Step(frame: .rest, offset: .milliseconds(244))
    ]

    /// No two lifts begin closer than this.
    public static let minimumInterval = Duration.milliseconds(400)

    public private(set) var phase = Phase.idle
    private var lastStart: ContinuousClock.Instant?

    public init() {}

    /// The steps to run, or nil when this clip changes nothing: a condition forbids it or the last
    /// one began under 400 ms ago (a lift lasts 244 ms, so the window also covers one still running). A refused signal
    /// leaves no trace.
    public mutating func clipStored(at now: ContinuousClock.Instant, conditions: Conditions) -> [Step]? {
        guard conditions.allowsLift else { return nil }
        if let lastStart, now - lastStart < Self.minimumInterval { return nil }
        lastStart = now
        phase = .lifting
        return Self.steps
    }

    /// The last step ran.
    public mutating func finish() {
        phase = .idle
    }

    /// A state change or Reduce Motion ended the lift early. True when one was running, so the caller puts the image
    /// for the current state back.
    public mutating func cancel() -> Bool {
        defer { phase = .idle }
        return phase == .lifting
    }
}
