import AppKit
import os
import SwiftUI

/// How to use Multiverse, step by step: numbered bubbles whose arrows point at the menu bar icon and at the
/// parts of the settings. Shown once, when the app first works, and from the menu at any time.
final class GuideWindowController {
    private static let shownKey = "guideShown"
    /// The version that ran last. Set from 0.1.20 on: nil means a fresh install or an update from before.
    private static let lastVersionKey = "lastVersion"

    private static let tour = [
        GuideStep(title: "Welcome to Multiverse",
             text: "It lives here, in the menu bar: this icon opens Settings, updates, and this guide. "
                + "Want a quick tour of the settings? Six short steps.",
             anchor: nil),
        GuideStep(title: "Choose how to start it",
             text: "Hold three fingers still, tap and then hold, hold a key, or press the trackpad until it clicks. "
                + "Only the one you choose opens the row; the picture below shows how it goes.",
             anchor: .startGesture),
        GuideStep(title: "Choose the gesture type",
             text: "Drag: the row follows your fingers. Joystick: hold your fingers to one side and the row keeps moving, "
                + "faster the further out. Joystick is handy with many Spaces.",
             anchor: .gestureType),
        GuideStep(title: "Make it faster",
             text: "A higher row speed passes more Spaces with the same swipe.",
             anchor: .speed),
        GuideStep(title: "The indicator",
             text: "Under the row, it shows which Space you are on. Turn it off here, or pick the look you like.",
             anchor: .indicator),
        GuideStep(title: "Try it",
             text: "Start the row the way you chose, slide to a Space, and lift. "
                + "To see this guide again, choose How to Use Multiverse… in this menu.",
             anchor: nil),
        GuideStep(title: "Support Multiverse",
             text: "Multiverse is free and stays free. If it helps you, you can buy me a coffee on Ko-fi. "
                + "It's a tip: it doesn't unlock anything. You'll also find it in this menu.",
             anchor: nil, link: ("Support on Ko-fi", AppDelegate.supportURL)),
    ]

    /// The steps on show: the tour, or the steps of What's New.
    private var steps = tour
    /// True for the tour: its first bubble asks whether to go on.
    private var asksFirst = true

    var settings: SettingsWindowController?
    weak var statusButton: NSStatusBarButton?
    private var popover: NSPopover?
    private var index = 0
    /// Runs once, when the bubble on show is closed: the support window waits for What's New.
    private var whenFinished: (() -> Void)?
    private let log = Logger(subsystem: "io.github.wiciow.multiverse", category: "guide")

    /// The first time the app works: the guide. The first time a new version works: What's New, if it has one,
    /// and then the support window.
    func showOnce() {
        let defaults = UserDefaults.standard
        let previous = defaults.string(forKey: Self.lastVersionKey)
        defaults.set(WhatsNew.version, forKey: Self.lastVersionKey)
        if !defaults.bool(forKey: Self.shownKey) {
            defaults.set(true, forKey: Self.shownKey)
            // At launch the menu bar icon may not be placed yet.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.start() }
        } else if previous != WhatsNew.version, WhatsNew.current == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { SupportWindow.show() }
        } else if previous != WhatsNew.version {
            whenFinished = { SupportWindow.show() }
            log.notice("what's new: \(previous ?? "an older version", privacy: .public) to \(WhatsNew.version, privacy: .public)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.showWhatsNew(from: previous) }
        }
    }

    func start() {
        steps = Self.tour
        asksFirst = true
        index = 0
        present()
    }

    /// The bubble with what is new in this version, at the menu bar icon. "Show Me" points at each new part.
    func showWhatsNew(from previous: String? = nil) {
        guard let news = WhatsNew.current else { return }
        popover?.close()
        let view = WhatsNewView(version: WhatsNew.version, previous: previous, items: news.items,
                                showMe: news.steps.isEmpty ? nil : { [weak self] in
                                    self?.steps = news.steps
                                    self?.asksFirst = false
                                    self?.index = 0
                                    self?.present()
                                },
                                done: { [weak self] in self?.finish() })
        let popover = NSPopover()
        popover.behavior = .applicationDefined
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        self.popover = popover
        NSApp.activate(ignoringOtherApps: true)
        if let button = statusButton, button.window != nil {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            log.notice("what's new at the menu bar icon: shown \(popover.isShown)")
        }
    }

