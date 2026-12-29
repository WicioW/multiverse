import AppKit
import QuartzCore
import CDockSwipe
import os

private let log = Logger(subsystem: "io.github.wiciow.multiverse", category: "spaces")

/// Connects the gesture to the overlay and to the real space switch.
///
/// `progress` is measured from the space the Dock will show when everything settles:
/// 0 is that space, +1 the space to its right, -1 the space to its left.
/// When a swipe commits, the real switch is posted at once below the overlay,
/// the base moves to the new space, and the spring always runs to 0.
///
/// The Dock gets one switch at a time: see `pumpDock`.
final class TransitionController {
    private enum Phase {
        case idle
        /// Fingers control `progress`.
        case dragging
        /// The spring runs to 0.
        case settling
        /// At rest on a snapshot, waiting for the live desktop below to be ready.
        case holding
        /// Fade from the snapshot to the live desktop.
        case revealing
    }

    /// Set to false to make every gesture callback do nothing.
    var isEnabled = false {
        didSet {
            if !isEnabled, oldValue { abort() }
        }
    }

    private let overlay = Overlay()
    private let snapshotter = Snapshotter()
    private let recognizer = SwipeRecognizer()
    private let press = PressWatcher()

    private var phase = Phase.idle
    private var layout: SpaceLayout?
    private var baseIndex = 0
    /// The space the Dock was last sent to. Not `baseIndex` while a switch still waits for the Dock.
    private var dockIndex = 0
    /// When the last switch was posted in this transition. 0: none yet.
    private var dockPostTime: CFTimeInterval = 0
    /// The last switch went around the Dock and is not seen to have happened yet.
    private var awaitsBridge = false
    private var progress: CGFloat = 0
    private var velocity: CGFloat = 0
    private var dragOrigin: CGFloat = 0

    // Snapshot of the current space for the gesture in progress.
    private var captureToken = 0
    private var captureStarted: CFTimeInterval = 0
    private var captureFinished = false
    private var captureFailed = false
    /// The target of a release that arrived before the snapshot.
    private var pendingRelease: Int?

    /// The image of the current space has no Dock in it, so the overlay goes below the real Dock.
    /// It comes from the capture and not from the setting: the capture can fail to leave the Dock out.
    private var overlayIsBelowDock = false

    /// Full images, for the spaces near the current one. A space is in `cache` or in `packed`, not in both.
    private var cache: [UInt64: Snapshot] = [:]
    /// Compressed images, for the spaces that are too far away to show. See `Config.fullImageRadius`.
    private var packed: [UInt64: PackedSnapshot] = [:]
    /// Every space in `cache` or `packed`, oldest first.
    private var cacheOrder: [UInt64] = []
    private var packing: Set<UInt64> = []
    private var unpacking: Set<UInt64> = []
    private static let packQueue = DispatchQueue(label: "io.github.wiciow.multiverse.pack", qos: .utility, autoreleaseFrequency: .workItem)
    private static let unpackQueue = DispatchQueue(label: "io.github.wiciow.multiverse.unpack", qos: .userInteractive, autoreleaseFrequency: .workItem)
    private var wallpapers: [CGDirectDisplayID: Snapshot] = [:]
    /// Counts the changes of the displays, so a picture made for the displays before a change is not kept.
    private var wallpaperGeneration = 0
    private var knownSpaces: [String: [UInt64]] = [:]

    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    private var phaseStart: CFTimeInterval = 0
    private var lastFrameTime: CFTimeInterval = 0
    private var watchdog: Timer?

    /// The Dock reports intermediate state for a moment after a synthetic swipe, so our own
    /// count is the truth during that time. A swipe past the last space can wedge the Dock.
    private var lastSwitch: (displayUUID: String, spaceIDs: [UInt64], index: Int, time: CFTimeInterval)?
    private var didSwitch = false

    // The wait for a stable live desktop before the fade.
    private var stabilityToken = 0
    private var stabilityStarted = false
    /// The live desktop below shows the new space and has stopped changing.
    private var liveReady = false
    /// The overlay is removed in one step at the end, with no fade. See `Overlay.canFadeOut`.
    private var revealIsCut = false
    private var lastSample: [UInt8]?
    private var refreshToken = 0

    init() {
        recognizer.onArm = { [weak self] in self?.arm() }
        recognizer.onBegin = { [weak self] in self?.begin() }
        recognizer.onChange = { [weak self] dx in self?.change(dx) }
        recognizer.onEnd = { [weak self] velocity, cancelled in self?.end(velocity: velocity, cancelled: cancelled) }
        press.onPress = { [weak self] in self?.recognizer.startNow() }
    }

    func handle(_ frame: TouchFrame) {
        guard isEnabled else {
            press.isWatching = false
            // Diagnostic, at most every 2 s: three fingers down but the app does not listen.
            let now = CACurrentMediaTime()
            if frame.points.count >= 3, now - lastBlockedLog > 2 {
                lastBlockedLog = now
                log.notice("touch ignored: enabled \(self.isEnabled), phase \(String(describing: self.phase), privacy: .public)")
            }
            return
        }
        // Multiverse takes only a swipe that starts with the chosen start (by default a hold). Any other swipe
        // goes to macOS or Interspace.
        let settings = AppSettings.shared
        // A gesture keeps the settings of the device that started it.
        if phase == .idle { settings.mouseActive = false }
        let start = settings.startGesture
        recognizer.holdDelay = start == .hold ? settings.holdDelay : nil
        recognizer.requiresHold = true
        recognizer.tapToStart = start == .tapHold
        recognizer.startKey = start == .key ? settings.startKey.flags : []
        recognizer.waitsForPress = start == .press
        recognizer.handle(frame)
        press.isWatching = start == .press && frame.points.count >= 3
        press.readButton()
    }

    /// A frame from the middle mouse button: only `startMouse` starts the row, so movement before it does not end the press.
    func handleMouse(_ frame: TouchFrame) {
        guard isEnabled else { return }
        if phase == .idle { AppSettings.shared.mouseActive = true }
        recognizer.holdDelay = nil
        recognizer.requiresHold = true
        recognizer.tapToStart = false
        recognizer.startKey = []
        recognizer.waitsForPress = true
        recognizer.handle(frame)
    }

