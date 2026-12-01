import AppKit
import ApplicationServices
import CDockSwipe
import os
import ServiceManagement

/// Multiverse: hold three fingers still, then swipe through a row of all spaces.
/// A swipe with no hold is left to macOS, or to Interspace when it runs.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let loginItemSetUpKey = "loginItemSetUp"
    /// Posted with `["active": Bool]` while a row gesture (or a visit of all spaces) runs. Interspace,
    /// with its patch, stands aside for that time: it does not take the swipe and lets our switches through.
    static let activeNotification = Notification.Name("com.cnrad.interspace.standAside")

    private var statusItem: NSStatusItem?
    private let controller = TransitionController()
    private let updater = Updater()
    private static let supportURL = URL(string: "https://ko-fi.com/wiciow")!
    private var permissionTimer: Timer?

    private var hasAccessibility = false
    private var hasScreenRecording = false
    /// The gesture tap could not be made at the start of the last gesture.
    private var tapFailed = false
    /// Our gesture runs, and with it the gesture tap.
    private var gestureActive = false
    private var hasTrackpad = false

    private let log = Logger(subsystem: "io.github.wiciow.multiverse", category: "state")
    private var lastStatus = ""
    private var heartbeat: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()
        updater.relaunch = { [weak self] in self?.relaunch() }
        updater.startChecking()

        // Open at login is on by default. This runs one time, so a later choice in the menu stays.
        if !UserDefaults.standard.bool(forKey: Self.loginItemSetUpKey) {
            UserDefaults.standard.set(true, forKey: Self.loginItemSetUpKey)
            setOpensAtLogin(true)
        }

        controller.hideMenuBarIcon = { [weak self] screen in
            self?.hideIconForLoader(on: screen)
        }
        controller.showMenuBarIcon = { [weak self] in
            self?.statusItem?.button?.alphaValue = 1
        }
        controller.onBusyChanged = { [weak self] busy in
            // The gesture tap exists only during our own gesture (from the hold until the switch is done).
            // A tap whose app loses Accessibility holds every event of the user until the app ends, so outside
            // a gesture there is none to hold anything. It also swallows the real swipe only then, so other
            // swipes reach macOS or Interspace.
            self?.gestureActive = busy
            if busy {
                let made = ds_tap_install()
                ds_tap_set_suppress(made)
                if made != !(self?.tapFailed ?? false) { self?.tapFailed = !made; self?.log.notice("gesture tap made: \(made)") }
            } else {
                ds_tap_remove()
            }
            DistributedNotificationCenter.default().postNotificationName(
                Self.activeNotification, object: nil, userInfo: ["active": busy], deliverImmediately: true
            )
        }

        MultitouchMonitor.shared.onFrame = { [weak self] frame in
            self?.controller.handle(frame)
        }
        hasTrackpad = MultitouchMonitor.shared.start()

        // Both prompts appear one time. The timer below sees the result.
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(prompt)
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
        }

        // macOS posts this (undocumented) notice when the Accessibility list changes, for any app, and does not
        // say which. A running process cannot trust its own reading of the permission after that:
        // AXIsProcessTrusted() can keep the old answer for a long time. So a fresh copy of the app reads it
        // (`--ax-status`). When the answer is not what this process believes, it starts again: a process that got
        // the permission late cannot make the gesture tap, and one that lost it must not keep a tap.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            self?.accessibilityListChanged()
        }

        evaluate()

        // Diagnostic: once a minute, how many trackpad callbacks came in. Moving the pointer makes callbacks,
        // so 0 after use of the trackpad means the private framework stopped.
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.log.notice("heartbeat: trackpad callbacks \(MultitouchMonitor.shared.takeCallbackCount()), devices \(MultitouchMonitor.shared.deviceCount), \(self.controller.debugState, privacy: .public)")
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        heartbeat = timer

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        // No visit of all spaces at launch (Interspace may do its own then): each space is captured when
        // the user arrives on it.
        workspace.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.onBusyChanged?(false)
    }

    /// Turns the row on only when every part it needs works.
    private func evaluate() {
        hasAccessibility = AXIsProcessTrusted()
        let screenRecording = CGPreflightScreenCaptureAccess()
        if screenRecording, !hasScreenRecording {
            controller.prewarm()
        }
        hasScreenRecording = screenRecording

        if !hasTrackpad {
            hasTrackpad = MultitouchMonitor.shared.start()
        }

        let active = hasAccessibility && hasScreenRecording && hasTrackpad && Spaces.isAvailable
        let status = "active=\(active) accessibility=\(hasAccessibility) screenRecording=\(hasScreenRecording) "
            + "trackpad=\(hasTrackpad) spaces=\(Spaces.isAvailable)"
        if status != lastStatus {
            lastStatus = status
            log.notice("\(status, privacy: .public)")
        }

        controller.isEnabled = active
        statusItem?.button?.appearsDisabled = !active
        updatePolling()
    }

    /// `evaluate` runs every 2 s only while something is missing: a permission not given yet, or no trackpad.
    /// When everything works there is no timer: a change of Accessibility comes as a notice (see above).
    private func updatePolling() {
        let needed = !(hasAccessibility && hasScreenRecording && hasTrackpad)
        if needed, permissionTimer == nil {
            let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.evaluate() }
            timer.tolerance = 0.5
            RunLoop.main.add(timer, forMode: .common)
            permissionTimer = timer
        } else if !needed, permissionTimer != nil {
            permissionTimer?.invalidate()
            permissionTimer = nil
        }
    }

    @objc private func didWake() {
        // The contact callbacks can stop after sleep.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            self.hasTrackpad = MultitouchMonitor.shared.start()
            self.log.notice("wake: trackpad restarted \(self.hasTrackpad)")
            self.evaluate()
        }
    }

    @objc private func spaceChanged() {
        controller.captureCurrentSpace()
    }

    @objc private func screensChanged() {
        controller.displaysChanged()
        hasTrackpad = MultitouchMonitor.shared.start()
        evaluate()
    }

    // MARK: - Menu

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = MenuBarIcon.image()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    /// Hides the icon and gives its place on `screen`, for the loader on the cover of the visit of all spaces.
    private func hideIconForLoader(on screen: NSScreen) -> Overlay.Loader? {
        guard let button = statusItem?.button, let window = button.window,
              window.occlusionState.contains(.visible)
        else { return nil }
        let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
        guard screen.frame.contains(frame) else { return nil }
        let dark = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        button.alphaValue = 0
        return Overlay.Loader(frame: frame, color: CGColor(gray: dark ? 1 : 0, alpha: 1))
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        evaluate()
        menu.removeAllItems()

        let update = actionItem(updater.menuTitle, #selector(updateAction))
        update.isEnabled = !updater.isBusy
        // A green arrow when a new version waits; a plain one for "Check for Updates…".
        if updater.available != nil {
            update.image = Self.symbol("arrow.down.circle.fill", color: .systemGreen)
        } else {
            update.image = Self.symbol("arrow.triangle.2.circlepath", color: nil)
        }
        menu.addItem(update)
        menu.addItem(.separator())

        let settings = AppSettings.shared
        menu.addItem(SliderMenuView(
            title: "Hold before the row appears", value: settings.holdDelay, range: AppSettings.holdDelayRange,
            format: { String(format: "%.2f s", $0) }, onChange: { settings.holdDelay = $0 }
        ).menuItem())
        menu.addItem(SliderMenuView(
            title: "Row speed", value: settings.sensitivity, range: AppSettings.sensitivityRange,
            // Spaces passed for one full trackpad width of finger travel.
            format: { String(format: "%.1f Spaces per swipe", $0 * Config.dockTravelPerTrackpadWidth) },
            onChange: { settings.sensitivity = $0 }
        ).menuItem())
        menu.addItem(.separator())

        let login = actionItem("Open at Login", #selector(toggleOpensAtLogin))
        login.state = opensAtLogin ? .on : .off
        menu.addItem(login)

        var problems: [NSMenuItem] = []
        if !hasAccessibility {
            problems.append(actionItem("Allow Device Control and Data Access…", #selector(openAccessibilitySettings)))
        }
        if !hasScreenRecording {
            problems.append(actionItem("Allow Screen Recording…", #selector(openScreenRecordingSettings)))
        }
        if !hasTrackpad {
            problems.append(infoItem("No trackpad found"))
        }
        if !Spaces.isAvailable {
            problems.append(infoItem("Space list is not available on this macOS version"))
        }
        if hasAccessibility, tapFailed {
            problems.append(infoItem("Could not start the gesture filter"))
        }
        if !problems.isEmpty {
            menu.addItem(.separator())
            problems.forEach(menu.addItem)
            if !hasAccessibility || !hasScreenRecording {
                menu.addItem(actionItem("Relaunch Multiverse", #selector(relaunch)))
            }
        }

        menu.addItem(.separator())
        let support = actionItem("Support on Ko-fi…", #selector(openSupport))
        support.image = Self.symbol("cup.and.saucer.fill", color: nil)
        menu.addItem(support)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        menu.addItem(infoItem("Multiverse \(version)"))
        menu.addItem(NSMenuItem(title: "Quit Multiverse", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    /// An SF Symbol for a menu item. With `color` it keeps that color; without, it follows the menu text.
    private static func symbol(_ name: String, color: NSColor?) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        guard let color else { return image }
        return image?.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [color]))
    }

    private func actionItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func infoItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private var opensAtLogin: Bool {
        SMAppService.mainApp.status == .enabled
    }

    private func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            log.error("open at login: \(error.localizedDescription, privacy: .public)")
        }
    }

    @objc private func toggleOpensAtLogin() {
        setOpensAtLogin(!opensAtLogin)
    }

    @objc private func updateAction() {
        updater.menuAction()
    }

    @objc private func openSupport() {
        NSWorkspace.shared.open(Self.supportURL)
    }

    @objc private func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    @objc private func openScreenRecordingSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    }

    private func open(_ string: String) {
        guard let url = URL(string: string) else { return }
        NSWorkspace.shared.open(url)
    }

    private func accessibilityListChanged() {
        let believed = hasAccessibility
        let busy = gestureActive
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let checker = Process()
            checker.executableURL = Bundle.main.executableURL
            checker.arguments = ["--ax-status"]
            let pipe = Pipe()
            checker.standardOutput = pipe
            let fresh: Bool?
            do {
                try checker.run()
                checker.waitUntilExit()
                let text = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                fresh = text.hasPrefix("1") ? true : text.hasPrefix("0") ? false : nil
            } catch {
                fresh = nil
            }
            DispatchQueue.main.async {
                guard let self else { return }
                // Unknown answer, or during a gesture (the tap exists): start again to be safe.
                if fresh == nil || fresh != believed || busy {
                    self.log.notice("Accessibility changed (now \(String(describing: fresh), privacy: .public), was \(believed)): relaunching")
                    self.relaunchNow()
                } else {
                    self.log.notice("Accessibility list changed, not for this app")
                }
            }
        }
    }

    /// Ends this process at once and opens the app again a moment later. Every event of the user waits while
    /// this process holds a dead tap, so it does not wait for an orderly quit. Interspace gets its swipe back.
    private func relaunchNow() {
        controller.onBusyChanged?(false)
        let opener = Process()
        opener.executableURL = URL(fileURLWithPath: "/bin/sh")
        opener.arguments = ["-c", "sleep 0.5; /usr/bin/open -n \"$0\" --args --replace", Bundle.main.bundlePath]
        try? opener.run()
        exit(0)
    }

    /// Screen Recording access applies only after a new launch.
    @objc private func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        // Without this the new instance sees this one, takes itself for a duplicate, and exits.
        configuration.arguments = ["--replace"]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            DispatchQueue.main.async {
                NSApp.terminate(nil)
            }
        }
    }
}