    private func present() {
        popover?.close()
        let step = steps[index]
        let view = StepView(
            number: index + 1, count: steps.count, title: step.title, text: step.text, asks: asksFirst && index == 0,
            link: step.link.map { link in (link.title, { NSWorkspace.shared.open(link.url) }) },
            back: index > 0 ? { [weak self] in self?.go(-1) } : nil,
            next: { [weak self] in self?.go(1) },
            skip: { [weak self] in self?.finish() }
        )
        let popover = NSPopover()
        // Stays open while the user tries the settings it points at.
        popover.behavior = .applicationDefined
        let hosting = NSHostingController(rootView: view)
        // Without this the popover does not take the size of the SwiftUI content.
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        self.popover = popover
        // Multiverse has no Dock icon: bring it forward, or the bubble shows behind the front app.
        NSApp.activate(ignoringOtherApps: true)

        if let anchor = step.anchor, let settings {
            settings.show(page: anchor.page)
            // Give a window that just opened time to lay out, so the anchor has its frame.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self, self.popover === popover, let content = settings.contentView else { return }
                var rect = GuideAnchors.shared.frames[anchor] ?? content.bounds
                if !content.isFlipped {
                    rect.origin.y = content.bounds.height - rect.maxY
                }
                rect = Self.reveal(rect, in: content)
                popover.show(relativeTo: rect, of: content, preferredEdge: .maxX)
                self.log.notice("step \(self.index + 1) at \(String(describing: anchor), privacy: .public) \(rect.debugDescription, privacy: .public): shown \(popover.isShown)")
            }
        } else if let button = statusButton, button.window != nil {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            log.notice("step \(self.index + 1) at the menu bar icon: shown \(popover.isShown)")
        } else {
            log.error("step \(self.index + 1): no menu bar icon to point at")
        }
    }

    /// Scrolls the page until `rect` shows, and returns where it is then: a popover does not open at a part of the
    /// window that is scrolled out of sight.
    private static func reveal(_ rect: NSRect, in content: NSView) -> NSRect {
        func scrollView(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView {
                let frame = scroll.convert(scroll.bounds, to: content)
                if frame.minX <= rect.midX, rect.midX <= frame.maxX { return scroll }
            }
            return view.subviews.lazy.compactMap(scrollView).first
        }
        guard let document = scrollView(in: content)?.documentView else { return rect }
        let inDocument = document.convert(rect, from: content)
        document.scrollToVisible(inDocument.insetBy(dx: 0, dy: -20))
        return document.convert(inDocument, to: content)
    }

    private func go(_ delta: Int) {
        index += delta
        if steps.indices.contains(index) {
            present()
        } else {
            finish()
        }
    }

    private func finish() {
        popover?.close()
        popover = nil
        whenFinished?()
        whenFinished = nil
    }
}

/// One bubble of the guide or of What's New.
struct GuideStep {
    let title: String
    let text: String
    /// Where the arrow points: a part of the settings, or the menu bar icon when nil.
    let anchor: GuideAnchor?
    /// A button that opens a web page, next to Next.
    var link: (title: String, url: URL)? = nil
}

private struct StepView: View {
    let number: Int
    let count: Int
    let title: String
    let text: String
    /// The first bubble of the tour asks whether to go on.
    let asks: Bool
    let link: (title: String, open: () -> Void)?
    let back: (() -> Void)?
    let next: () -> Void
    let skip: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("\(number)")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.accentColor))
                    .accessibilityHidden(true)
                Text(title).font(.headline)
                Spacer()
                Text("\(number) of \(count)").font(.caption).foregroundStyle(.secondary)
            }
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if asks {
                    // The first bubble asks: the tour is optional.
                    Spacer()
                    Button("Not Now", action: skip)
                        .keyboardShortcut(.cancelAction)
                    Button("Show Me Around", action: next)
                        .keyboardShortcut(.defaultAction)
                } else {
                    if number < count {
                        Button("Skip Guide", action: skip).buttonStyle(.link)
                            .keyboardShortcut(.cancelAction)
                    }
                    Spacer()
                    if let back {
                        Button("Back", action: back)
                    }
                    if let link {
                        Button(link.title, action: link.open)
                    }
                    Button(number == count ? "Done" : "Next", action: next)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(16)
        .frame(width: 320)
    }
}
