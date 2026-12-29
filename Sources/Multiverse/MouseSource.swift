import AppKit
import os

/// A mouse button (the middle one unless the user chose another) as a second way to drive the row: hold it, move sideways, release.
/// Each mouse event becomes a three-finger `TouchFrame`, so the recognizer and the row work as with the trackpad.
/// It only listens: apps still get the click, and a press that does not move stays a normal click.
/// Only the press comes as an event. An app can start to drag a file with that button (IntelliJ does), and macOS then
/// reports no movement to others, so the pointer and the button are read by a timer until the release.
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

    private let log = Logger(subsystem: "io.github.wiciow.multiverse", category: "gesture")
    private var monitors: [Any] = []
    private var origin: CGPoint?
    private var started = false
    private var timer: Timer?
    /// An app drags something with the button. It must see the release before the Space changes, or the drag goes on
    /// until the user is back in that app.
    private(set) static var appDrags = false
    private var dragCount = 0
    /// From the start of the row until shortly after the release, so a file an app drags is not dropped anywhere.
    private let catcher = ClickCatcher(size: 300)

    private func update() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        release()
        guard isEnabled else { return }
        let mask: NSEvent.EventTypeMask = .otherMouseDown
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
        release()
        let location = NSEvent.mouseLocation
        origin = location
        started = false
        Self.appDrags = false
        dragCount = NSPasteboard(name: .drag).changeCount
        send(location)
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in self?.track() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func track() {
        guard let origin else { return release() }
        guard NSEvent.pressedMouseButtons & (1 << button) != 0 else { return release() }
        // A drag starts by writing to this pasteboard.
        if !Self.appDrags, NSPasteboard(name: .drag).changeCount != dragCount {
            Self.appDrags = true
            log.notice("an app drags something with the mouse button")
        }
        let location = NSEvent.mouseLocation
        send(location)
        if !started, abs(location.x - origin.x) >= Config.mouseStartDistance,
           abs(location.x - origin.x) > abs(location.y - origin.y) {
            started = true
            onStart?()
        }
        if started { catcher.show() }
    }

    private func release() {
        timer?.invalidate()
        timer = nil
        guard origin != nil else { return }
        origin = nil
        onFrame?(TouchFrame(device: Self.device, timestamp: ProcessInfo.processInfo.systemUptime, points: []))
        // The drop comes just after the release.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            if self?.timer == nil { self?.catcher.hide() }
        }
    }

    /// Three points around the place the mouse has moved to, in trackpad widths from the press.
    private func send(_ location: CGPoint) {
        guard let origin else { return }
        let x = 0.5 + (location.x - origin.x) / Config.mouseTrackpadWidth
        let points = [-0.05, 0, 0.05].map { CGPoint(x: x + $0, y: 0.5) }
        onFrame?(TouchFrame(device: Self.device, timestamp: ProcessInfo.processInfo.systemUptime, points: points))
    }
}
