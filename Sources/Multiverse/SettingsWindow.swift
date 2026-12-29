import AppKit
import SwiftUI

/// The settings window: a sidebar of pages (Trackpad, Mouse, Look, Help, and Permissions while one is missing).
/// Every change applies at once (AppSettings saves it), so there is no OK button.
final class SettingsWindowController {
    private var window: NSWindow?
    private var hosting: NSViewController?
    /// Starts the step-by-step guide again.
    var showGuide: () -> Void = {}
    /// Shows What's New of this version again.
    var showWhatsNew: () -> Void = {}
    /// Which permissions Multiverse has; AppDelegate keeps it current.
    let permissions = Permissions()
    private let navigation = SettingsNavigation()

    /// Opens the window on `page`; with none, on the page it showed last, or on Permissions while one is missing.
    func show(page: SettingsPage? = nil) {
        if window == nil {
            let root = SettingsRoot(settings: AppSettings.shared, permissions: permissions, navigation: navigation,
                                    showGuide: { [weak self] in self?.showGuide() },
                                    showWhatsNew: { [weak self] in self?.showWhatsNew() })
            let hosting = NSHostingController(rootView: root)
            hosting.sizingOptions = [.minSize]
            let window = NSWindow(contentViewController: hosting)
            window.styleMask = [.titled, .closable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
            self.hosting = hosting
        }
        if let page {
            navigation.page = page
        } else if !(permissions.accessibility && permissions.screenRecording) {
            navigation.page = .permissions
        }
        // Multiverse has no Dock icon: bring it forward, or the window opens behind the front app.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// The view the guide's arrows point into, with the frames `GuideAnchors` holds.
    var contentView: NSView? { hosting?.view }
}

/// The pages of the settings window.
enum SettingsPage: String, CaseIterable, Identifiable {
    case permissions, trackpad, mouse, look, help

    var id: String { rawValue }

    var title: String {
        switch self {
        case .permissions: return "Permissions"
        case .trackpad: return "Trackpad"
        case .mouse: return "Mouse"
        case .look: return "Look"
        case .help: return "Help"
        }
    }

    var symbol: String {
        switch self {
        case .permissions: return "exclamationmark.triangle.fill"
        case .trackpad: return "rectangle.and.hand.point.up.left"
        case .mouse: return "computermouse"
        case .look: return "paintpalette"
        case .help: return "lifepreserver"
        }
    }
}

/// The page the window shows. A class, not @State: the Command Line Tools have no SwiftUI macros.
final class SettingsNavigation: ObservableObject {
    @Published var page: SettingsPage = .trackpad
}

/// The two permissions, with a page of their own in the settings while one is missing.
final class Permissions: ObservableObject {
    @Published var accessibility = true
    @Published var screenRecording = true
    var openAccessibility: () -> Void = {}
    /// What System Settings calls the Accessibility permission. The permission is the same one under each name.
    static var accessibilityName: String {
        if addsAppByHand { return "System & App Protection Override" }
        if #available(macOS 27.0, *) { return "Device Control and Data Access" }
        return "Accessibility"
    }
    /// "Choose Apps" of macOS 27.3 gives access to single apps only: AXIsProcessTrusted() can then say yes while
    /// the gesture tap and the swipes for the Dock do not work. Posting events needs the full access.
    static var hasAccessibility: Bool {
        AXIsProcessTrusted() && (!addsAppByHand || CGPreflightPostEventAccess())
    }
    /// From macOS 27.3 the list has no switch for an app that asked: the user adds the app with the + button.
    static var addsAppByHand: Bool {
        if #available(macOS 27.3, *) { return true }
        return false
    }
    var openScreenRecording: () -> Void = {}
}

/// The parts of the settings the guide points at.
enum GuideAnchor: Hashable {
    case gestureType, startGesture, speed, mouse, indicator, help

    /// The settings page it is on.
    var page: SettingsPage {
        switch self {
        case .startGesture, .gestureType, .speed: return .trackpad
        case .mouse: return .mouse
        case .indicator: return .look
        case .help: return .help
        }
    }
}

/// Where each `GuideAnchor` is in the settings window, in its content view's coordinates (top left origin).
final class GuideAnchors {
    static let shared = GuideAnchors()
    var frames: [GuideAnchor: CGRect] = [:]
}

extension View {
    /// `guideAnchor` when there is one: the Mouse page repeats the Trackpad sections without anchors.
    @ViewBuilder func guideAnchor(_ anchor: GuideAnchor?) -> some View {
        if let anchor { guideAnchor(anchor) } else { self }
    }

    /// Records this view's frame for the guide.
    func guideAnchor(_ anchor: GuideAnchor) -> some View {
        background(GeometryReader { geometry in
            let frame = geometry.frame(in: .named(SettingsRoot.space))
            Color.clear
                .onAppear { GuideAnchors.shared.frames[anchor] = frame }
                .onChange(of: frame) { _, new in GuideAnchors.shared.frames[anchor] = new }
        })
    }
}

private struct SettingsRoot: View {
    static let space = "settings"
    @ObservedObject var settings: AppSettings
    @ObservedObject var permissions: Permissions
    @ObservedObject var navigation: SettingsNavigation
    let showGuide: () -> Void
    let showWhatsNew: () -> Void

    private var missingPermission: Bool { !(permissions.accessibility && permissions.screenRecording) }

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { navigation.page }, set: { if let page = $0 { navigation.page = page } })) {
                ForEach(SettingsPage.allCases.filter { $0 != .permissions || missingPermission }) { page in
                    Label {
                        Text(page.title)
                    } icon: {
                        Image(systemName: page.symbol)
                            .foregroundStyle(page == .permissions ? Color.orange : Color.accentColor)
                    }
                    .tag(page)
                }
            }
            .navigationSplitViewColumnWidth(170)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch navigation.page {
                case .permissions: PermissionsPage(permissions: permissions)
                case .trackpad: TrackpadPage(settings: settings)
                case .mouse: MousePage(settings: settings)
                case .look: LookPage(settings: settings)
                case .help: HelpPage(showGuide: showGuide, showWhatsNew: showWhatsNew)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(navigation.page.title)
        }
        .coordinateSpace(name: Self.space)
        .frame(minWidth: 680, idealWidth: 680, minHeight: 500, idealHeight: 500)
        .onChange(of: missingPermission) { _, missing in
            if !missing, navigation.page == .permissions { navigation.page = .trackpad }
        }
    }
}

