import AppKit
import os

private let log = Logger(subsystem: "io.github.wiciow.multiverse", category: "gesture")

/// Turns raw touch frames into a horizontal three (or four) finger drag.
/// All distances are fractions of the trackpad width; positive is to the right.
final class SwipeRecognizer {
    /// Three fingers are down, direction not known yet.
    var onArm: (() -> Void)?
    /// The touch ended, or became something else, before a horizontal drag started.
    var onDisarm: (() -> Void)?
    var onBegin: (() -> Void)?
    /// Seconds of rest that start a drag. Nil: a rest does nothing.
    var holdDelay: Double?
    /// True: a drag that moves before the hold is not ours. It is ignored until the fingers lift.
    var requiresHold = false
    /// True: a short three-finger tap, then a second touch soon after, starts the drag at once.
    var tapToStart = false
    /// A key that, held while the fingers touch, starts the drag at once. Empty: none.
    var startKey: NSEvent.ModifierFlags = []
    /// True: only `startNow` starts the drag. Movement before it does not end the touch: a press moves the fingers.
    var waitsForPress = false
    var onChange: ((_ dx: CGFloat) -> Void)?
    /// `velocity` is trackpad widths per second. `cancelled` means the drag must snap back.
    var onEnd: ((_ velocity: CGFloat, _ cancelled: Bool) -> Void)?

    private enum State {
        case idle
        case pending
        case active
        /// Wait for the fingers to lift.
        case ignored
    }

    private static let fingerRange = 3...4

    private var state = State.idle {
        // Diagnostic: a few lines per three-finger touch, to find a recognizer that stays stuck.
        didSet { if state != oldValue { log.notice("recognizer \(String(describing: oldValue), privacy: .public) -> \(String(describing: self.state), privacy: .public)") } }
    }
    private var device: UInt = 0
    private var fingerCount = 0
    private var start = CGPoint.zero
    private var startTime: Double = 0
    private var origin: CGFloat = 0
    private var lastDX: CGFloat = 0
    private var history: [(time: Double, dx: CGFloat)] = []
    /// When the last three-finger tap ended. Nil: no tap waits for its second touch.
    private var lastTapEnd: Double?
    private var lastCentroid = CGPoint.zero
    private var lastTime: Double = 0

    func handle(_ frame: TouchFrame) {
        if state != .idle, frame.device != device { return }

        let count = frame.points.count
        let centroid = Self.centroid(of: frame.points)

        switch state {
        case .idle:
            guard count >= Self.fingerRange.lowerBound else { return }
            device = frame.device
            guard count <= Self.fingerRange.upperBound else {
                state = .ignored
                return
            }
            state = .pending
            fingerCount = count
            start = centroid
            startTime = frame.timestamp
            lastCentroid = centroid
            lastTime = frame.timestamp
            onArm?()
            let afterTap = tapToStart && lastTapEnd.map { frame.timestamp - $0 < Config.tapGap } ?? false
            lastTapEnd = nil
            if afterTap || keyDown {
                log.notice("start: \(afterTap ? "tap, then hold" : "key", privacy: .public)")
                activate(at: centroid, time: frame.timestamp)
            }

        case .pending:
            if count < Self.fingerRange.lowerBound {
                // A short touch that did not move is a tap: a second touch soon after starts the drag.
                if frame.timestamp - startTime < Config.tapMaxDuration {
                    lastTapEnd = frame.timestamp
                }
                state = .idle
                onDisarm?()
                return
            }
            if count > Self.fingerRange.upperBound {
                state = .ignored
                onDisarm?()
                return
            }
            if count != fingerCount {
                fingerCount = count
                start = centroid
                startTime = frame.timestamp
                return
            }
            lastCentroid = centroid
            lastTime = frame.timestamp
            if waitsForPress { return }
            let dx = centroid.x - start.x
            let dy = centroid.y - start.y
            // Still inside the slop: the fingers rest. A long enough rest starts the drag with no movement.
            let resting = abs(dx) < Config.directionSlop && abs(dy) < Config.directionSlop
            // The key can also come after the fingers.
            let held = (resting && (holdDelay.map { frame.timestamp - startTime >= $0 } ?? false)) || keyDown
            if !held, requiresHold, !resting {
                state = .ignored
                onDisarm?()
                return
            }
            if held || (abs(dx) >= Config.directionSlop && abs(dx) > abs(dy) * 1.2) {
                activate(at: centroid, time: frame.timestamp)
            } else if abs(dy) >= Config.directionSlop {
                state = .ignored
                onDisarm?()
            }

        case .active:
            if count < Self.fingerRange.lowerBound {
                // The lift frame is not used for position: the centroid jumps when a finger leaves.
                let velocity = releaseVelocity(at: frame.timestamp)
                state = .idle
                onEnd?(velocity, false)
                return
            }
            if count > Self.fingerRange.upperBound {
                state = .ignored
                onEnd?(0, true)
                return
            }
            if count != fingerCount {
                fingerCount = count
                origin = centroid.x - lastDX
            }
            let dx = centroid.x - origin
            lastDX = dx
            history.append((frame.timestamp, dx))
            while let first = history.first, frame.timestamp - first.time > 0.1, history.count > 2 {
                history.removeFirst()
            }
            onChange?(dx)

        case .ignored:
            if count < Self.fingerRange.lowerBound {
                state = .idle
            }
        }
    }

    /// Starts the drag now, if the fingers are down and it has not started: for a press of the trackpad.
    func startNow() {
        guard state == .pending else { return }
        log.notice("start: press")
        activate(at: lastCentroid, time: lastTime)
    }

    private var keyDown: Bool {
        !startKey.isEmpty && NSEvent.modifierFlags.contains(startKey)
    }

    private func activate(at centroid: CGPoint, time: Double) {
        state = .active
        // Measure from here so the first frame does not jump by the slop distance.
        origin = centroid.x
        lastDX = 0
        history = [(time, 0)]
        onBegin?()
    }

    /// Ends an active drag from outside, for example when frames stop arriving.
    func reset() {
        state = .idle
        history.removeAll()
    }

    private func releaseVelocity(at time: Double) -> CGFloat {
        guard let first = history.first, let last = history.last else { return 0 }
        let span = last.time - first.time
        // Fingers that stopped before the lift have no velocity.
        guard span > 0.012, time - last.time < 0.08 else { return 0 }
        return (last.dx - first.dx) / CGFloat(span)
    }

    private static func centroid(of points: [CGPoint]) -> CGPoint {
        guard !points.isEmpty else { return .zero }
        var x: CGFloat = 0
        var y: CGFloat = 0
        for point in points {
            x += point.x
            y += point.y
        }
        return CGPoint(x: x / CGFloat(points.count), y: y / CGFloat(points.count))
    }
}