    func startMouse() {
        recognizer.startNow()
    }

    func prewarm() {
        snapshotter.refreshDisplays { [weak self] in
            // The first capture after launch is slower than the ones after it. Take it now and throw it
            // away, so the first swipe does not pay for it. A swipe that starts during it shares its result.
            guard let self, self.phase == .idle, let screen = NSScreen.main else { return }
            self.snapshotter.capture(screen: screen, includeDock: AppSettings.shared.dockMovesWithSpace) { _ in }
        }
        prepareWallpapers()
    }

    func displaysChanged() {
        wallpapers.removeAll()
        wallpaperGeneration += 1
        if phase == .idle {
            forgetAllImages()
        }
        snapshotter.refreshDisplays()
        prepareWallpapers()
    }

    /// Makes the desktop picture of each display now, off the main thread. A swipe to a space with no
    /// image shows that picture, and making it in the swipe stops the main thread for more than 0.1 s.
    private func prepareWallpapers() {
        let generation = wallpaperGeneration
        for screen in NSScreen.screens {
            let displayID = screen.displayID
            guard wallpapers[displayID] == nil else { continue }
            snapshotter.wallpaper(for: screen) { [weak self] snapshot in
                // The displays changed during the work, or a swipe already made the picture itself.
                guard let self, generation == self.wallpaperGeneration, self.wallpapers[displayID] == nil else { return }
                self.wallpapers[displayID] = snapshot
            }
        }
    }

    // MARK: - Gesture

    private var lastBlockedLog: CFTimeInterval = 0
    /// For the diagnostic log in `AppDelegate`.
    var debugState: String { "enabled \(isEnabled), phase \(phase), overlay \(overlay.isVisible)" }
    /// Called when the app starts or stops using the trackpad swipe: a row gesture.
    var onBusyChanged: ((Bool) -> Void)?
    private var busy = false {
        didSet { if busy != oldValue { onBusyChanged?(busy) } }
    }

    /// The text under each screen in the row: the apps with a big window on that space.
    private var spaceLabels: [UInt64: Overlay.Label] = [:]

    private func arm() {
        guard Config.captureOnTouchDown, phase == .idle, !overlay.isVisible else { return }
        prepare()
    }

    private func begin() {
        let now = CACurrentMediaTime()
        lastFrameTime = now
        startWatchdog()

        if overlay.isVisible {
            // Catch the transition in flight and continue from where it is.
            log.notice("begin: caught the overlay in phase \(String(describing: self.phase), privacy: .public) at progress \(self.progress)")
            stopLink()
            stabilityToken += 1
            stabilityStarted = false
            liveReady = false
            overlay.alpha = 1
            pendingRelease = nil
            dragOrigin = progress
            stickOffset = 0
            stickTravel = 0
            velocity = 0
            phase = .dragging
            refreshLabels()
            assignCards()
            busy = true
            startDockSpreadIfNeeded()
            return
        }

        if layout == nil || now - captureStarted > Config.snapshotMaxAge {
            prepare()
        }
        guard layout != nil else {
            // No space information: leave the gesture alone.
            stopWatchdog()
            recognizer.reset()
            return
        }
        // A swipe of macOS may still be sliding between Spaces. The row would fight that slide and leave the screen
        // black or half way, so the gesture is left alone until the slide ends.
        if let layout, !WindowComposer.windowsInPlace(layout) {
            log.notice("macOS is sliding between Spaces: gesture left alone")
            stopWatchdog()
            recognizer.reset()
            return
        }
        // The touch down may have read the list during that slide, with the Space it left as the current one.
        // The release would then go back there: read it again now that the slide is over.
        if let layout, let fresh = currentLayout(),
           fresh.displayUUID != layout.displayUUID || fresh.spaceIDs != layout.spaceIDs || fresh.currentIndex != layout.currentIndex {
            log.notice("the current Space changed since the touch down (index \(layout.currentIndex) to \(fresh.currentIndex)): reading it again")
            prepare()
        }

        progress = 0
        velocity = 0
        dragOrigin = 0
        stickOffset = 0
        stickTravel = 0
        didSwitch = false
        pendingRelease = nil
        phase = .dragging
        busy = true
        refreshLabels()
        if captureFinished, !captureFailed {
            present()
        }
        startDockSpreadIfNeeded()
    }

    /// Once per gesture: the window list is a call to the WindowServer.
    private func refreshLabels() {
        guard let layout else {
            spaceLabels = [:]
            return
        }
        var icons: [pid_t: CGImage] = [:]
        spaceLabels = Spaces.bigAppNames(on: layout.displayID).mapValues { apps in
            let images = apps.prefix(Overlay.maxIcons).compactMap { app -> CGImage? in
                if let icon = icons[app.pid] { return icon }
                var rect = CGRect(x: 0, y: 0, width: 64, height: 64)
                let icon = NSRunningApplication(processIdentifier: app.pid)?.icon?.cgImage(forProposedRect: &rect, context: nil, hints: nil)
                icons[app.pid] = icon
                return icon
            }
            return Overlay.Label(text: apps.map(\.name).joined(separator: " · "), icons: images)
        }
        // A desktop with no big window has the name Mission Control gives it.
        spaceLabels.merge(Spaces.desktopNames().mapValues { Overlay.Label(text: $0, icons: []) }) { apps, _ in apps }
    }

    /// The Dock transition fans the screens out while the fingers are down, so it needs frames then too.
    private func startDockSpreadIfNeeded() {
        startLink()
    }

