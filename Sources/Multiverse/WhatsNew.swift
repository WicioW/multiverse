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
