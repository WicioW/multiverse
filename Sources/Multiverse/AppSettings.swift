import AppKit
import Combine

/// What the user chose, saved between launches. Use from the main thread.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    /// 1 is the normal speed of a transition. 2 is twice as fast.
    static let speedRange: ClosedRange<Double> = 0.5...2
    /// How far the row moves for the same finger travel. 1 is `Config.dockTravelPerTrackpadWidth`
    /// (3.5 Spaces per trackpad width); 0.3 is about one Space, 2 is seven.
    static let sensitivityRange: ClosedRange<Double> = 0.3...(20 / Double(Config.dockTravelPerTrackpadWidth))  // drag: up to 20 Spaces per swipe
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
    private static let startGestureKey = "startGesture"
    private static let startKeyKey = "startKey"
    private static let mouseStartKey = "mouseStart"
    private static let mouseButtonKey = "mouseButton"
    private static let mouseJoystickKey = "mouseJoystick"
    private static let mouseSensitivityKey = "mouseSensitivity"
    private static let mouseDeadZoneKey = "mouseDeadZone"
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
    var joystickSensitivity: Double { min(activeSensitivity, 2) }

    /// True while the middle mouse button drives the row: the movement then reads the Mouse settings.
    var mouseActive = false
    var activeJoystick: Bool { mouseActive ? mouseJoystick : joystick }
    var activeSensitivity: Double { mouseActive ? mouseSensitivity : sensitivity }
    var activeDeadZone: Double { mouseActive ? mouseDeadZone : deadZone }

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

    /// How three fingers start the row. Only this one does.
    @Published var startGesture: StartGesture {
        didSet { defaults.set(startGesture.rawValue, forKey: Self.startGestureKey) }
    }

    /// The key for `StartGesture.key`.
    @Published var startKey: StartKey {
        didSet { defaults.set(startKey.rawValue, forKey: Self.startKeyKey) }
    }

    /// True: holding `mouseButton` and moving sideways also starts the row.
    @Published var mouseStart: Bool {
        didSet { defaults.set(mouseStart, forKey: Self.mouseStartKey) }
    }

    /// The mouse button that starts the row, as `NSEvent.buttonNumber`: 2 is the middle one (the wheel). Never
    /// 0 or 1: the left and right buttons would start the row on every drag.
    @Published var mouseButton: Int {
        didSet { defaults.set(mouseButton, forKey: Self.mouseButtonKey) }
    }

    /// The Mouse page's own gesture type, row speed and dead zone, as `joystick`, `sensitivity` and `deadZone` for the trackpad.
    @Published var mouseJoystick: Bool {
        didSet { defaults.set(mouseJoystick, forKey: Self.mouseJoystickKey) }
    }
    @Published var mouseSensitivity: Double {
        didSet { defaults.set(mouseSensitivity, forKey: Self.mouseSensitivityKey) }
    }
    @Published var mouseDeadZone: Double {
        didSet { defaults.set(mouseDeadZone, forKey: Self.mouseDeadZoneKey) }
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
        startGesture = defaults.string(forKey: Self.startGestureKey).flatMap(StartGesture.init(rawValue:)) ?? .hold
        startKey = defaults.string(forKey: Self.startKeyKey).flatMap(StartKey.init(rawValue:)) ?? .option
        mouseStart = defaults.bool(forKey: Self.mouseStartKey)
        mouseButton = max(defaults.object(forKey: Self.mouseButtonKey) as? Int ?? 2, 2)
        mouseJoystick = defaults.bool(forKey: Self.mouseJoystickKey)
        let storedMouseSensitivity = defaults.double(forKey: Self.mouseSensitivityKey)
        mouseSensitivity = storedMouseSensitivity > 0
            ? min(max(storedMouseSensitivity, Self.sensitivityRange.lowerBound), Self.sensitivityRange.upperBound) : 1
        let storedMouseDeadZone = defaults.double(forKey: Self.mouseDeadZoneKey)
        mouseDeadZone = storedMouseDeadZone > 0
            ? min(max(storedMouseDeadZone, Self.deadZoneRange.lowerBound), Self.deadZoneRange.upperBound) : Double(Config.joystickDeadZone)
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

/// How three fingers start the row.
enum StartGesture: String, CaseIterable, Identifiable {
    /// Rest still for the hold time.
    case hold
    /// A short tap, then a second touch that stays.
    case tapHold
    /// Touch while a key is held.
    case key
    /// Press the trackpad until it clicks. The click goes nowhere else.
    case press

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hold: return "Hold still"
        case .tapHold: return "Tap, then hold"
        case .key: return "Hold a key"
        case .press: return "Press"
        }
    }

    var text: String {
        switch self {
        case .hold: return "Rest three fingers on the trackpad without moving them."
        case .tapHold: return "Tap with three fingers, then put them back down and keep them there."
        case .key: return "Hold the key below and touch the trackpad with three fingers."
        case .press: return "Press the trackpad with three fingers until it clicks. The click goes nowhere else."
        }
    }
}

/// A key that starts the row while three fingers touch. fn is left out: on its own it opens the emoji picker.
enum StartKey: String, CaseIterable, Identifiable {
    case command, option, control, shift

    var id: String { rawValue }

    var title: String {
        switch self {
        case .command: return "⌘ Command"
        case .option: return "⌥ Option"
        case .control: return "⌃ Control"
        case .shift: return "⇧ Shift"
        }
    }

    var symbol: String {
        switch self {
        case .command: return "⌘"
        case .option: return "⌥"
        case .control: return "⌃"
        case .shift: return "⇧"
        }
    }

    var flags: NSEvent.ModifierFlags {
        switch self {
        case .command: return .command
        case .option: return .option
        case .control: return .control
        case .shift: return .shift
        }
    }
}
