import AppKit
import SwiftUI

/// What is new in each version: a bubble at the menu bar icon, shown once on the first launch of a new version
/// (not after a fresh install, where the guide shows), and from the menu. The text is in the app, so it works
/// with no internet and always matches the copy that runs. Add an entry for each release that has news:
/// scripts/release.sh stops without one (NO_NEWS=1 for a release with nothing to show).
enum WhatsNew {
    struct Item {
        let symbol: String
        let title: String
        let text: String
    }

    struct Entry {
        let items: [Item]
        /// Bubbles that point at the new parts, after "Show Me". Empty: no "Show Me".
        let steps: [GuideStep]
    }

    // shortcut: only the entry of the running version shows, also after skipping versions; list older
    // entries too if updates that skip a version with news become common.
    static let entries: [String: Entry] = [
        "0.1.25": Entry(
            items: [
                // Again from 0.1.24, out for a few hours only: most updates skip it.
                Item(symbol: "lock.open", title: "One permission less on macOS 27.3",
                     text: "Multiverse no longer needs System & App Protection Override. You can turn it off in "
                        + "System Settings → Privacy & Security."),
                Item(symbol: "arrow.down.circle", title: "Ready for the next macOS",
                     text: "When macOS was updated and a newer Multiverse waits, a small window offers it. "
                        + "It installs only when you click."),
            ],
            steps: []
        ),
        "0.1.24": Entry(
            items: [
                Item(symbol: "lock.open", title: "One permission less on macOS 27.3",
                     text: "Multiverse no longer needs System & App Protection Override. You can turn it off in "
                        + "System Settings → Privacy & Security."),
                Item(symbol: "arrow.right.to.line", title: "Straight to a Space far away",
                     text: "On macOS 27.3 the way there is one jump, not one step for each Space in between."),
                Item(symbol: "computermouse", title: "The mouse can wait",
                     text: "Hold the button without moving for as long as you like: the row stays until you let go."),
            ],
            steps: []
        ),
        "0.1.23": Entry(
            items: [
                Item(symbol: "sparkles", title: "No flash on macOS 27.3",
                     text: "The way to a Space further along no longer flashes, and the text is sharp when you arrive."),
                Item(symbol: "display.2", title: "Works on a second display",
                     text: "With two displays, the gesture could do nothing on one of them. Now it works on both."),
                Item(symbol: "menubar.dock.rectangle", title: "Names for empty desktops",
                     text: "A desktop with no big window has its name from Mission Control, such as Desktop 1."),
            ],
            steps: []
        ),
        "0.1.22": Entry(
            items: [
                Item(symbol: "checkmark.circle", title: "Works on macOS 27.3 again",
                     text: "macOS 27.3 blocked the way Multiverse switched Spaces, so you stayed where you were. "
                        + "It now switches through the Dock. You may see a short flash."),
            ],
            steps: []
        ),
        "0.1.21": Entry(
            items: [
                Item(symbol: "computermouse", title: "Start the row with a mouse",
                     text: "Hold a mouse button, move sideways, and release. You choose the button."),
                Item(symbol: "slider.horizontal.3", title: "Trackpad and Mouse apart",
                     text: "Each has its own page in Settings, with its own gesture type and speed."),
                Item(symbol: "photo.on.rectangle", title: "Better pictures in the row",
                     text: "Quick swipes between Spaces no longer leave cut or empty pictures."),
            ],
            steps: [
                GuideStep(title: "Start the row with a mouse",
                          text: "Turn it on here and choose the button. A click without moving still works as before.",
                          anchor: .mouse),
            ]
        ),
        // The news of 0.1.19 too: 0.1.19 had no What's New to show them.
        "0.1.20": Entry(
            items: [
                Item(symbol: "hand.point.up.left", title: "Start the row your way",
                     text: "Hold still, tap and then hold, hold a key, or press the trackpad."),
                Item(symbol: "sidebar.left", title: "Settings with a sidebar",
                     text: "Start, Movement, Look and Help, each on its own page."),
                Item(symbol: "lifepreserver", title: "Help in one place",
                     text: "The guide, the log and Report a Problem."),
            ],
            steps: [
                GuideStep(title: "Choose how to start the row",
                          text: "Hold still is still the default. The picture below shows how each one goes.",
                          anchor: .startGesture),
                GuideStep(title: "Help in one place",
                          text: "The guide, the log for a bug report, and a link to report a problem.",
                          anchor: .help),
            ]
        ),
    ]

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    static var current: Entry? { entries[version] }
}

struct WhatsNewView: View {
    let version: String
    /// The version before the update, when known.
    let previous: String?
    let items: [WhatsNew.Item]
    let showMe: (() -> Void)?
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("New in Multiverse \(version)").font(.headline)
                if let previous {
                    Text("Updated from \(previous)").font(.caption).foregroundStyle(.secondary)
                }
            }
            ForEach(items, id: \.title) { item in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: item.symbol)
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).fontWeight(.medium)
                        Text(item.text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            HStack {
                Spacer()
                if let showMe {
                    Button("Show Me", action: showMe)
                }
                Button("Got It", action: done)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 320)
    }
}
