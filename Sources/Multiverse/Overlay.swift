import AppKit
import CoreImage
import QuartzCore

/// What one of the three screens in the transition shows.
enum CardContent {
    /// No space on that side.
    case none
    /// A space we have no image for.
    case placeholder
    case snapshot(Snapshot)
}

/// One screen in the transition.
private final class Card {
    /// Moves and scales.
    let container = CALayer()
    /// The screen, clipped to the corner shape of the display.
    private let content = CALayer()
    private let image = CALayer()
    private let patch = CALayer()
    private let dim = CALayer()

    var isPresent = false
    private var patchFrame = CGRect.zero

    init() {
        container.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        container.allowsEdgeAntialiasing = true
        // For the screen under the fingers in the row. The shadow is drawn from a path, so its cost does not depend on the image.
        container.shadowColor = CGColor(gray: 0, alpha: 1)
        container.shadowOffset = .zero
        container.shadowRadius = Config.stackShadowRadius
        container.shadowOpacity = 0

        content.masksToBounds = true
        content.cornerCurve = .continuous
        content.backgroundColor = CGColor(gray: 0.11, alpha: 1)

        image.contentsGravity = .resize
        image.minificationFilter = .trilinear
        patch.contentsGravity = .resize
        patch.minificationFilter = .trilinear
        dim.backgroundColor = CGColor(gray: 0, alpha: 1)

        content.addSublayer(image)
        content.addSublayer(patch)
        content.addSublayer(dim)
        container.addSublayer(content)
    }

    func layout(size: CGSize, cornerRadius: CGFloat) {
        let bounds = CGRect(origin: .zero, size: size)
        container.bounds = bounds
        content.frame = bounds
        content.cornerRadius = cornerRadius
        container.shadowPath = CGPath(roundedRect: bounds, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
        image.frame = bounds
        dim.frame = bounds
        layoutPatch()
    }

    func set(_ content: CardContent) {
        switch content {
        case .none:
            isPresent = false
            image.contents = nil
            patch.contents = nil
        case .placeholder:
            isPresent = true
            image.contents = nil
            patch.contents = nil
        case .snapshot(let snapshot):
            isPresent = true
            image.contents = snapshot.image
            patch.contents = snapshot.patch
            patchFrame = snapshot.patchFrame
            layoutPatch()
        }
    }

    func setDim(_ amount: CGFloat) {
        dim.opacity = Float(amount)
    }

    func setShadow(_ amount: CGFloat) {
        container.shadowOpacity = Float(amount)
    }

    private func layoutPatch() {
        // `patchFrame` counts from the top of the screen, the layer from the bottom.
        patch.frame = CGRect(
            x: patchFrame.minX, y: container.bounds.height - patchFrame.maxY,
            width: patchFrame.width, height: patchFrame.height
        )
    }

}

/// A borderless window above everything that draws the current space and the spaces around it.
/// Each one is the whole screen, with the corner shape of the display.
final class Overlay {
    private var panel: NSPanel
    private let root = CALayer()
    /// The number of spaces on each side of the current one that can show. One is enough for a swipe.
    /// Two are for a fast second step in the same direction, which starts before the first has arrived.
    /// Six, so the Dock transition can show a row of spaces. Keep `Config.fullImageRadius` above it.
    static let reach = 6

    private let cards = (0..<(reach * 2 + 1)).map { _ in Card() }
    /// The desktop the gesture started on, blurred and darker, behind the screens. Not black.
    private let backdrop = CALayer()
    private let backdropDim = CALayer()
    private var backdropSource: CGImage?
    private static let blurContext = CIContext(options: [.cacheIntermediates: false])
    /// The app names under the screens in the row, one per card.
    private let labels = (0..<(reach * 2 + 1)).map { _ -> CATextLayer in
        let label = CATextLayer()
        label.fontSize = Config.dockLabelFontSize
        label.font = NSFont.systemFont(ofSize: Config.dockLabelFontSize, weight: .medium)
        label.foregroundColor = CGColor(gray: 1, alpha: 1)
        label.alignmentMode = .center
        label.truncationMode = .end
        label.shadowColor = CGColor(gray: 0, alpha: 1)
        // Strong enough to keep white names legible over a light wallpaper.
        label.shadowOpacity = 0.9
        label.shadowRadius = 4
        label.shadowOffset = .zero
        label.zPosition = 100
        label.isHidden = true
        // The text is drawn at the commit, outside `setDisableActions`: without this the old name fades out
        // for a quarter second over the new one each time the row passes a Space.
        label.actions = ["contents": NSNull()]
        return label
    }
    /// The app icons before each name, up to `maxIcons` per card.
    private let icons = (0..<(reach * 2 + 1)).map { _ in
        (0..<Overlay.maxIcons).map { _ -> CALayer in
            let icon = CALayer()
            icon.contentsGravity = .resizeAspect
            icon.zPosition = 100
            icon.isHidden = true
            return icon
        }
    }
    /// The width each label's text needs, measured once in `setLabels`.
    private var textWidths = [CGFloat](repeating: 0, count: reach * 2 + 1)
    private var size = CGSize.zero

