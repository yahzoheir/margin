import AppKit
import SwiftUI

/// Live view of the config: every change applies immediately and is saved to config.json.
@MainActor
final class SettingsModel: ObservableObject {
    @Published var config: MarginConfig {
        didSet {
            GestureEngine.shared.config = config
            ConfigStore.save(config)
        }
    }
    @Published var trusted = AXIsProcessTrusted()
    private var timer: Timer?

    init() {
        config = GestureEngine.shared.config
    }

    func startWatching() {
        trusted = AXIsProcessTrusted()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard let model = SettingsWindowController.shared.model else { return }
                let now = AXIsProcessTrusted()
                if model.trusted != now { model.trusted = now }
            }
        }
    }

    func stopWatching() {
        timer?.invalidate()
        timer = nil
    }

    var haptics: HapticStrength {
        get { config.effectiveHaptics }
        set {
            if newValue == .off {
                config.haptics = false
            } else {
                config.haptics = true
                config.hapticStrength = newValue
            }
            Haptics.tick(newValue) // preview (felt while a finger rests on the trackpad)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    var openAccessibility: () -> Void
    var openConfigFile: () -> Void

    var body: some View {
        Form {
            Section {
                Toggle("Margin is on", isOn: $model.config.enabled)
                Toggle("Swipe without clicking", isOn: $model.config.swipeMode)
                Toggle("Scrub videos along the bottom edge", isOn: $model.config.swipeScrub)
                    .disabled(!model.config.swipeMode)
                Toggle("Smooth volume and brightness", isOn: $model.config.smoothSteps)
                Toggle("Volume on the left, brightness on the right", isOn: $model.config.swapSides)
            }

            Section {
                Picker("Haptic feedback", selection: Binding(get: { model.haptics }, set: { model.haptics = $0 })) {
                    Text("Off").tag(HapticStrength.off)
                    Text("Light").tag(HapticStrength.light)
                    Text("Medium").tag(HapticStrength.medium)
                    Text("Strong").tag(HapticStrength.strong)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Rest a finger on the trackpad while choosing to feel each strength.")
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledSlider(title: "Edge strip width",
                              value: $model.config.swipeEdgeWidth, range: 0.03...0.10,
                              low: "Thin", high: "Wide")
                LabeledSlider(title: "Slide distance per step",
                              value: $model.config.stepDistance, range: 0.02...0.08,
                              low: "Short", high: "Long")
            } footer: {
                Text("A thinner strip means fewer accidental swipes. A shorter distance changes the level faster.")
                    .foregroundStyle(.secondary)
            }

            Section {
                if model.trusted {
                    Label("Accessibility is on. Swipes show Apple's volume and brightness popups.",
                          systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Accessibility is off", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("Swipes still change volume and brightness, but Apple's popup, click gestures, video scrubbing and corner shortcuts need Accessibility.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Open Accessibility Settings…", action: openAccessibility)
                    }
                }
            }

            Section {
                Button("Edit config file…", action: openConfigFile)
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
    let low: String
    let high: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            Slider(value: $value, in: range) {
                EmptyView()
            } minimumValueLabel: {
                Text(low).font(.caption).foregroundStyle(.secondary)
            } maximumValueLabel: {
                Text(high).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private var window: NSWindow?
    private(set) var model: SettingsModel?

    func show(openAccessibility: @escaping () -> Void, openConfigFile: @escaping () -> Void) {
        if window == nil {
            let model = SettingsModel()
            self.model = model
            let host = NSHostingController(rootView: SettingsView(
                model: model, openAccessibility: openAccessibility, openConfigFile: openConfigFile))
            let w = NSWindow(contentViewController: host)
            w.title = "Margin Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        } else {
            model?.config = GestureEngine.shared.config // pick up edits made in the config file
        }
        model?.startWatching()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        model?.stopWatching()
    }
}