private struct PermissionsPage: View {
    @ObservedObject var permissions: Permissions

    var body: some View {
        Form {
            Section {
                PermissionRow(title: "Screen & System Audio Recording", granted: permissions.screenRecording,
                              open: permissions.openScreenRecording)
                PermissionRow(title: Permissions.accessibilityName, granted: permissions.accessibility,
                              open: permissions.openAccessibility)
            } footer: {
                Text("Multiverse does nothing until both are on.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct TrackpadPage: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form {
            Section("Start the row with") {
                Picker("Start", selection: $settings.startGesture) {
                    ForEach(StartGesture.allCases) { start in Text(start.title).tag(start) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .guideAnchor(.startGesture)
                StartGesturePicture(gesture: settings.startGesture, key: settings.startKey)
                    .frame(maxWidth: .infinity)
                    .frame(height: 130)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.sky))
                Text(settings.startGesture.text)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if settings.startGesture == .key {
                    Picker("Key", selection: $settings.startKey) {
                        ForEach(StartKey.allCases) { key in Text(key.title).tag(key) }
                    }
                }
                if settings.startGesture == .hold {
                    LabeledSlider(
                        title: "Hold before the row appears", value: $settings.holdDelay, range: AppSettings.holdDelayRange,
                        text: String(format: "%.2f s", settings.holdDelay)
                    )
                }
            }
            MovementSections(
                joystick: $settings.joystick, sensitivity: $settings.sensitivity, deadZone: $settings.deadZone,
                follows: "your fingers", travel: "per swipe", width: "% of the trackpad width", scale: 100, anchored: true
            )
        }
    }
}

/// Waits for the next press of a mouse button other than the left and right ones, and swallows it.
final class MouseButtonRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    private var monitor: Any?

    func toggle(_ done: @escaping (Int) -> Void) {
        if isRecording { stop(); return }
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { [weak self] event in
            done(event.buttonNumber)
            self?.stop()
            return nil
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        isRecording = false
    }

    static func name(_ button: Int) -> String {
        switch button {
        case 2: return "Middle button (the wheel)"
        case 3: return "Button 4 (often Back)"
        case 4: return "Button 5 (often Forward)"
        default: return "Button \(button + 1)"
        }
    }
}

private struct MousePage: View {
    @ObservedObject var settings: AppSettings
    @StateObject private var recorder = MouseButtonRecorder()

    var body: some View {
        Form {
            Section {
                Toggle("Mouse button", isOn: $settings.mouseStart)
                    .guideAnchor(.mouse)
                LabeledContent("Button") {
                    HStack {
                        Text(recorder.isRecording ? "Press a mouse button…" : MouseButtonRecorder.name(settings.mouseButton))
                            .foregroundStyle(.secondary)
                        Button(recorder.isRecording ? "Cancel" : "Change…") {
                            recorder.toggle { settings.mouseButton = $0 }
                        }
                    }
                }
                .disabled(!settings.mouseStart)
            } header: {
                Text("Start the row with")
            } footer: {
                Text("Hold the button and move the mouse sideways. Release to switch. "
                    + "A click without movement stays a normal click. To choose a button, click Change… "
                    + "and press it over this window. The left and right buttons cannot be used.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            MovementSections(
                joystick: $settings.mouseJoystick, sensitivity: $settings.mouseSensitivity, deadZone: $settings.mouseDeadZone,
                follows: "the mouse", travel: String(format: "per %.0f pt of movement", Config.mouseTrackpadWidth),
                width: " pt from where the row started", scale: Double(Config.mouseTrackpadWidth), anchored: false
            )
            .disabled(!settings.mouseStart)
        }
        .onDisappear { recorder.stop() }
    }
}

/// Gesture type and speed, for the trackpad or the mouse. The dead zone is a part of the trackpad width;
/// `scale` turns it into the number the text shows.
private struct MovementSections: View {
    @Binding var joystick: Bool
    @Binding var sensitivity: Double
    @Binding var deadZone: Double
    let follows: String
    let travel: String
    let width: String
    let scale: Double
    let anchored: Bool

    var body: some View {
        Section("Gesture type") {
            HStack(spacing: 12) {
                ModeChoice(title: "Drag", text: "The row follows \(follows).", joystick: false,
                           isSelected: !joystick) { joystick = false }
                ModeChoice(title: "Joystick", text: "Hold to one side and the row keeps moving.", joystick: true,
                           isSelected: joystick) { joystick = true }
            }
            .guideAnchor(anchored ? .gestureType : nil)
        }

        Section("Speed") {
            LabeledSlider(
                title: "Row speed", value: $sensitivity, range: AppSettings.sensitivityRange,
                text: joystick
                    ? String(format: "up to %.1f Spaces per second", Config.joystickMaxSpeed * min(sensitivity, 2))
                    : String(format: "%.1f Spaces ", Config.dockTravelPerTrackpadWidth * sensitivity) + travel
            )
            .guideAnchor(anchored ? .speed : nil)
            if joystick {
                LabeledSlider(
                    title: "Dead zone", value: $deadZone, range: AppSettings.deadZoneRange,
                    text: String(format: "%.0f", deadZone * scale) + width
                )
            }
        }
    }
}

private struct LookPage: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form {
            Section("Indicator") {
                Toggle("Show the indicator under the row", isOn: $settings.showIndicator)
                    .guideAnchor(.indicator)
                Text(settings.joystick
                    ? "It shows the Space you are on, and where your fingers are against the point where the hold ended: "
                        + "inside the middle the row stands still, further out it moves faster."
                    : "It shows the Space you are on among all your Spaces.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if settings.showIndicator {
                    ForEach(JoystickIndicatorStyle.allCases) { style in
                        IndicatorChoice(style: style, fingers: settings.joystick, isSelected: settings.joystickIndicator == style) {
                            settings.joystickIndicator = style
                        }
                    }
                }
            }
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let granted: Bool
    let open: () -> Void

    var body: some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? .green : .orange)
            Text(title)
            Spacer()
            if granted {
                Text("On").foregroundStyle(.secondary)
            } else {
                Button("Turn On…", action: open)
            }
        }
    }
}

