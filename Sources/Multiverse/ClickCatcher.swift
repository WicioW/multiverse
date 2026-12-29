import AppKit

/// An invisible window under the pointer. A click goes to it and not to the app below, and a file dropped on it goes
/// back to where it came from. It needs no permission, unlike an event tap.
final class ClickCatcher {
    private let size: CGFloat
    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: size, height: size), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        // Set, not left at its default: a clear window then takes clicks too.
        panel.ignoresMouseEvents = false
        panel.contentView = DropRefuser()
        return panel
    }()

    init(size: CGFloat) {
        self.size = size
    }

    var isVisible: Bool { panel.isVisible }

    /// Puts it under the pointer, or moves it there.
    func show() {
        let pointer = NSEvent.mouseLocation
        if !panel.isVisible || hypot(pointer.x - panel.frame.midX, pointer.y - panel.frame.midY) > size / 6 {
            panel.setFrameOrigin(NSPoint(x: pointer.x - size / 2, y: pointer.y - size / 2))
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func hide() {
        panel.orderOut(nil)
    }
}

/// macOS looks past a window that knows no dragged types, so this one names them and then refuses every drop.
private final class DropRefuser: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL, .URL, .string, .init("NSFilenamesPboardType"), .init("public.data"), .init("public.item")])
    }

    required init?(coder: NSCoder) { nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { [] }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { [] }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { false }
}
