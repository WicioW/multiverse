import AppKit

/// The menu bar icon: sketch B ("row") from the icon design, `design/icon/menubar-B-rzad.svg`,
/// shipped as `Resources/MenuBarIconTemplate.png` and `@2x`.
enum MenuBarIcon {
    enum State {
        case normal
        /// A permission is missing, so the gesture does nothing: orange.
        case needsPermission
        /// A new version waits: blue.
        case updateAvailable
    }

    static func image(_ state: State = .normal) -> NSImage {
        let base = NSImage(named: "MenuBarIconTemplate") ?? NSImage(size: NSSize(width: 18, height: 18))
        // The menu bar gives it the right colour, also when it is selected or dimmed.
        base.isTemplate = true
        base.accessibilityDescription = "Multiverse"
        switch state {
        case .normal: return base
        case .needsPermission: return tinted(base, .systemOrange, "Multiverse, permission needed")
        case .updateAvailable: return tinted(base, .systemBlue, "Multiverse, update available")
        }
    }

    /// The icon in one colour. A template image cannot keep a colour, so this one is drawn as a mask
    /// filled with a system colour, which is looked up each time it is drawn (light and dark menu bar).
    private static func tinted(_ base: NSImage, _ color: NSColor, _ description: String) -> NSImage {
        let image = NSImage(size: base.size, flipped: false) { rect in
            base.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        image.accessibilityDescription = description
        return image
    }
}
