import AppKit

/// A mouse button (the middle one unless the user chose another) as a second way to drive the row: hold it, move sideways, release.
/// Each mouse event becomes a three-finger `TouchFrame`, so the recognizer and the row work as with the trackpad.
/// It only listens: apps still get the click, and a press that does not move stays a normal click.
final class MouseSource {
    /// Called on the main thread with each frame, and with `start` when the press has moved far enough sideways.
    var onFrame: ((TouchFrame) -> Void)?
    var onStart: (() -> Void)?

    var isEnabled = false {
        didSet { if isEnabled != oldValue { update() } }
    }

    /// The `NSEvent.buttonNumber` it follows.
    var button = 2

    /// Not a trackpad: the recognizer keeps one device per touch.
    static let device: UInt = .max

    private var monitors: [Any] = []
    private var origin: CGPoint?
    private var started = false

    private func update() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        origin = nil
        guard isEnabled else { return }
        let mask: NSEvent.EventTypeMask = [.otherMouseDown, .otherMouseDragged, .otherMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] in self?.handle($0) }) {
            monitors.append(global)
        }
        // Events over Multiverse's own windows (Settings) do not reach the global monitor.
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] in self?.handle($0); return $0 }) {
            monitors.append(local)
        }
    }

    private func handle(_ event: NSEvent) {
        guard event.buttonNumber == button else { return }
        let location = NSEvent.mouseLocation
        switch event.type {
        case .otherMouseDown:
            origin = location
            started = false
            send(location, time: event.timestamp)
        case .otherMouseDragged:
            guard let origin else { return }
            send(location, time: event.timestamp)
            if !started, abs(location.x - origin.x) >= Config.mouseStartDistance,
               abs(location.x - origin.x) > abs(location.y - origin.y) {
                started = true
                onStart?()
            }
        case .otherMouseUp:
            guard origin != nil else { return }
            origin = nil
            onFrame?(TouchFrame(device: Self.device, timestamp: event.timestamp, points: []))
        default:
            break
        }
    }

    /// Three points around the place the mouse has moved to, in trackpad widths from the press.
    private func send(_ location: CGPoint, time: Double) {
        guard let origin else { return }
        let x = 0.5 + (location.x - origin.x) / Config.mouseTrackpadWidth
        let points = [-0.05, 0, 0.05].map { CGPoint(x: x + $0, y: 0.5) }
        onFrame?(TouchFrame(device: Self.device, timestamp: time, points: points))
    }
}
