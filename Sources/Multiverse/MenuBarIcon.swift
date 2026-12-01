import AppKit

/// The menu bar icon: sketch B ("row") from the icon design, `design/icon/menubar-B-rzad.svg`,
/// shipped as `Resources/MenuBarIconTemplate.png` and `@2x`.
enum MenuBarIcon {
    static func image() -> NSImage {
        let image = NSImage(named: "MenuBarIconTemplate") ?? NSImage(size: NSSize(width: 18, height: 18))
        // The menu bar gives it the right colour, also when it is selected or dimmed.
        image.isTemplate = true
        image.accessibilityDescription = "Multiverse"
        return image
    }
}
