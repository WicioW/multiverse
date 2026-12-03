import AppKit
import SwiftUI

/// The settings window: how the row moves after the hold, the joystick indicator, and the two sliders.
/// Every change applies at once (AppSettings saves it), so there is no OK button.
final class SettingsWindowController {
    private var window: NSWindow?

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(settings: AppSettings.shared))
            let window = NSWindow(contentViewController: hosting)
            window.title = "Multiverse Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        // Multiverse has no Dock icon: bring it forward, or the window opens behind the front app.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct SettingsView: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form {
            Section("After the hold") {
                Picker("Mode", selection: $settings.joystick) {
                    Text("Drag: the row follows your fingers").tag(false)
                    Text("Joystick: hold your fingers to the side to keep the row moving").tag(true)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
            }

            Section("Gesture") {
                LabeledSlider(
                    title: "Hold before the row appears", value: $settings.holdDelay, range: AppSettings.holdDelayRange,
                    text: String(format: "%.2f s", settings.holdDelay)
                )
                LabeledSlider(
                    title: "Row speed", value: $settings.sensitivity, range: AppSettings.sensitivityRange,
                    text: settings.joystick
                        ? String(format: "up to %.1f Spaces per second", Config.joystickMaxSpeed * settings.joystickSensitivity)
                        : String(format: "%.1f Spaces per swipe", Config.dockTravelPerTrackpadWidth * settings.sensitivity)
                )
                if settings.joystick {
                    LabeledSlider(
                        title: "Dead zone", value: $settings.deadZone, range: AppSettings.deadZoneRange,
                        text: String(format: "%.0f%% of the trackpad width", settings.deadZone * 100)
                    )
                }
            }

            if settings.joystick {
                Section("Joystick indicator") {
                    Text("Under the row, it shows where your fingers are against the point where the hold ended: "
                        + "inside the middle the row stands still, further out it moves faster.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    ForEach(JoystickIndicatorStyle.allCases) { style in
                        IndicatorChoice(style: style, isSelected: settings.joystickIndicator == style) {
                            settings.joystickIndicator = style
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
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
                Image(nsImage: JoystickIndicator.preview(style))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 36)
                    .padding(.horizontal, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(red: 0.12, green: 0.13, blue: 0.2))
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
