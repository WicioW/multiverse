import AppKit
import Combine
import ScreenCaptureKit
import ApplicationServices
import CDockSwipe
import os
import ServiceManagement

/// Multiverse: hold three fingers still, then swipe through a row of all spaces.
/// A swipe with no hold is left to macOS, or to Interspace when it runs.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let loginItemSetUpKey = "loginItemSetUp"
    /// Posted with `["active": Bool]` while a row gesture runs. Interspace,
    /// with its patch, stands aside for that time: it does not take the swipe and lets our switches through.
    static let activeNotification = Notification.Name("com.cnrad.interspace.standAside")

    private var statusItem: NSStatusItem?
    private let controller = TransitionController()
    private let mouse = MouseSource()
    private var mouseWatch: AnyCancellable?
    private var mouseButtonWatch: AnyCancellable?
    private let updater = Updater()
    private let settingsWindow = SettingsWindowController()
    private let guideWindow = GuideWindowController()
    static let supportURL = URL(string: "https://ko-fi.com/wiciow")!
    static let supportColor = NSColor(red: 1, green: 0.37, blue: 0.36, alpha: 1)  // Ko-fi coral
    static let repositoryURL = URL(string: "https://github.com/WicioW/multiverse")!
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
        guideWindow.settings = settingsWindow
        settingsWindow.showGuide = { [weak self] in self?.guideWindow.start() }
        settingsWindow.showWhatsNew = { [weak self] in self?.guideWindow.showWhatsNew() }
        guideWindow.statusButton = statusItem?.button
        updater.relaunch = { [weak self] in self?.relaunch() }
        updater.availableChanged = { [weak self] in self?.refreshIcon() }
        settingsWindow.permissions.openAccessibility = { [weak self] in self?.openAccessibilitySettings() }
        settingsWindow.permissions.openScreenRecording = { [weak self] in self?.openScreenRecordingSettings() }
        updater.startChecking()

        // Open at login is on by default. This runs one time, so a later choice in the menu stays.
        if !UserDefaults.standard.bool(forKey: Self.loginItemSetUpKey) {
            UserDefaults.standard.set(true, forKey: Self.loginItemSetUpKey)
            setOpensAtLogin(true)
        }

        controller.onBusyChanged = { [weak self] busy in
            // The gesture tap exists only during our own gesture (from the hold until the switch is done).
            // A tap whose app loses Accessibility holds every event of the user until the app ends, so outside
            // a gesture there is none to hold anything. It also swallows the real swipe only then, so other
            // swipes reach macOS or Interspace.
            self?.gestureActive = busy
            GestureActivity.shared.busy = busy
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
        mouse.onFrame = { [weak self] frame in self?.controller.handleMouse(frame) }
        mouse.onStart = { [weak self] in self?.controller.startMouse() }
        mouseWatch = AppSettings.shared.$mouseStart.sink { [weak self] on in self?.mouse.isEnabled = on }
        mouseButtonWatch = AppSettings.shared.$mouseButton.sink { [weak self] button in self?.mouse.button = button }
        hasTrackpad = MultitouchMonitor.shared.start()

        // A permission that is missing although the user gave it: macOS keeps the entries of the old signatures
        // ("Multiverse" in the list, with the old signature behind it). While such an entry exists, macOS does not
        // ask again, and turning it on does nothing for this copy. So this copy removes its own entries for the
        // missing permissions, once, and macOS then asks as for a new app. A missing permission means no gesture
        // tap exists, so nothing is held when the entry goes.
        let hadAccessibility = Permissions.hasAccessibility, hadScreenRecording = CGPreflightScreenCaptureAccess()
        if UpdateInstaller.isDeveloperIDSigned, !(hadAccessibility && hadScreenRecording),
           !UserDefaults.standard.bool(forKey: Self.oldPermissionsResetKey) {
            UserDefaults.standard.set(true, forKey: Self.oldPermissionsResetKey)
            if !hadAccessibility { resetPermission("Accessibility") }
            if !hadScreenRecording { resetPermission("ScreenCapture") }
        }
        // The first launch after the move from the old signature to Developer ID: say why macOS asks again.
        if UserDefaults.standard.bool(forKey: UpdateInstaller.movedToDeveloperIDKey) {
            UserDefaults.standard.removeObject(forKey: UpdateInstaller.movedToDeveloperIDKey)
            if !(hadAccessibility && hadScreenRecording) {
                let alert = NSAlert()
                alert.messageText = "Allow Multiverse again"
                alert.informativeText = "Multiverse is now signed and notarized by Apple, so macOS asks once more "
                    + "for its two permissions. Allow Multiverse in the windows that open next. "
                    + (hadScreenRecording ? "" : Self.screenRecordingHelp)
                alert.addButton(withTitle: "Continue")
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
                if !hadScreenRecording { showScreenRecordingSettings() }
            }
        }

        // Both prompts appear one time. The timer below sees the result.
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(prompt)
        if !CGPreflightScreenCaptureAccess() {
            // A menu bar app is never in front, and macOS may then refuse the prompt without showing it.
            NSApp.activate(ignoringOtherApps: true)
            CGRequestScreenCaptureAccess()
            // macOS shows that prompt only the first time an app ever asks: after its entry was removed (a new
            // signature, or tccutil) the call does nothing, and Multiverse would not even be in the list to turn on.
            // A real request for the windows always puts it in the list and shows the system's own window.
            SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { [weak self] _, error in
                self?.log.notice("screen recording asked through ScreenCaptureKit: \(error == nil ? "allowed" : "not allowed", privacy: .public)")
            }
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

        // From macOS 27.3 the list has no switch to turn on, so the steps are shown here. With Screen Recording
        // missing too, that one comes first, and the steps follow at the launch after it.
        if Permissions.addsAppByHand, !hasAccessibility, CGPreflightScreenCaptureAccess() {
            DispatchQueue.main.async { [weak self] in self?.openAccessibilitySettings() }
        }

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

    /// After Screen Recording is turned on, System Settings quits Multiverse and macOS opens it again
    /// ("Quit & Reopen"). Once, on 13 Dec, the reopen never came. So Multiverse asks to be opened again
    /// itself: plain `open` starts no second copy, and the copy macOS opens later sees this one and exits.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if !hasScreenRecording, let event = NSAppleEventManager.shared().currentAppleEvent,
           event.eventClass == kCoreEventClass, event.eventID == kAEQuitApplication,
           let pid = event.attributeDescriptor(forKeyword: keySenderPIDAttr)?.int32Value,
           Self.isSystemSettings(pid) {
            log.notice("quit by System Settings without Screen Recording: opening again")
            let opener = Process()
            opener.executableURL = URL(fileURLWithPath: "/bin/sh")
            opener.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
            try? opener.run()
        }
        return .terminateNow
    }

    /// The quit comes from the Privacy & Security pane, an extension of System Settings, not from the app.
    private static func isSystemSettings(_ pid: pid_t) -> Bool {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
        let path = String(cString: buffer)
        return path.contains("/SecurityPrivacyExtension.appex/") || path.contains("/System Settings.app/")
    }

    private static let oldPermissionsResetKey = "oldPermissionsReset"

    /// Removes this app's entries for `service` from the privacy list (tccutil, no admin needed for its own).
    private func resetPermission(_ service: String) {
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        tool.arguments = ["reset", service, Bundle.main.bundleIdentifier ?? "io.github.wiciow.multiverse"]
        tool.standardOutput = FileHandle.nullDevice
        tool.standardError = FileHandle.nullDevice
        do {
            try tool.run()
            tool.waitUntilExit()
            log.notice("reset old \(service, privacy: .public) entries: \(tool.terminationStatus)")
        } catch {
            log.error("tccutil: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Turns the row on only when every part it needs works.
    private func evaluate() {
        hasAccessibility = Permissions.hasAccessibility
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
        if active {
            // The first time everything works: how to use it, now that it can be tried.
            guideWindow.showOnce()
        }
        settingsWindow.permissions.accessibility = hasAccessibility
        settingsWindow.permissions.screenRecording = hasScreenRecording
        refreshIcon()
        updatePolling()
    }

    /// Orange while a permission is missing, blue while an update waits, dimmed while nothing else works.
    private func refreshIcon() {
        let needsPermission = !(hasAccessibility && hasScreenRecording)
        statusItem?.button?.image = MenuBarIcon.image(
            needsPermission ? .needsPermission : updater.available != nil ? .updateAvailable : .normal)
        statusItem?.button?.appearsDisabled = !needsPermission && !controller.isEnabled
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

    func menuNeedsUpdate(_ menu: NSMenu) {
        evaluate()
        menu.removeAllItems()
        if let release = updater.available {
            // Always first, also above a missing permission.
            let update = actionItem(updater.menuTitle, #selector(updateAction))
            if updater.isBusy { update.action = nil }
            update.view = UpdateBanner(version: release.version, updating: updater.isBusy)
            menu.addItem(update)
            menu.addItem(.separator())
        }
        var problems: [NSMenuItem] = []
        if !hasAccessibility {
            problems.append(actionItem("Allow \(Permissions.accessibilityName)…", #selector(openAccessibilitySettings)))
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
            problems.append(infoItem("Gestures could not start"))
        }
        if !problems.isEmpty {
            // Near the top, so the orange icon leads straight to what is wrong.
            let missing = [hasAccessibility, hasScreenRecording].filter { !$0 }.count
            let header = infoItem(missing > 0
                ? "Multiverse needs \(missing == 1 ? "one more permission" : "two permissions") to work:"
                : "Multiverse can't work right now:")
            header.image = Self.symbol("exclamationmark.triangle.fill", color: .systemOrange)
            menu.addItem(header)
            problems.forEach(menu.addItem)
            if !hasAccessibility || !hasScreenRecording || tapFailed {
                menu.addItem(actionItem("Relaunch Multiverse", #selector(relaunch)))
            }
            menu.addItem(.separator())
        }

        if updater.available == nil {
            let check = actionItem(updater.menuTitle, #selector(updateAction))
            check.isEnabled = !updater.isBusy
            check.image = Self.symbol("arrow.triangle.2.circlepath", color: nil)
            menu.addItem(check)
            menu.addItem(.separator())
        }

        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        settings.image = Self.symbol("gearshape", color: nil)
        menu.addItem(settings)
        let guide = actionItem("How to Use Multiverse…", #selector(openGuide))
        guide.image = Self.symbol("questionmark.circle", color: nil)
        menu.addItem(guide)
        if WhatsNew.current != nil {
            let news = actionItem("What's New in \(WhatsNew.version)…", #selector(openWhatsNew))
            news.image = Self.symbol("sparkles", color: nil)
            menu.addItem(news)
        }
        menu.addItem(.separator())

        let login = actionItem("Open at Login", #selector(toggleOpensAtLogin))
        login.state = opensAtLogin ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())
        let support = actionItem("Support on Ko-fi…", #selector(openSupport))
        support.image = Self.symbol("cup.and.saucer.fill", color: Self.supportColor)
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

    @objc private func openSettings() {
        settingsWindow.show()
    }

    @objc private func openGuide() {
        guideWindow.start()
    }

    @objc private func openWhatsNew() {
        guideWindow.showWhatsNew()
    }

    @objc private func updateAction() {
        updater.menuAction()
    }

    @objc private func openSupport() {
        NSWorkspace.shared.open(Self.supportURL)
    }

    @objc private func openAccessibilitySettings() {
        if Permissions.addsAppByHand {
            let alert = NSAlert()
            alert.messageText = "Allow Multiverse in \(Permissions.accessibilityName)"
            alert.informativeText = "1. If Multiverse is already in the list, remove it with the − button.\n"
                + "2. Click + below the list and choose Multiverse.\n"
                + "3. Click the gray Override System Protections, not Choose Apps.\n"
                + "4. Click OK next to each item, then Allow System & App Protection Override.\n\n"
                + "macOS shows a strong warning, because this permission lets an app control the whole Mac. "
                + "Multiverse uses it only to catch the gesture and to switch Spaces."
            alert.addButton(withTitle: "Open Settings")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    @objc private func openScreenRecordingSettings() {
        let alert = NSAlert()
        alert.messageText = "Turn on Multiverse in Screen & System Audio Recording"
        alert.informativeText = Self.screenRecordingHelp
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            showScreenRecordingSettings()
        }
    }

    /// macOS 26 and later often do not ask for Screen Recording and leave the app out of the list,
    /// even after a reset. Then the only way is the + button, so say so.
    private static let screenRecordingHelp = "If Multiverse is not in the list, click + below the list, "
        + "choose Multiverse in Applications, and turn it on."

    private func showScreenRecordingSettings() {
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
