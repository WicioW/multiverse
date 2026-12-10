import AppKit

/// The menu bar icon: sketch B ("row") from the icon design, `design/icon/menubar-B-rzad.svg`,
/// shipped as `Resources/MenuBarIconTemplate.png` and `@2x`.
enum MenuBarIcon {
    static func image(updateAvailable: Bool = false) -> NSImage {
        let base = NSImage(named: "MenuBarIconTemplate") ?? NSImage(size: NSSize(width: 18, height: 18))
        // The menu bar gives it the right colour, also when it is selected or dimmed.
        base.isTemplate = true
        base.accessibilityDescription = "Multiverse"
        return updateAvailable ? blue(base) : base
    }

    /// The icon in blue. A template image cannot keep a colour, so this one is drawn as a mask
    /// filled with `systemBlue`, which is looked up each time it is drawn (light and dark menu bar).
    private static func blue(_ base: NSImage) -> NSImage {
        let image = NSImage(size: base.size, flipped: false) { rect in
            base.draw(in: rect)
            NSColor.systemBlue.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        image.accessibilityDescription = "Multiverse, update available"
        return image
    }
}
