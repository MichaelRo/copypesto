// SPDX-License-Identifier: MIT
import AVFoundation
import Foundation

/// What the pairing scanner can do with the camera right now (ADR 0121). Every state but `ready` keeps another way in:
/// showing a code instead, or the words.
enum PairingScanAvailability: Equatable {
    /// The camera works, and Pesto may use it.
    case ready
    /// Pesto has not asked yet: explain why before the system asks.
    case needsPermission
    /// The person said no; Settings can change it.
    case denied
    /// A profile or Screen Time turned the camera off; Settings cannot change it here.
    case restricted
    /// Another app or a call is using the camera, or the window is in Split View.
    case busy
    /// This device cannot scan codes.
    case unsupported

    enum Access {
        case notAsked, granted, denied, restricted

        static var current: Access {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: .granted
            case .denied: .denied
            case .restricted: .restricted
            default: .notAsked
            }
        }
    }

    init(supported: Bool, available: Bool, access: Access) {
        guard supported else {
            self = .unsupported
            return
        }
        switch access {
        case .notAsked: self = .needsPermission
        case .denied: self = .denied
        case .restricted: self = .restricted
        case .granted: self = available ? .ready : .busy
        }
    }

    var offersSettings: Bool {
        self == .denied
    }
}
