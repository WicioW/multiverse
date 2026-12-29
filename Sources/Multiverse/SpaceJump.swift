import AppKit
import os

/// Goes to a Space with no permission at all: our own invisible window is put on that Space and shown while this
/// app is active, and the Dock then goes there in one jump, as it does for a click on an app's icon. About 0.4 s
/// for any distance, below the overlay. Swipes for the Dock (`ds_post_switch`) are faster to the next Space, but
/// from macOS 27.3 they need System & App Protection Override.
///
/// Multiverse then takes no events: `SystemSwipe` stops the macOS swipe during the gesture, and `ClickCatcher` takes
/// the clicks.
final class SpaceJump {
    /// From macOS 27.3 on. Before it, Multiverse has the permission and switches directly.
    static let isOn: Bool = {
        if #available(macOS 27.3, *) { return true }
        return false
    }()

    /// From the start until the app of the new Space is in front.
    private(set) var isBusy = false
    /// How many jumps the Dock dropped that began before the release.
    private(set) var earlyDrops = 0

    private let log = Logger(subsystem: "io.github.wiciow.multiverse", category: "spaces")
    private var timer: Timer?
    private var activation: NSObjectProtocol?

    private lazy var window: NSWindow = {
        let window = JumpWindow(contentRect: NSRect(x: 0, y: 0, width: 60, height: 60), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // Fully clear, a window does not count as one to go to.
        window.alphaValue = 0.02
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.animationBehavior = .none
        window.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        return window
    }()

    init() {
        // On an empty desktop our window stays, or macOS goes back to the app it was in. It leaves with the next app.
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let self, !self.isBusy, app != NSRunningApplication.current else { return }
            self.window.orderOut(nil)
        }
    }

    deinit {
        timer?.invalidate()
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
    }

    /// False when macOS has no way to put the window on that Space. The app there comes to the front only once
    /// `mayFinish` says so: a jump can start while the fingers still choose.
    func go(to space: UInt64, on screen: NSScreen, mayFinish: @escaping () -> Bool = { true }) -> Bool {
        timer?.invalidate()
        window.setFrameOrigin(NSPoint(x: screen.frame.midX, y: screen.frame.midY))
        // Shown once, the window exists for the window server and can be moved.
        window.orderBack(nil)
        guard Spaces.move(windowNumber: window.windowNumber, to: space) else {
            window.orderOut(nil)
            isBusy = false
            return false
        }
        isBusy = true
        let early = !mayFinish()
        show(on: space)

        let started = CACurrentMediaTime()
        // Read after the start, which it would only hold up. Our own windows are not in the list.
        let next = Spaces.bigAppNames(on: screen.displayID, minCoverage: 0.005)[space]?.first
            .flatMap { NSRunningApplication(processIdentifier: $0.pid) }
        var arrived = 0
        var triedAgain = false
        var landed: CFTimeInterval?
        let timer = Timer(timeInterval: 0.01, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            let now = CACurrentMediaTime()
            guard let since = landed else {
                if arrived > 0 || Spaces.layout(for: screen).map({ $0.spaceIDs[$0.currentIndex] == space }) ?? false {
                    if arrived == 0 { arrived = Int((now - started) * 1000) }
                    guard mayFinish() else { return }
                    landed = now
                    // The window stays until that app is in front: without it macOS goes back to the old app.
                    if let next {
                        NSApp.yieldActivation(to: next)
                        next.activate(from: .current, options: [])
                    }
                } else if now - started > 0.6, !triedAgain {
                    // The Dock drops a jump when three fingers touch the trackpad just then.
                    triedAgain = true
                    if early { self.earlyDrops += 1 }
                    self.log.notice("jump to space \(space) dropped: trying again")
                    self.show(on: space)
                } else if now - started > 1.5 {
                    self.log.error("jump to space \(space) did not arrive")
                    self.window.orderOut(nil)
                    self.finish(timer)
                }
                return
            }
            let inFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == next?.processIdentifier
            guard next == nil || inFront || now - since > 0.4 else { return }
            if next != nil { self.window.orderOut(nil) }
            self.log.notice("jumped to space \(space) in \(arrived) ms, \(next?.localizedName ?? "no app", privacy: .public) in front after \(Int((now - since) * 1000)) ms more: \(next == nil || inFront)")
            self.finish(timer)
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        return true
    }

    /// The step the Dock follows: our window comes to the front on a Space that is not on screen.
    private func show(on space: UInt64) {
        window.orderOut(nil)
        _ = Spaces.move(windowNumber: window.windowNumber, to: space)
        // Key before the app is active: AppKit brings the key window forward then, and with the Settings window as
        // the key one the Dock would go to its Space instead.
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.orderFrontRegardless()
    }

    private func finish(_ timer: Timer) {
        timer.invalidate()
        self.timer = nil
        isBusy = false
    }
}

private final class JumpWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}
