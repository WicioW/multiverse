import AppKit

/// The first row of the menu while an update waits: a blue banner, the same news as the blue menu bar icon.
/// The same look as in the other apps (InvertedCursor). The whole banner is the button.
final class UpdateBanner: NSView {
    private let version: String
    private let updating: Bool

    init(version: String, updating: Bool) {
        self.version = version
        self.updating = updating
        super.init(frame: NSRect(x: 0, y: 0, width: 280, height: 52))
        autoresizingMask = .width  // the menu's width
        setAccessibilityElement(true)
        setAccessibilityRole(updating ? .staticText : .button)
        setAccessibilityLabel(updating ? "Updating to \(version)" : "Update \(version) available, install")
    }

    required init?(coder: NSCoder) { nil }

    /// The menu would wash the blue out.
    override var allowsVibrancy: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let box = bounds.insetBy(dx: 5, dy: 3)
        let lit = !updating && enclosingMenuItem?.isHighlighted == true
        let blue = NSColor.systemBlue
        (lit ? blue.blended(withFraction: 0.15, of: .black) ?? blue : blue).setFill()
        NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()

        let look = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold).applying(.init(paletteColors: [.white]))
        if let arrow = NSImage(systemSymbolName: "arrow.down", accessibilityDescription: nil)?.withSymbolConfiguration(look) {
            arrow.draw(in: NSRect(x: box.minX + 20 - arrow.size.width / 2, y: box.midY - arrow.size.height / 2,
                                  width: arrow.size.width, height: arrow.size.height))
        }
        Self.text(updating ? "Updating…" : "Update available", .systemFont(ofSize: 13, weight: .semibold), .white)
            .draw(at: NSPoint(x: box.minX + 38, y: box.midY))
        Self.text("Version \(version)", .systemFont(ofSize: 11), .white)
            .draw(at: NSPoint(x: box.minX + 38, y: box.midY - 16))

        guard !updating else { return }
        let label = Self.text("Install", .systemFont(ofSize: 12, weight: .semibold), .systemBlue)
        let size = label.size()
        let button = NSRect(x: box.maxX - 10 - size.width - 20, y: box.midY - 11, width: size.width + 20, height: 22)
        NSColor.white.setFill()
        NSBezierPath(roundedRect: button, xRadius: 5, yRadius: 5).fill()
        label.draw(at: NSPoint(x: button.minX + 10, y: button.midY - size.height / 2))
    }

    private static func text(_ string: String, _ font: NSFont, _ color: NSColor) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
    }

    override func mouseUp(with event: NSEvent) {
        _ = accessibilityPerformPress()
    }

    /// A menu item with its own view neither closes the menu nor sends its action: do both here.
    override func accessibilityPerformPress() -> Bool {
        guard let item = enclosingMenuItem, let action = item.action else { return false }
        item.menu?.cancelTracking()
        DispatchQueue.main.async { NSApp.sendAction(action, to: item.target, from: item) }
        return true
    }
}
