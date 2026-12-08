import Combine
import Foundation

/// What the user chose, saved between launches. Use from the main thread.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    /// 1 is the normal speed of a transition. 2 is twice as fast.
    static let speedRange: ClosedRange<Double> = 0.5...2
    /// How far the row moves for the same finger travel. 1 is `Config.dockTravelPerTrackpadWidth`
    /// (3.5 Spaces per trackpad width); 0.3 is about one Space, 2 is seven.
    static let sensitivityRange: ClosedRange<Double> = 0.3...(12 / Double(Config.dockTravelPerTrackpadWidth))  // drag: up to 12 Spaces per swipe
    /// Seconds three fingers must rest before the row appears.
    static let holdDelayRange: ClosedRange<Double> = 0.15...1
    /// The joystick's dead zone, as a part of the trackpad width on each side of the center.
    static let deadZoneRange: ClosedRange<Double> = 0.01...0.15

    private static let speedKey = "speed"
    private static let sensitivityKey = "sensitivity"
    private static let dockMovesWithSpaceKey = "dockMovesWithSpace"
    private static let roundedCornersKey = "roundedCorners"
    private static let holdDelayKey = "holdDelay"
    private static let joystickKey = "joystick"
    private static let indicatorKey = "joystickIndicator"
    private static let deadZoneKey = "joystickDeadZone"
    private static let showIndicatorKey = "showIndicator"
    private let defaults = UserDefaults.standard

    /// Seconds three fingers must rest before the row appears.
    @Published var holdDelay: Double {
        didSet { defaults.set(holdDelay, forKey: Self.holdDelayKey) }
    }

    /// The joystick's dead zone: how far the fingers can be from the center, as a part of the trackpad
    /// width, before the row starts to move.
    @Published var deadZone: Double {
        didSet { defaults.set(deadZone, forKey: Self.deadZoneKey) }
    }

    /// "Row speed" for the joystick: the top of the slider is for the drag, the joystick stops at 12 Spaces per second.
    var joystickSensitivity: Double { min(sensitivity, 2) }

    /// False: the row follows the fingers (drag). True: the distance of the fingers from where the hold
    /// ended sets the speed and the direction of the row, and it keeps moving while they rest to the side.
    @Published var joystick: Bool {
        didSet { defaults.set(joystick, forKey: Self.joystickKey) }
    }

    /// How the indicator under the row shows the Space you are on (and, in joystick mode, the fingers against the center).
    @Published var joystickIndicator: JoystickIndicatorStyle {
        didSet { defaults.set(joystickIndicator.rawValue, forKey: Self.indicatorKey) }
    }

    /// Whether the indicator shows under the row, in both modes.
    @Published var showIndicator: Bool {
        didSet { defaults.set(showIndicator, forKey: Self.showIndicatorKey) }
    }

    @Published var speed: Double {
        didSet { defaults.set(speed, forKey: Self.speedKey) }
    }

    /// How far the screens move for a given finger travel on the trackpad.
    @Published var sensitivity: Double {
        didSet { defaults.set(sensitivity, forKey: Self.sensitivityKey) }
    }

    /// True: the Dock and the menu bar are part of each space and move with it.
    /// False: they stay in place and the spaces move below them, as in the macOS transition.
    @Published var dockMovesWithSpace: Bool {
        didSet { defaults.set(dockMovesWithSpace, forKey: Self.dockMovesWithSpaceKey) }
    }

    /// True: each space has the corner shape of the display during a transition. False: its corners are square.
    @Published var roundedCorners: Bool {
        didSet { defaults.set(roundedCorners, forKey: Self.roundedCornersKey) }
    }

    private init() {
        dockMovesWithSpace = (defaults.object(forKey: Self.dockMovesWithSpaceKey) as? Bool) ?? true
        roundedCorners = (defaults.object(forKey: Self.roundedCornersKey) as? Bool) ?? true

        let stored = defaults.double(forKey: Self.speedKey)
        speed = stored > 0 ? min(max(stored, Self.speedRange.lowerBound), Self.speedRange.upperBound) : 1

        joystick = defaults.bool(forKey: Self.joystickKey)
        joystickIndicator = defaults.string(forKey: Self.indicatorKey).flatMap(JoystickIndicatorStyle.init(rawValue:)) ?? .track
        showIndicator = (defaults.object(forKey: Self.showIndicatorKey) as? Bool) ?? true
        let storedDeadZone = defaults.double(forKey: Self.deadZoneKey)
        deadZone = storedDeadZone > 0
            ? min(max(storedDeadZone, Self.deadZoneRange.lowerBound), Self.deadZoneRange.upperBound) : Double(Config.joystickDeadZone)
        let storedHold = defaults.double(forKey: Self.holdDelayKey)
        holdDelay = storedHold > 0
            ? min(max(storedHold, Self.holdDelayRange.lowerBound), Self.holdDelayRange.upperBound) : Config.holdDelay

        let storedSensitivity = defaults.double(forKey: Self.sensitivityKey)
        sensitivity = storedSensitivity > 0
            ? min(max(storedSensitivity, Self.sensitivityRange.lowerBound), Self.sensitivityRange.upperBound) : 1
    }
}
