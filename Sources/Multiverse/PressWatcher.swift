import CoreGraphics
import Foundation

/// Takes a click of the trackpad made while three fingers touch, so it clicks nothing, and reports it.
/// Its event tap exists only while `isWatching` is true (three fingers down) or a taken press is not
/// released yet: a tap whose app loses Accessibility holds every click of the user, so it never stays.
final class PressWatcher {
    var onPress: (() -> Void)?
    var isWatching = false {
        didSet { if isWatching != oldValue { update() } }
    }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// A press was taken: its drags and its release are taken too.
    private var pressed = false

    private func update() {
        if isWatching || pressed { install() } else { remove() }
    }

    private func install() {
        guard tap == nil else { return }
        let types: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1.rawValue }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, context in
                let watcher = Unmanaged<PressWatcher>.fromOpaque(context!).takeUnretainedValue()
                return watcher.handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        self.source = source
    }

    private func remove() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        source = nil
    }

    // On the main thread: the tap's source is on the main run loop.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .leftMouseDown where isWatching:
            pressed = true
            onPress?()
            return nil
        case .leftMouseDragged where pressed:
            return nil
        case .leftMouseUp where pressed:
            pressed = false
            // Not from inside the tap's own callback.
            DispatchQueue.main.async { self.update() }
            return nil
        default:
            break
        }
        return Unmanaged.passUnretained(event)
    }
}
