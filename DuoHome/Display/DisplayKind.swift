import SwiftUI
import UIKit

// Phase 17: where DuoHome is drawing. One place picks it (RootView on the iPhone, ExternalRoot on
// a TV or the glasses) and every tab reads it from the environment and through ConsoleLayout.

/// The iPhone Duo's inner display, its outer display (compact layout), or a TV / XREAL One Pro.
enum DisplayKind: Equatable {
    case inner
    case outer
    case tv

    var isOuter: Bool { self == .outer }
    var isTV: Bool { self == .tv }

    /// The iPhone's own window. The outer display is compact width (compact both ways in
    /// landscape); the inner display is regular both ways. Folding is a resize, so this is
    /// worked out from the size classes every time, never from the device or orientation.
    static func phone(horizontal: UserInterfaceSizeClass?, vertical: UserInterfaceSizeClass?,
                      choice: OuterLayoutChoice) -> DisplayKind {
        let compact = horizontal == .compact || vertical == .compact
        guard compact else { return .inner }
        return choice == .compact ? .outer : .inner
    }
}

private struct DisplayKindKey: EnvironmentKey {
    static let defaultValue: DisplayKind = .inner
}

extension EnvironmentValues {
    var displayKind: DisplayKind {
        get { self[DisplayKindKey.self] }
        set { self[DisplayKindKey.self] = newValue }
    }
}

// MARK: - Settings › Display

/// What the outer display shows.
enum OuterLayoutChoice: String, CaseIterable, Identifiable {
    case compact
    case inner

    static let storageKey = "display.outerLayout"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: return "Compact layout"
        case .inner: return "Same as the inner display"
        }
    }
}

/// How big everything is on a TV or the glasses. DuoHome lays out a 16:9 screen this many points
/// tall and scales it up to fill the display, so a 1080p TV and a 4K TV look the same.
enum TVSize: String, CaseIterable, Identifiable {
    case standard
    case larger

    static let storageKey = "display.tvSize"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Standard"
        case .larger: return "Larger"
        }
    }

    var logicalHeight: CGFloat {
        switch self {
        case .standard: return 720
        case .larger: return 600
        }
    }
}

/// Room left at the edges for TVs that crop them (overscan).
enum TVMargin: String, CaseIterable, Identifiable {
    case none
    case small
    case large

    static let storageKey = "display.tvMargin"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "None"
        case .small: return "Small"
        case .large: return "Large"
        }
    }

    /// Of the screen's height, on every side.
    var fraction: CGFloat {
        switch self {
        case .none: return 0
        case .small: return 0.035
        case .large: return 0.065
        }
    }
}