    /// What shows under one screen in the row.
    struct Label {
        var text: String
        var icons: [CGImage]
    }
    static let maxIcons = 3

    private(set) var isVisible = false
    /// A window that was never ordered front is on no Space yet, and that needs no repair.
    private var panelWasShown = false
    /// The window is in a Space of our own. False when macOS did not allow it: then it is on all Spaces.
    private(set) var hasOwnSpace = false

    /// True: each screen has the corner shape of the display. False: square corners. Set it before `attach(to:)`.
    var roundsCorners = true

    /// False: the window is above everything, and the images it shows have the Dock and the menu bar in them.
    /// True: the window is just below the Dock. The real Dock, menu bar and island show on top of it
    /// and do not move, so the images must not have them.
    var isBelowDock = false {
        didSet {
            guard isBelowDock != oldValue else { return }
            panel.level = Self.level(belowDock: isBelowDock)
            Spaces.setOverlaySpace(aboveOthers: !isBelowDock)
        }
    }

    private static func level(belowDock: Bool) -> NSWindow.Level {
        belowDock
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
            : NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
    }

    init() {
        panel = Self.makePanel()
        hasOwnSpace = Spaces.moveToOverlaySpace(windowNumber: panel.windowNumber)
        Spaces.setOverlaySpace(aboveOthers: true)

        let view = NSView()
        root.backgroundColor = CGColor(gray: 0, alpha: 1)
        view.layer = root
        view.wantsLayer = true
        panel.contentView = view

        backdrop.contentsGravity = .resizeAspectFill
        backdrop.magnificationFilter = .linear
        backdropDim.backgroundColor = CGColor(gray: 0, alpha: 1)
        backdropDim.opacity = Float(Config.backdropDim)
        backdrop.zPosition = -100
        backdropDim.zPosition = -99
        root.addSublayer(backdrop)
        root.addSublayer(backdropDim)
        for card in cards {
            root.addSublayer(card.container)
        }
        for label in labels {
            root.addSublayer(label)
        }
        icons.joined().forEach(root.addSublayer)
        indicator.bounds = CGRect(origin: .zero, size: JoystickIndicator.size)
        indicator.zPosition = 150
        indicator.isHidden = true
        root.addSublayer(indicator)
    }

    /// Joystick mode: where the fingers are against the center, under the row.
    private let indicator = JoystickIndicatorLayer()

    /// Shows the joystick indicator with `state`, or hides it with nil. Its opacity follows the row.
    func setIndicator(_ style: JoystickIndicatorStyle, _ state: JoystickState?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let state {
            indicator.indicatorStyle = style
            indicator.state = state
            indicator.isHidden = false
            indicator.opacity = Float(spread * spread)
            // Under the screen in the middle and its name.
            indicator.position = CGPoint(x: size.width / 2, y: size.height / 2 - Config.dockFocusScale * size.height / 2 - 62)
        } else {
            indicator.isHidden = true
        }
        CATransaction.commit()
    }