    /// A release can come before the snapshot. When the snapshot takes too long, switch with no transition.
    private func switchWithoutOverlayIfLate() {
        let token = captureToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.captureToken == token, let target = self.pendingRelease else { return }
            self.pendingRelease = nil
            self.captureToken += 1
            self.switchWithoutOverlay(target)
        }
    }

    private func change(_ dx: CGFloat) {
        guard phase == .dragging, pendingRelease == nil else { return }
        let now = CACurrentMediaTime()
        lastFrameTime = now
        if AppSettings.shared.activeJoystick {
            // The fingers set the speed, not the place: `tick` moves the row every frame. Unlike the drag, the
            // fingers point where to go, like a joystick: to the right, the Space under the fingers moves right.
            stickOffset = -progress(forFingerTravel: dx) / (Config.dockTravelPerTrackpadWidth * CGFloat(AppSettings.shared.activeSensitivity))
            return
        }
        move(to: dragOrigin + progress(forFingerTravel: dx))
    }

    /// Joystick mode: how far the fingers are from where the hold ended, in trackpad widths, signed in the
    /// direction the row moves. And how far the row has moved since then, in Spaces.
    private var stickOffset: CGFloat = 0
    private var stickTravel: CGFloat = 0

    /// Joystick mode, every frame while dragging: moves the row by the speed the fingers ask for.
    private func stepJoystick(_ delta: CGFloat) {
        let distance = abs(stickOffset) - CGFloat(AppSettings.shared.activeDeadZone)
        guard distance > 0, pendingRelease == nil else { return }
        let t = min(distance / Config.joystickFullTravel, 1)
        // Slow near the center for precise stops, fast far out.
        let speed = Config.joystickMaxSpeed * CGFloat(AppSettings.shared.joystickSensitivity) * t * sqrt(t)
        stickTravel += (stickOffset > 0 ? speed : -speed) * delta
        move(to: dragOrigin + stickTravel)
        // At the first or last Space the row stops: do not build up travel that must be undone first.
        stickTravel = progress - dragOrigin
    }

    /// Puts the row at `raw` Spaces from the base, moving the base on as the row passes whole Spaces.
    private func move(to target: CGFloat) {
        var raw = target

        // With a high sensitivity one drag can pass several spaces. Each time the fingers have crossed a
        // whole space, that space becomes the one the transition is measured from, and the Dock is sent
        // there below the overlay. The drag then goes on to the next space, or back again.
        let crossed = Int(raw.rounded(.towardZero))
        if crossed != 0, overlay.isVisible {
            let before = baseIndex
            progress = raw
            retarget(by: crossed)
            let moved = CGFloat(baseIndex - before)
            dragOrigin -= moved
            raw -= moved
        }
        // The Dock takes one step at a time. Keep it going while the fingers are still down.
        pumpDock()

        progress = constrain(raw)
        if overlay.isVisible {
            overlay.render(progress: progress)
        }
    }

    private func end(velocity fingerVelocity: CGFloat, cancelled: Bool) {
        guard phase == .dragging, pendingRelease == nil else { return }
        stopWatchdog()

        let releaseVelocity = progress(forFingerTravel: fingerVelocity)
        let target = cancelled ? 0 : self.target(for: progress)
        log.notice("end: progress \(self.progress) velocity \(releaseVelocity) target \(target) overlay \(self.overlay.isVisible) captureFinished \(self.captureFinished) captureFailed \(self.captureFailed)")

        if overlay.isVisible {
            commit(target: target)
        } else if target == 0 {
            // Nothing was shown and nothing changes.
            reset()
        } else if captureFinished {
            // The snapshot failed. Switch with no transition instead of doing nothing.
            switchWithoutOverlay(target)
        } else {
            // A very fast flick can end before the snapshot arrives. Run the animation when it does.
            pendingRelease = target
            switchWithoutOverlayIfLate()
        }
    }

    private func target(for progress: CGFloat) -> Int {
        // The fingers point at a screen in the row: take the nearest one, whatever the speed.
        if progress > 0.5, hasNext { return 1 }
        if progress < -0.5, hasPrevious { return -1 }
        return 0
    }

    private var releasedAt: CFTimeInterval = 0

    private func commit(target: Int) {
        releasedAt = CACurrentMediaTime()
        if target != 0 {
            retarget(by: target)
        }
        // The chosen screen grows in place. A throw would carry the row past it.
        velocity = 0
        stabilityToken += 1
        stabilityStarted = false
        liveReady = false
        phase = .settling
        startLink()
    }

    private func switchWithoutOverlay(_ target: Int) {
        log.notice("switch with no overlay, target \(target)")
        if target != 0 {
            _ = postSwitch(target.signum())
        }
        reset()
    }

    /// Sets the space the transition is measured from, when the Dock is at rest on that space.
    private func setBase(_ index: Int) {
        passedSpaces = []
        landed = false
        pullBacks = 0
        baseIndex = index
        dockIndex = index
        dockPostTime = 0
        awaitsBridge = false
    }

    private var limit: CGFloat { CGFloat(Overlay.reach) }

    /// Moves the place where the transition comes to rest by a number of spaces. The picture does not move.
    private func retarget(by requested: Int) {
        guard let layout else { return }
        let destination = min(max(baseIndex + requested, 0), layout.spaceIDs.count - 1)
        let steps = destination - baseIndex
        guard steps != 0 else { return }
        baseIndex = destination
        unpackNearImages()
        // There is a picture for `limit` spaces to each side. More than that is rare, and the picture jumps.
        progress = min(max(progress - CGFloat(steps), -limit), limit)
        didSwitch = true
        pumpDock()
        // The screens get new images and new positions. Both must reach the display in the
        // same frame: new images in the old positions show the wrong desktop for one frame.
        CATransaction.begin()
        assignCards()
        overlay.render(progress: progress)
        CATransaction.commit()
    }

    /// Sends the Dock one space closer to `baseIndex`, when it has finished the step before.
    ///
    /// The picture is free of the Dock: it turns around at once. The Dock is not: a swipe that is posted
    /// while the Dock is busy with another one can be lost. So the Dock gets one at a time, below the overlay.
    private func pumpDock() {
        checkBridge()
        checkPullBack()
        guard layout != nil, dockIndex != baseIndex else { return }
        // In the row the fingers pass many spaces. A Dock switch below the overlay at each one flashes
        // the screen, so the Dock waits for the release and then takes all the steps.
        if phase == .dragging { return }
        let now = CACurrentMediaTime()
        if now < dockRestsUntil { return }
        if dockPostTime > 0, !dockIsOn(dockIndex) {
            guard now - dockPostTime > 1.0 else { return }
            log.error("the Dock did not reach index \(self.dockIndex)")
            followDock(readDock: true)
            return
        }
        // Each Dock switch shows the live screen for one frame, whatever the overlay's level. Once the chosen
        // screen is full size that frame looks like the picture; in the row it shows as a flash.
        // A jump has no such frame, and it takes longer: it starts at the release.
        if overlay.isVisible, overlay.spread > 0, !SpaceJump.isOn { return }
        if !postSwitch(baseIndex > dockIndex ? 1 : -1) {
            followDock(readDock: false)
        }
    }

    /// A switch around the Dock normally shows within a few frames. When it does not, macOS refused it: use the
    /// Dock from now on, starting with this switch, while the picture still covers the screen.
    private func checkBridge() {
        guard awaitsBridge, let layout else { return }
        if dockIsOn(dockIndex) {
            awaitsBridge = false
            return
        }
        guard phase != .dragging, CACurrentMediaTime() - dockPostTime > 0.3 else { return }
        awaitsBridge = false
        guard let live = Spaces.layout(for: layout.screen), live.spaceIDs == layout.spaceIDs else { return }
        log.error("macOS refused the switch with no Dock to index \(self.dockIndex), still on \(live.currentIndex): using the Dock")
        Spaces.switchWithoutDockRefused = true
        dockIndex = live.currentIndex
        dockPostTime = 0
        lastSwitch = nil
    }

    /// The Spaces the Dock only passed on the way, one swipe each. macOS activates the app of each one, and an app
    /// that answers late (Brave does) orders its window front after the Dock has left: the Dock then goes back to
    /// that app's Space, about 0.4 s after the last swipe. So the picture stays that long and the Dock is sent on again.
    private var passedSpaces: Set<Int> = []
    /// The Dock was seen on the chosen Space since the last swipe.
    private var landed = false
    private var pullBacks = 0
    private let spaceJump = SpaceJump()
    private static let pullBackWindow: CFTimeInterval = 0.5
    /// After a pull back the Dock rests on that Space until the app is done with its activation (about 0.12 s).
    /// Sent on at once, it is pulled back again when the next Space has a window of the same app.
    private static let pullBackRest: CFTimeInterval = 0.25
    private var dockRestsUntil: CFTimeInterval = 0

    private var mayBePulledBack: Bool {
        !passedSpaces.isEmpty && dockPostTime > 0 && CACurrentMediaTime() - dockPostTime < Self.pullBackWindow
    }

    private func checkPullBack() {
        guard mayBePulledBack, phase != .dragging, dockIndex == baseIndex, let layout else { return }
        if dockIsOn(baseIndex) {
            landed = true
            return
        }
        // Twice at most: a Space that keeps pulling must not hold the picture on the screen.
        guard landed, pullBacks < 2, let live = Spaces.layout(for: layout.screen), live.spaceIDs == layout.spaceIDs,
              passedSpaces.contains(live.currentIndex) else { return }
        pullBacks += 1
        log.notice("an app pulled the Dock back from index \(self.baseIndex) to \(live.currentIndex): sending it on again")
        dockIndex = live.currentIndex
        dockPostTime = 0
        dockRestsUntil = CACurrentMediaTime() + Self.pullBackRest
        landed = false
        stabilityToken += 1
        stabilityStarted = false
        liveReady = false
        if phase == .revealing {
            overlay.alpha = 1
            phase = .settling
        }
    }

    /// The Dock cannot go where the picture goes. Makes the picture go where the Dock is.
    private func followDock(readDock: Bool) {
        guard let layout else { return }
        var actual = dockIndex
        if readDock, let live = Spaces.layout(for: layout.screen), live.spaceIDs == layout.spaceIDs {
            actual = live.currentIndex
        }
        let moved = baseIndex - actual
        setBase(actual)
        guard moved != 0 else { return }
        unpackNearImages()
        progress = min(max(progress + CGFloat(moved), -limit), limit)
        if overlay.isVisible {
            CATransaction.begin()
            assignCards()
            overlay.render(progress: progress)
            CATransaction.commit()
        }
        if phase == .holding || phase == .revealing {
            // The picture is not at rest now.
            stabilityToken += 1
            stabilityStarted = false
            liveReady = false
            overlay.alpha = 1
            phase = .settling
        }
    }

    /// Makes the Dock switch one space now, from the space it was last sent to, with no animation of its own.
    private func postSwitch(_ target: Int) -> Bool {
        guard let layout, layout.spaceIDs.indices.contains(dockIndex + target) else { return false }
        // A swipe past the last space can wedge the Dock. If a desktop was added or removed since this
        // gesture read the list, our index is not safe: do not switch.
        guard let live = Spaces.layout(for: layout.screen), live.spaceIDs == layout.spaceIDs else {
            log.notice("the list of spaces changed during a gesture, no switch")
            return false
        }
        if overlay.ensureOnAllSpaces(layout.spaceIDs) {
            log.notice("replaced the overlay window at the switch: it had left its Space")
        }
        if SpaceJump.isOn {
            return jump(to: overlay.isVisible ? baseIndex : dockIndex + target, in: layout)
        }
        // Below the overlay, switch with no Dock: each Dock switch leaves out the overlay for one frame and
        // shows the old space, which flashes. This goes straight to the chosen space.
        if overlay.isVisible, Spaces.canSwitchWithoutDock, live.spaceIDs.indices.contains(live.currentIndex),
           Spaces.switchWithoutDock(display: live.displayUUID, from: live.spaceIDs[live.currentIndex], to: layout.spaceIDs[baseIndex]) {
            log.notice("switched with no Dock from index \(live.currentIndex) to \(self.baseIndex)")
            dockIndex = baseIndex
            awaitsBridge = true
        } else {
            guard ds_post_switch(target > 0 ? DSDirectionRight : DSDirectionLeft) else { return false }
            if dockPostTime > 0 { passedSpaces.insert(dockIndex) }
            landed = false
            dockIndex += target
            log.notice("switched with the Dock from index \(live.currentIndex) to \(self.dockIndex)")
        }
        dockPostTime = CACurrentMediaTime()
        lastSwitch = (layout.displayUUID, layout.spaceIDs, dockIndex, dockPostTime)
        return true
    }

    private func jump(to index: Int, in layout: SpaceLayout) -> Bool {
        guard spaceJump.go(to: layout.spaceIDs[index], on: layout.screen, mayFinish: { [weak self] in self?.phase != .dragging })
        else { return false }
        dockIndex = index
        dockPostTime = CACurrentMediaTime()
        lastSwitch = (layout.displayUUID, layout.spaceIDs, dockIndex, dockPostTime)
        return true
    }

    /// Where the row rests under the fingers, and since when.
    private var rest: (place: CGFloat, since: CFTimeInterval) = (0, 0)
    private static let restBeforeJump: CFTimeInterval = 0.12

    /// A jump takes about 0.4 s. When the fingers rest on a Space it starts below the row, so it is done or almost
    /// done at the release. When they move on, the next rest or the release jumps again.
    private func jumpAhead(_ now: CFTimeInterval) {
        guard let layout, pendingRelease == nil,
              AppSettings.shared.mouseActive ? !MouseSource.appDrags : SystemSwipe.trackpadIsQuiet && spaceJump.earlyDrops < 2
        else { return }
        let place = CGFloat(baseIndex) + progress
        if abs(place - rest.place) > 0.03 {
            rest = (place, now)
            return
        }
        let goal = baseIndex + target(for: progress)
        guard now - rest.since > Self.restBeforeJump, goal != dockIndex, layout.spaceIDs.indices.contains(goal),
              dockPostTime == 0 || dockIsOn(dockIndex),
              let live = Spaces.layout(for: layout.screen), live.spaceIDs == layout.spaceIDs
        else { return }
        guard jump(to: goal, in: layout) else { return }
        didSwitch = true
        log.notice("jump ahead to index \(goal) while the fingers rest")
    }

    // MARK: - Snapshot

    /// Reads the space list and starts the snapshot of the current space.
    private func prepare() {
        refreshToken += 1
        captureToken += 1
        captureFinished = false
        captureFailed = false
        layout = currentLayout()
        guard let layout else { return }
        setBase(layout.currentIndex)
        unpackNearImages()
        captureStarted = CACurrentMediaTime()

        let token = captureToken
        let spaceID = layout.spaceIDs[baseIndex]
        snapshotter.capture(screen: layout.screen, includeDock: AppSettings.shared.dockMovesWithSpace) { [weak self] snapshot in
            guard let self, token == self.captureToken else { return }
            if let snapshot {
                self.overlayIsBelowDock = !snapshot.includesDock
                // A picture taken while macOS slides between Spaces shows the slide: keep the older one.
                let hasOlder = self.cache[spaceID] != nil || self.packed[spaceID] != nil
                if hasOlder, !WindowComposer.windowsInPlace(layout) {
                    log.notice("the screen was sliding between Spaces: keeping the older picture of space \(spaceID)")
                } else {
                    self.store(snapshot, for: spaceID)
                }
                self.composeOtherSpaces(layout, current: snapshot)
            }
            self.captureFinished = true
            self.captureFailed = snapshot == nil
            self.captureDidFinish()
        }
    }

    private var lastCompose: CFTimeInterval = 0
    /// Windows found by the last composition that was kept, per display.
    private var composedWindows: [CGDirectDisplayID: Int] = [:]

    /// Fresh pictures of the other Spaces, from their windows (see `WindowComposer`). It starts when three
    /// fingers touch, so the pictures are there by the end of the hold. The row takes them as they arrive.
    private func composeOtherSpaces(_ layout: SpaceLayout, current: Snapshot, retry: Bool = false) {
        let now = CACurrentMediaTime()
        guard retry || now - lastCompose > 1 else { return }
        lastCompose = now
        let others = Set(layout.spaceIDs.enumerated().filter { $0.offset != layout.currentIndex }.map(\.element))
        WindowComposer.compose(
            spaceIDs: others, displaySpaces: Set(layout.spaceIDs), screen: layout.screen, wallpaper: wallpapers[layout.displayID]?.image,
            current: current.image, includesDock: current.includesDock
        ) { [weak self] pictures, found, settled, holed in
            guard let self else { return }
            // At times the window server lists few or none of the windows on other Spaces for a moment. Pictures
            // from such a list show only the wallpaper: keep the older ones and look again once. A second low
            // count is believed, since the windows may really be gone.
            let before = self.composedWindows[layout.displayID] ?? 0
            if !retry, found < before / 2 {
                log.notice("compose found \(found) windows, \(before) before: keeping the older pictures and trying again")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    self?.composeOtherSpaces(layout, current: current, retry: true)
                }
                return
            }
            self.composedWindows[layout.displayID] = found
            // Just after a switch the window server moves the windows off the display for a few seconds, and
            // their pictures come out empty: keep the older pictures, fill only the Spaces with none, look again.
            if !settled || !holed.isEmpty, !retry {
                log.notice("compose while the windows stood off the display (\(holed.count) Spaces with holes): keeping the older pictures and trying again")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                    self?.composeOtherSpaces(layout, current: current, retry: true)
                }
            }
            for (space, picture) in pictures where (settled && !holed.contains(space)) || (self.cache[space] == nil && self.packed[space] == nil) {
                self.store(picture, for: space)
            }
            // The row may already be on screen with older pictures.
            guard self.overlay.isVisible, self.layout?.spaceIDs == layout.spaceIDs else { return }
            CATransaction.begin()
            self.assignCards()
            self.overlay.render(progress: self.progress)
            CATransaction.commit()
        }
    }

    private func captureDidFinish() {
        guard phase == .dragging, !overlay.isVisible else { return }
        if !captureFailed {
            present()
        }
        guard let target = pendingRelease else { return }
        pendingRelease = nil
        if overlay.isVisible {
            commit(target: target)
        } else {
            switchWithoutOverlay(target)
        }
    }

    private func currentLayout() -> SpaceLayout? {
        guard let screen = NSScreen.underCursor, var layout = Spaces.layout(for: screen) else { return nil }
        if let lastSwitch,
           lastSwitch.displayUUID == layout.displayUUID,
           lastSwitch.spaceIDs == layout.spaceIDs,
           CACurrentMediaTime() - lastSwitch.time < 1.0,
           layout.spaceIDs.indices.contains(lastSwitch.index) {
            layout.currentIndex = lastSwitch.index
        }
        forgetRemovedSpaces(layout)
        return layout
    }

    /// Drops the images of spaces that are gone, so a removed desktop does not keep its memory.
    private func forgetRemovedSpaces(_ layout: SpaceLayout) {
        defer { knownSpaces[layout.displayUUID] = layout.spaceIDs }
        guard let before = knownSpaces[layout.displayUUID], before != layout.spaceIDs else { return }
        let removed = Set(before).subtracting(layout.spaceIDs)
        for spaceID in removed {
            cache[spaceID] = nil
            packed[spaceID] = nil
        }
        cacheOrder.removeAll { removed.contains($0) }
        log.notice("spaces changed: \(before.count) to \(layout.spaceIDs.count), \(removed.count) removed")
    }

    private func store(_ snapshot: Snapshot, for spaceID: UInt64) {
        cache[spaceID] = snapshot
        // The new image replaces the old one in each form.
        packed[spaceID] = nil
        cacheOrder.removeAll { $0 == spaceID }
        cacheOrder.append(spaceID)
        while cacheOrder.count > Config.snapshotCacheLimit {
            let oldest = cacheOrder.removeFirst()
            cache[oldest] = nil
            packed[oldest] = nil
        }
    }

    private func forgetAllImages() {
        cache.removeAll()
        packed.removeAll()
        cacheOrder.removeAll()
    }

    // MARK: - Memory

    /// Compresses the images of the spaces that are far from the current one, a moment after a transition,
    /// when nothing moves. A new swipe cancels it.
    private func packFarImages(_ token: Int) {
        guard cache.count > 2 * Config.fullImageRadius + 1 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, token == self.refreshToken, self.phase == .idle, !self.overlay.isVisible else { return }
            for screen in NSScreen.screens {
                guard let layout = Spaces.layout(for: screen) else { continue }
                for (index, spaceID) in layout.spaceIDs.enumerated()
                where abs(index - layout.currentIndex) > Config.fullImageRadius {
                    guard let snapshot = self.cache[spaceID], !self.packing.contains(spaceID) else { continue }
                    self.packing.insert(spaceID)
                    Self.packQueue.async { [weak self] in
                        let stored = PackedSnapshot(snapshot)
                        DispatchQueue.main.async { [weak self] in
                            guard let self else { return }
                            self.packing.remove(spaceID)
                            // Not when the space has a newer image now, and not in a transition: the
                            // space can be near by now, and a card can need the image in this frame.
                            guard let stored, self.phase == .idle, self.cache[spaceID]?.image === snapshot.image else { return }
                            self.cache[spaceID] = nil
                            self.packed[spaceID] = stored
                            log.info("packed the image of space \(spaceID): \(stored.fullByteCount / 1_000_000) MB to \(stored.byteCount / 1_000_000) MB")
                        }
                    }
                }
            }
        }
    }

    /// Makes full images again for the spaces that are near the base now, off the main thread.
    /// It runs one step before such a space can show, so the image is there when a card needs it.
    private func unpackNearImages() {
        guard let layout, !packed.isEmpty else { return }
        for (index, spaceID) in layout.spaceIDs.enumerated() where abs(index - baseIndex) <= Config.fullImageRadius {
            guard let stored = packed[spaceID], !unpacking.contains(spaceID) else { continue }
            unpacking.insert(spaceID)
            Self.unpackQueue.async { [weak self] in
                let snapshot = stored.unpacked()
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.unpacking.remove(spaceID)
                    // The space has a newer image now, or `content(at:)` could not wait for this one.
                    guard let current = self.packed[spaceID], current.isSame(as: stored) else { return }
                    self.packed[spaceID] = nil
                    if let snapshot {
                        self.cache[spaceID] = snapshot
                    } else {
                        self.cacheOrder.removeAll { $0 == spaceID }
                    }
                }
            }
        }
    }

    private func content(at index: Int) -> CardContent {
        guard let layout, layout.spaceIDs.indices.contains(index) else { return .none }
        let spaceID = layout.spaceIDs[index]
        if let snapshot = cache[spaceID] {
            return .snapshot(snapshot)
        }
        if let stored = packed[spaceID] {
            // `unpackNearImages` has not finished this one. A card needs it now, so the main thread makes it.
            let started = CACurrentMediaTime()
            packed[spaceID] = nil
            if let snapshot = stored.unpacked() {
                cache[spaceID] = snapshot
                log.notice("unpacked an image in the transition: \(Int((CACurrentMediaTime() - started) * 1000)) ms on the main thread")
                return .snapshot(snapshot)
            }
            cacheOrder.removeAll { $0 == spaceID }
        }
        let displayID = layout.displayID
        if wallpapers[displayID] == nil {
            // Only when `prepareWallpapers` has not finished yet. This one stops the main thread.
            wallpapers[displayID] = snapshotter.wallpaper(for: layout.screen)
        }
        return wallpapers[displayID].map { .snapshot($0) } ?? .placeholder
    }

    // MARK: - Overlay

    private func present() {
        guard let layout else { return }
        if overlay.ensureOnAllSpaces(layout.spaceIDs) {
            log.notice("replaced the overlay window before it was shown: it was not on every Space")
        }
        overlay.isBelowDock = overlayIsBelowDock
        overlay.roundsCorners = AppSettings.shared.roundedCorners
        CATransaction.begin()
        overlay.attach(to: layout.screen)
        if case .snapshot(let current) = content(at: baseIndex) {
            overlay.setBackdrop(current.image)
        }
        assignCards()
        overlay.render(progress: progress)
        CATransaction.commit()
        overlay.present()
        log.notice("row shown, overlay in its own Space: \(self.overlay.hasOwnSpace)")
    }

    private func assignCards() {
        overlay.setCards { offset in self.content(at: self.baseIndex + offset) }
        overlay.setLabels { offset in
            guard let ids = self.layout?.spaceIDs, ids.indices.contains(self.baseIndex + offset) else { return nil }
            return self.spaceLabels[ids[self.baseIndex + offset]]
        }
    }

    private var hasNext: Bool {
        guard let layout else { return false }
        return baseIndex + 1 < layout.spaceIDs.count
    }

    private var hasPrevious: Bool {
        layout != nil && baseIndex > 0
    }

    private func constrain(_ raw: CGFloat) -> CGFloat {
        if raw > 0, !hasNext { return Self.rubberBand(raw) }
        if raw < 0, !hasPrevious { return -Self.rubberBand(-raw) }
        // One space, or as far as the picture already was when the fingers caught it.
        let limit = max(1, abs(dragOrigin))
        return min(max(raw, -limit), limit)
    }

    private static func rubberBand(_ distance: CGFloat) -> CGFloat {
        let limit = Config.edgeRubberBand
        return (1 - 1 / (distance * 0.55 / limit + 1)) * limit
    }

    /// Content follows the fingers: with natural scrolling, fingers that move left bring in the space on the right.
    private func progress(forFingerTravel dx: CGFloat) -> CGFloat {
        let natural = (UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool) ?? true
        return (natural ? -dx : dx) * Config.dockTravelPerTrackpadWidth * CGFloat(AppSettings.shared.activeSensitivity)
    }

    // MARK: - Animation

    private func startLink() {
        guard link == nil, let screen = layout?.screen ?? NSScreen.main else { return }
        let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        lastTick = 0
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let delta = lastTick == 0 ? link.duration : min(now - lastTick, 1.0 / 30)
        lastTick = now

        if phase == .settling || phase == .holding || phase == .revealing {
            pumpDock()
        }

        // Out into the row while the fingers are down, back to full size after the release.
        let step = CGFloat(delta) / Config.dockSpreadDuration
        overlay.spread = phase == .dragging ? min(overlay.spread + step, 1) : max(overlay.spread - step, 0)

        switch phase {
        case .settling:
            stepSpring(CGFloat(delta))
            overlay.render(progress: progress)
            startLiveCheckIfNeeded()
            // The live desktop is full size: the picture must be too before it can hand over.
            if abs(progress) < Config.revealStartDistance, overlay.spread == 0 {
                // Close enough: the last points of travel finish below the fade.
                if liveReady, !mayBePulledBack {
                    startReveal()
                } else if isSettled {
                    progress = 0
                    velocity = 0
                    overlay.render(progress: 0)
                    phase = .holding
                    phaseStart = now
                }
            }

        case .holding:
            startLiveCheckIfNeeded(force: now - max(phaseStart, dockPostTime) > 0.5)
            if liveReady, !mayBePulledBack {
                startReveal()
            }

        case .revealing:
            if !isSettled {
                stepSpring(CGFloat(delta))
                overlay.render(progress: isSettled ? 0 : progress)
            }
            if revealIsCut {
                // No fade to hide the last points of travel: wait until the picture is exactly in place.
                if isSettled {
                    reset()
                }
            } else {
                let alpha = 1 - CGFloat(now - phaseStart) / Config.revealDuration
                if alpha <= 0 {
                    reset()
                } else {
                    overlay.alpha = alpha
                }
            }

        case .dragging:
            let settings = AppSettings.shared
            if settings.activeJoystick, overlay.isVisible {
                stepJoystick(CGFloat(delta))
            }
            if overlay.isVisible {
                if settings.showIndicator {
                    // The drag has no center to hold the fingers against, so it shows only the Spaces.
                    var state = JoystickState(offset: settings.activeJoystick ? stickOffset : 0, focus: CGFloat(baseIndex) + progress,
                                              count: layout?.spaceIDs.count ?? 1)
                    state.showsFingers = settings.activeJoystick
                    overlay.setIndicator(settings.joystickIndicator, state)
                }
                overlay.render(progress: progress)
                if SpaceJump.isOn { jumpAhead(CACurrentMediaTime()) }
            }

        case .idle:
            break
        }
    }

    private var isSettled: Bool {
        TransitionMath.isSettled(progress: progress, velocity: velocity)
    }

    /// Starts to look at the live desktop below the overlay near the end of the snap.
    /// It starts only when the Dock shows the new space: before that, the old space would look "ready".
    private func startLiveCheckIfNeeded(force: Bool = false) {
        guard !liveReady, !stabilityStarted else { return }
        guard didSwitch else {
            // Nothing changed below, the live desktop is what the snapshot shows.
            liveReady = true
            return
        }
        // The Dock still has a switch to do.
        guard dockIndex == baseIndex, !spaceJump.isBusy else { return }
        guard force || (abs(progress) < Config.liveCheckStartDistance && dockHasLanded) else { return }
        stabilityStarted = true
        lastSample = nil
        stabilityToken += 1
        sampleLiveDesktop(stabilityToken, deadline: CACurrentMediaTime() + Config.revealMaxWait)
    }

    private func startReveal() {
        stabilityToken += 1
        stabilityStarted = false
        lastSample = nil
        revealIsCut = !overlay.canFadeOut
        phase = .revealing
        phaseStart = CACurrentMediaTime()
    }

    /// Looks at the desktop below the overlay until two looks in a row are the same.
    private func sampleLiveDesktop(_ token: Int, deadline: CFTimeInterval) {
        guard let layout else {
            liveReady = true
            return
        }
        snapshotter.sampleBelow(windowNumber: overlay.windowNumber, screen: layout.screen) { [weak self] sample in
            // A new swipe that catches the overlay ends this check.
            guard let self, token == self.stabilityToken, self.phase == .settling || self.phase == .holding else { return }
            guard let sample else {
                self.liveReady = true
                return
            }
            if let previous = self.lastSample, Snapshotter.samplesMatch(previous, sample) {
                self.liveReady = true
                self.showLivePicture(token)
                return
            }
            if CACurrentMediaTime() > deadline {
                log.info("live desktop still changing, fading anyway")
                self.liveReady = true
            } else {
                self.lastSample = sample
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in
                    guard let self, token == self.stabilityToken else { return }
                    self.sampleLiveDesktop(token, deadline: deadline)
                }
            }
        }
    }

    /// While the picture stays for a possible pull back, it is the live desktop's own picture: sharp, and with the
    /// right menu bar. The one from the row has half the pixels, and the change to the real screen would show.
    private func showLivePicture(_ token: Int) {
        guard mayBePulledBack, let layout, layout.spaceIDs.indices.contains(baseIndex) else { return }
        let spaceID = layout.spaceIDs[baseIndex]
        snapshotter.captureBelow(windowNumber: overlay.windowNumber, screen: layout.screen, includesDock: !overlay.isBelowDock) { [weak self] snapshot in
            guard let self, let snapshot, token == self.stabilityToken, self.phase == .settling || self.phase == .holding,
                  self.dockHasLanded, WindowComposer.windowsInPlace(layout)
            else { return }
            self.store(snapshot, for: spaceID)
            self.assignCards()
            log.notice("live picture shown \(Int((CACurrentMediaTime() - self.dockPostTime) * 1000)) ms after the last switch")
        }
    }

    private func stepSpring(_ delta: CGFloat) {
        TransitionMath.stepSpring(
            progress: &progress, velocity: &velocity, delta: delta, speed: CGFloat(AppSettings.shared.speed),
            limit: limit
        )
    }

    private var dockHasLanded: Bool {
        dockIsOn(baseIndex)
    }

    /// True when the Dock shows the space at `index`. Also true when that cannot be known.
    private func dockIsOn(_ index: Int) -> Bool {
        guard let layout, layout.spaceIDs.indices.contains(index),
              let live = Spaces.layout(for: layout.screen)
        else { return true }
        return live.spaceIDs.indices.contains(live.currentIndex)
            && live.spaceIDs[live.currentIndex] == layout.spaceIDs[index]
    }

    // MARK: - Reset

    private func reset() {
        if overlay.isVisible, phase != .revealing {
            log.notice("reset with the overlay visible in phase \(String(describing: self.phase), privacy: .public)")
        }
        stopLink()
        overlay.spread = 0
        stopWatchdog()
        let switched = didSwitch && overlay.isVisible
        if overlay.isVisible {
            overlay.hide()
            if switched { log.notice("on the new Space \(Int((CACurrentMediaTime() - self.releasedAt) * 1000)) ms after the release") }
        }
        stabilityToken += 1
        stabilityStarted = false
        liveReady = false
        lastSample = nil
        refreshToken += 1
        if switched, Config.refreshAfterSwitch, isEnabled {
            refreshCurrentSpace(refreshToken)
        }
        packFarImages(refreshToken)
        phase = .idle
        layout = nil
        progress = 0
        velocity = 0
        didSwitch = false
        pendingRelease = nil
        dockPostTime = 0
        captureFinished = false
        captureFailed = false
        busy = false
    }

    /// Captures the space the user is on, when nothing else runs. Multiverse does not visit all spaces at
    /// launch, so this is how the row gets its images: each space when the user arrives on it.
    func captureCurrentSpace() {
        guard isEnabled, phase == .idle, !overlay.isVisible else { return }
        refreshToken += 1
        refreshCurrentSpace(refreshToken)
    }

    /// Captures the space we just arrived on, now that the overlay is gone and the desktop is at rest.
    /// A new swipe cancels it, because a swipe takes its own capture.
    private func refreshCurrentSpace(_ token: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, token == self.refreshToken, self.phase == .idle, !self.overlay.isVisible,
                  let layout = self.currentLayout()
            else { return }
            let spaceID = layout.spaceIDs[layout.currentIndex]
            self.snapshotter.capture(screen: layout.screen, includeDock: AppSettings.shared.dockMovesWithSpace) { [weak self] snapshot in
                guard let self, let snapshot, token == self.refreshToken, !self.overlay.isVisible,
                      // The image is of this space only if the space did not change during the capture.
                      let after = Spaces.layout(for: layout.screen),
                      after.spaceIDs.indices.contains(after.currentIndex),
                      after.spaceIDs[after.currentIndex] == spaceID
                else { return }
                self.store(snapshot, for: spaceID)
                log.info("refreshed the image of space \(spaceID)")
            }
        }
    }

    /// Stops everything now, for example when the app is disabled in the middle of a swipe.
    private func abort() {
        captureToken += 1
        recognizer.reset()
        reset()
    }

    // The overlay covers the whole screen, so a drag must never stay open if the trackpad stops reporting.
    private func startWatchdog() {
        stopWatchdog()
        var staleChecks = 0
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self, self.phase == .dragging, self.pendingRelease == nil else { return }
            guard CACurrentMediaTime() - self.lastFrameTime > 1.0 else {
                staleChecks = 0
                return
            }
            // Two checks in a row. If the main thread was busy, touch frames wait in its queue, and this
            // timer can run before them: one more turn lets them arrive, so a busy moment does not end the drag.
            staleChecks += 1
            if staleChecks >= 2 {
                log.notice("the trackpad stopped reporting during a drag, ending it")
                self.recognizer.reset()
                self.end(velocity: 0, cancelled: false)
            }
        }
    }

    private func stopWatchdog() {
        watchdog?.invalidate()
        watchdog = nil
    }
}