/// What Multiverse logged in the last days, as a file to attach to a bug report, and the way to report one.
private struct HelpPage: View {
    let showGuide: () -> Void
    let showWhatsNew: () -> Void
    /// A class, not @State: the Command Line Tools have no SwiftUI macros.
    final class Status: ObservableObject {
        @Published var busy = false
        @Published var copied = false
    }
    @StateObject private var status = Status()

    var body: some View {
        Form {
            Section {
                HStack {
                    Label("Multiverse.log", systemImage: "doc.text")
                        .guideAnchor(.help)
                    Spacer()
                    if status.busy { ProgressView().controlSize(.small) }
                    Button("Show in Finder") { save { NSWorkspace.shared.activateFileViewerSelecting([$0]) } }
                    Button(status.copied ? "Copied" : "Copy") {
                        save { url in
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString((try? String(contentsOf: url, encoding: .utf8)) ?? "", forType: .string)
                            status.copied = true
                        }
                    }
                }
                .disabled(status.busy)
            } header: {
                Text("Log")
            } footer: {
                Text("What Multiverse did in the last 3 days: gestures, permissions, updates. It stays on this Mac. "
                    + "It holds app names, no pictures and no window titles.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Text("A short tour of the menu bar icon and these settings.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Show the Guide", action: showGuide)
                }
                if WhatsNew.current != nil {
                    HStack {
                        Text("What's new in version \(WhatsNew.version).")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Show What's New", action: showWhatsNew)
                    }
                }
                HStack {
                    Text("Something doesn't work?").foregroundStyle(.secondary)
                    Spacer()
                    Link("Report a Problem", destination: URL(string: "https://github.com/WicioW/multiverse/issues/new")!)
                }
            }
        }
    }

