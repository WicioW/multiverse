import AppKit
import SwiftUI

/// Offers the newer Multiverse after macOS was updated. `Updater` decides when. It installs only on the click.
final class SystemUpdateWindow: NSWindow {
    private static var shown: SystemUpdateWindow?

    static func show(system: String, current: String, new: String, install: @escaping () -> Void) {
        shown?.close()
        let window = SystemUpdateWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView],
                                        backing: .buffered, defer: true)
        window.title = "Update Multiverse"  // for VoiceOver: the content has its own heading
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        let content = NSHostingView(rootView: SystemUpdateView(
            system: system, current: current, new: new,
            later: { [weak window] in window?.close() },
            install: { [weak window] in
                window?.close()
                install()
            }
        ))
        content.safeAreaRegions = []  // the content goes under the clear title bar
        window.contentView = content
        window.setContentSize(content.fittingSize)
        window.center()
        shown = window
        // Multiverse has no Dock icon: without this the window opens behind the front app.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    static func dismiss() {
        shown?.close()
    }

    /// Esc.
    override func cancelOperation(_ sender: Any?) {
        close()
    }
}

struct SystemUpdateView: View {
    let system: String
    let current: String
    let new: String
    let later: () -> Void
    let install: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color(nsColor: .systemBlue)))
                    .accessibilityHidden(true)
                Text("Update Multiverse for macOS \(system)").font(.system(size: 17, weight: .bold))
            }
            Text("Your Mac has a new macOS. The Multiverse you have, \(current), was made before it and may not switch "
                + "Spaces correctly. Version \(new) is ready.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("It takes a few seconds, and Multiverse opens again by itself.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Not Now", action: later)
                Button("Install Update", action: install).keyboardShortcut(.defaultAction)
            }
        }
        .padding(EdgeInsets(top: 36, leading: 24, bottom: 20, trailing: 24))
        .frame(width: 428)
    }
}
