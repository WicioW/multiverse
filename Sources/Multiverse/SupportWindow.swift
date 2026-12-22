import AppKit
import SwiftUI

/// Asks for support on Ko-fi, once after each update, never after a fresh install. `GuideWindowController`
/// decides when. The same look as in the other apps (InvertedCursor).
final class SupportWindow: NSWindow {
    private static var shown: SupportWindow?

    static func show() {
        shown?.close()
        let window = SupportWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView],
                                   backing: .buffered, defer: true)
        window.title = "Support Multiverse"  // for VoiceOver: the content has its own heading
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        let content = NSHostingView(rootView: SupportView(done: { [weak window] in window?.close() }))
        content.safeAreaRegions = []  // the content goes under the clear title bar
        window.contentView = content
        window.setContentSize(content.fittingSize)
        window.center()
        shown = window
        // Multiverse has no Dock icon: without this the window opens behind the front app.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Esc.
    override func cancelOperation(_ sender: Any?) {
        close()
    }
}

struct SupportView: View {
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                // The colors of the window, swapped.
                Image(systemName: "heart.fill")
                    .font(.system(size: 19))
                    .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color(nsColor: .labelColor)))
                    .accessibilityHidden(true)
                Text("Help Multiverse keep growing").font(.system(size: 17, weight: .bold))
            }
            Text("Multiverse is free, with no ads and no tracking. If it helps you, Ko-fi is the only way to fund its development.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button { NSWorkspace.shared.open(AppDelegate.supportURL) } label: {
                Label("Support on Ko-fi", systemImage: "cup.and.saucer.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: AppDelegate.supportColor)))
            }
            .buttonStyle(.plain)
            Button { NSWorkspace.shared.open(AppDelegate.repositoryURL) } label: {
                Label("A star on GitHub helps more people find it.", systemImage: "star")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack {
                Text("Thank you for using it.").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                Button("Done", action: done).keyboardShortcut(.defaultAction)
            }
        }
        .padding(EdgeInsets(top: 36, leading: 24, bottom: 20, trailing: 24))
        .frame(width: 428)
    }
}