    /// Writes the log to ~/Library/Logs/Multiverse.log. It is read from the system log on demand,
    /// so Multiverse writes nothing while it runs.
    private func save(then done: @escaping (URL) -> Void) {
        let status = status
        status.busy = true
        status.copied = false
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Multiverse.log")
        DispatchQueue.global(qos: .userInitiated).async {
            FileManager.default.createFile(atPath: url.path, contents: nil)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
            process.arguments = ["show", "--last", "3d", "--style", "compact",
                                 "--predicate", "subsystem == \"io.github.wiciow.multiverse\""]
            process.standardOutput = try? FileHandle(forWritingTo: url)
            try? process.run()
            process.waitUntilExit()
            DispatchQueue.main.async {
                status.busy = false
                done(url)
            }
        }
    }
}

private extension Color {
    /// The dark sky behind the pictures, like the row's.
    static let sky = Color(red: 0.12, green: 0.13, blue: 0.2)
}

private struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(text).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range)
                .accessibilityLabel(title)
                .accessibilityValue(text)
        }
    }
}

/// One indicator to choose, with its picture on a dark sky like the row's.
private struct IndicatorChoice: View {
    let style: JoystickIndicatorStyle
    let fingers: Bool
    let isSelected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .font(.title3)
                Text(style.title)
                    .frame(width: 110, alignment: .leading)
                Image(nsImage: JoystickIndicator.preview(style, fingers: fingers))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 36)
                    .padding(.horizontal, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.sky)
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// One gesture type to choose, with a small picture of how it moves the row.
private struct ModeChoice: View {
    let title: String
    let text: String
    let joystick: Bool
    let isSelected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 8) {
                ModePicture(joystick: joystick)
                    .frame(height: 64)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.sky))
                HStack(spacing: 6) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    Text(title).font(.headline)
                }
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: isSelected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title): \(text)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Drag: the fingers slide left and the Spaces to the right come under them.
/// Joystick: the fingers rest to the right of the center and the row streams on, chevrons ahead of it.
private struct ModePicture: View {
    let joystick: Bool
    private static let accent = Color(red: 0.35, green: 0.78, blue: 0.98)