    /// Shows `image`, blurred and darker, behind the screens. Made from a small copy, once per image.
    func setBackdrop(_ image: CGImage?) {
        guard image !== backdropSource else { return }
        backdropSource = image
        var blurred: CGImage?
        if let image {
            let small = CIImage(cgImage: image).transformed(by: CGAffineTransform(scaleX: 0.08, y: 0.08))
            let blur = small.clampedToExtent().applyingGaussianBlur(sigma: Double(Config.backdropBlur)).cropped(to: small.extent)
            blurred = Self.blurContext.createCGImage(blur, from: small.extent)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdrop.contents = blurred
        CATransaction.commit()
    }

    /// `label` gives the names and icons under the screen at a number of steps from the current space.
    func setLabels(_ label: (_ offset: Int) -> Label?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let font = NSFont.systemFont(ofSize: Config.dockLabelFontSize, weight: .medium)
        for index in labels.indices {
            let content = label(index - Self.reach)
            labels[index].string = content?.text
            // A point of slack, so a name that fits is not cut by rounding.
            textWidths[index] = ceil(((content?.text ?? "") as NSString).size(withAttributes: [.font: font]).width) + 1
            for (slot, icon) in icons[index].enumerated() {
                icon.contents = content.flatMap { slot < $0.icons.count ? $0.icons[slot] : nil }
            }
        }
        CATransaction.commit()
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = level(belowDock: false)
        panel.isOpaque = true
        panel.backgroundColor = .black
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        // Stay in place on every space while the Dock switches below.
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        return panel
    }

    /// The window must be on every Space, full-screen apps' Spaces too: the Dock switches below it, and a
    /// window that is on one Space only disappears at that moment. macOS takes a window out of "all Spaces"
    /// when a Space is removed (it stays on the desktops only, or on one). A new window is on all of them
    /// again, so this replaces the window when one is missing. Returns true when it replaced the window.
    @discardableResult
    func ensureOnAllSpaces(_ spaceIDs: [UInt64]) -> Bool {
        guard panelWasShown else { return false }
        if hasOwnSpace {
            // On no Space of the user, that is right. A shown window that is not on screen has lost our Space.
            let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(panel.windowNumber)) as? [[String: Any]]
            guard isVisible, info?.first?[kCGWindowIsOnscreen as String] as? Bool != true else { return false }
        } else {
            let current = Spaces.spaces(ofWindow: panel.windowNumber)
            // A shown window can also end up on no Space at all (seen after the Mac woke from sleep).
            guard !Set(current).isSuperset(of: spaceIDs) else { return false }
        }

        let old = panel
        let fresh = Self.makePanel()
        let view = old.contentView
        old.contentView = NSView()
        fresh.contentView = view
        fresh.setFrame(old.frame, display: false)
        fresh.level = old.level
        fresh.alphaValue = old.alphaValue
        hasOwnSpace = Spaces.moveToOverlaySpace(windowNumber: fresh.windowNumber)
        panel = fresh
        panelWasShown = isVisible
        if isVisible {
            CATransaction.flush()
            fresh.orderFrontRegardless()
        }
        old.orderOut(nil)
        old.close()
        return true
    }

    /// For a capture of everything below the overlay.
    var windowNumber: Int { panel.windowNumber }

    var alpha: CGFloat {
        get { panel.alphaValue }
        set { panel.alphaValue = newValue }
    }

    /// When the window was last shown, on the clock of `CACurrentMediaTime`.
    private(set) var presentedAt: CFTimeInterval = 0

    /// True when the window can fade out. False when it must be removed in one step.
    ///
    /// When a window has covered the whole display for a little more than a second, macOS no longer draws
    /// what is below it. A fade then goes to black, and the desktop comes back only when the window is gone.
    /// Measured: clean after 1.0 s, black after 1.3 s. Window opacity, window level and a window alpha just
    /// below 1 make no difference. Removing the window in one step is always clean.
    var canFadeOut: Bool {
        CACurrentMediaTime() - presentedAt < Config.fadeSafeTime
    }