    var body: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let rowY = c.y - 12, handY = c.y + 16
            // The row: five screens, the middle one lit.
            for i in -2...2 {
                let w: CGFloat = i == 0 ? 22 : 16, h: CGFloat = i == 0 ? 14 : 10
                let rect = CGRect(x: c.x + CGFloat(i) * 24 - w / 2, y: rowY - h / 2, width: w, height: h)
                context.fill(Path(roundedRect: rect, cornerRadius: 2.5), with: .color(i == 0 ? Self.accent : .white.opacity(0.3)))
            }
            func arrow(_ x0: CGFloat, _ x1: CGFloat, _ y: CGFloat, _ color: Color) {
                let back: CGFloat = x1 > x0 ? -4 : 4
                var path = Path()
                path.move(to: CGPoint(x: x0, y: y)); path.addLine(to: CGPoint(x: x1, y: y))
                path.move(to: CGPoint(x: x1 + back, y: y - 3.5)); path.addLine(to: CGPoint(x: x1, y: y)); path.addLine(to: CGPoint(x: x1 + back, y: y + 3.5))
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            func fingers(at x: CGFloat) {
                for dx in [-7.0, 0, 7] as [CGFloat] {
                    let r: CGFloat = 3.2
                    context.fill(Path(ellipseIn: CGRect(x: x + dx - r, y: handY - r - (dx == 0 ? 2 : 0), width: 2 * r, height: 2 * r)), with: .color(.white.opacity(0.9)))
                }
            }
            if joystick {
                // The center, the fingers held to the right of it, and the row streaming on.
                var track = Path()
                track.move(to: CGPoint(x: c.x - 40, y: handY)); track.addLine(to: CGPoint(x: c.x + 40, y: handY))
                context.stroke(track, with: .color(.white.opacity(0.2)), lineWidth: 2)
                context.stroke(Path(ellipseIn: CGRect(x: c.x - 4.5, y: handY - 4.5, width: 9, height: 9)), with: .color(.white.opacity(0.7)), lineWidth: 1.5)
                var speed = Path()
                speed.move(to: CGPoint(x: c.x, y: handY)); speed.addLine(to: CGPoint(x: c.x + 26, y: handY))
                context.stroke(speed, with: .color(Self.accent.opacity(0.8)), lineWidth: 3)
                fingers(at: c.x + 30)
                for k in 0..<3 {
                    let x = c.x + 66 + CGFloat(k) * 6
                    var chevron = Path()
                    chevron.move(to: CGPoint(x: x - 3, y: rowY - 4)); chevron.addLine(to: CGPoint(x: x, y: rowY)); chevron.addLine(to: CGPoint(x: x - 3, y: rowY + 4))
                    context.stroke(chevron, with: .color(Self.accent.opacity(0.4 + 0.3 * Double(k))), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                }
            } else {
                // Fingers to the left bring the next Space, on the right, under them.
                fingers(at: c.x + 8)
                arrow(c.x - 8, c.x - 34, handY, .white.opacity(0.6))
                arrow(c.x + 64, c.x + 82, rowY, Self.accent.opacity(0.8))
            }
        }
        .accessibilityHidden(true)
    }
}