    /// `content` gives the screen at a number of steps from the current space: 0 is the current space,
    /// -1 the space to its left, +1 the space to its right.
    func setCards(_ content: (_ offset: Int) -> CardContent) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, card) in cards.enumerated() {
            card.set(content(index - Self.reach))
        }
        CATransaction.commit()
    }

    /// Draws the row. `progress` 0 shows the current space, +1 the next space, -1 the previous space.
    /// At rest the picture at 0 is the current space at full size, so the hand-off to the live desktop is exact.
    func render(progress: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        renderDock(progress)
        CATransaction.commit()
    }

    /// For the Dock transition: 0 shows full-size screens side by side, 1 the row of small screens.
    var spread: CGFloat = 0

    /// The screens fan out into a row. The one under the fingers is the largest and on top.
    private func renderDock(_ progress: CGFloat) {
        let gap = Config.gap / max(size.width, 1)
        root.sublayerTransform = CATransform3DIdentity
        for (index, card) in cards.enumerated() {
            let offset = CGFloat(index - Self.reach) - progress
            let layer = card.container
            let place = TransitionMath.dockLayout(offset: offset, spread: spread, gap: gap)
            let magnify = TransitionMath.dockMagnify(offset: offset) * spread
            layer.isHidden = !card.isPresent || abs(place.x) > 0.5 + place.scale / 2 + 0.01
            layer.opacity = 1
            // The screen under the fingers comes forward, over its neighbours.
            layer.zPosition = magnify * 10
            layer.position = CGPoint(x: size.width / 2 + place.x * size.width, y: size.height / 2)
            layer.transform = CATransform3DMakeScale(place.scale, place.scale, 1)
            card.setDim(Config.dockDim * min(abs(offset), 1) * spread)
            card.setShadow(Config.stackShadow * magnify)

            // Under the screen, as wide as it or a little wider, so short names are not cut:
            // the icons, then the names, centered together.
            let label = labels[index]
            let height = Config.dockLabelFontSize * 1.4
            let width = max(place.scale * size.width, 160)
            let hidden = layer.isHidden || (label.string as? String)?.isEmpty ?? true
            let y = size.height / 2 - place.scale * size.height / 2 - height / 2 - 8
            let shown = icons[index].filter { $0.contents != nil }
            let iconSize = height, iconGap: CGFloat = 3
            let iconsWidth = shown.isEmpty ? 0 : CGFloat(shown.count) * (iconSize + iconGap) + 3
            let textWidth = min(textWidths[index], width - iconsWidth)
            var x = layer.position.x - (iconsWidth + textWidth) / 2
            for icon in icons[index] {
                icon.isHidden = hidden || icon.contents == nil
                guard !icon.isHidden else { continue }
                icon.opacity = Float(spread * spread)
                icon.bounds = CGRect(x: 0, y: 0, width: iconSize, height: iconSize)
                icon.position = CGPoint(x: x + iconSize / 2, y: y)
                x += iconSize + iconGap
            }
            label.isHidden = hidden
            label.opacity = Float(spread * spread)
            label.bounds = CGRect(x: 0, y: 0, width: textWidth, height: height)
            label.position = CGPoint(x: x + (shown.isEmpty ? 0 : 3) + textWidth / 2, y: y)
        }
    }

    /// Sizes the window and the layers for a screen. Does not show the window.
    func attach(to screen: NSScreen) {
        panel.setFrame(screen.frame, display: false)
        size = screen.frame.size
        let radius = roundsCorners ? Self.cornerRadius(of: screen) : 0

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.frame = CGRect(origin: .zero, size: size)
        backdrop.frame = root.bounds
        backdropDim.frame = root.bounds
        for label in labels {
            label.contentsScale = screen.backingScaleFactor
        }
        for icon in icons.joined() {
            icon.contentsScale = screen.backingScaleFactor
        }
        indicator.contentsScale = screen.backingScaleFactor
        for card in cards {
            card.layout(size: size, cornerRadius: radius)
        }
        CATransaction.commit()
    }

    /// Call after `attach(to:)`, `setCards` and `render`, so the first visible frame is already correct.
    func present() {
        CATransaction.flush()
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        presentedAt = CACurrentMediaTime()
        isVisible = true
        panelWasShown = true
    }

    func hide() {
        panel.orderOut(nil)
        // The alpha stays as it is. `present()` sets it, so a hidden window can never show at full alpha.
        isVisible = false
        // Release the screen-size images.
        setCards { _ in .none }
        setBackdrop(nil)
        setIndicator(.track, nil)
    }

    /// The radius of the physical display corners, in points. macOS reports it through a private property.
    private static func cornerRadius(of screen: NSScreen) -> CGFloat {
        let selector = NSSelectorFromString("_cornerRadius")
        if screen.responds(to: selector),
           let radius = (screen.value(forKey: "_cornerRadius") as? NSNumber)?.doubleValue,
           radius > 0 {
            return CGFloat(radius)
        }
        return Config.fallbackCornerRadius
    }
}
