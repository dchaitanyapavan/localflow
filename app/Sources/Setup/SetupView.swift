import AVFoundation
import LocalFlowCore
import LocalFlowSpeech
import SwiftUI

/// One page with everything the app needs. The steps can be done in any order while the models download.
struct SetupView: View {
    let app: AppDelegate
    @State private var trial = ""
    @FocusState private var trialFocused: Bool

    private var isReady: Bool { [.ready, .unloaded].contains(app.models.state) && app.microphone == .authorized }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Talk instead of typing").font(.title.bold())
                Text("LocalFlow turns speech into clean text in any app. Everything runs on this Mac: nothing you say leaves it.")
                    .foregroundStyle(.secondary)
            }
            modelStep
            microphoneStep
            controlStep
            Step(title: "Shortcut", done: app.control == .full, detail: shortcutHelp) {
                if app.control == .full { HoldKeyPicker(app: app).fixedSize() }
            }
            Step(title: "Try it", done: !trial.isEmpty, detail: "Click in the box, hold the shortcut and say: \"Let's meet at seven, no, eight.\"") {}
            TextField("Your words appear here", text: $trial, axis: .vertical)
                .lineLimit(3, reservesSpace: true)
                .textFieldStyle(.roundedBorder)
                .focused($trialFocused)
                .disabled(!isReady)
                .padding(.leading, 34)
            HStack {
                Text("LocalFlow lives in the menu bar, at the top right of your screen.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                LoginToggle(app: app)
                Button("Done") {
                    app.settings.finishedSetup = true
                    app.windows.close(.setup)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isReady)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 560)
        .onChange(of: isReady) { if isReady { trialFocused = true } }
    }

    @ViewBuilder private var modelStep: some View {
        let size = app.models.size.formatted(.byteCount(style: .file))
        switch app.models.state {
        case .missing:
            Step(title: "Download the models", done: false, detail: "\(size), once. The speech model is NVIDIA Nemotron, under the [NVIDIA Open Model License](https://www.nvidia.com/en-us/agreements/enterprise-software/nvidia-open-model-license/).") {
                Button("Download") { app.models.download() }
            }
        case .downloading(let bytes):
            Step(title: "Downloading the models", done: false, detail: "\(bytes.formatted(.byteCount(style: .file))) of \(size)") {
                ProgressView(value: Double(bytes), total: Double(app.models.size)).frame(width: 110)
                Button("Pause") { app.models.pause() }
            }
        case .loading: Step(title: "Preparing the models", done: false, detail: "The first time can take a minute.") { ProgressView().controlSize(.small) }
        case .ready, .unloaded: Step(title: "Models", done: true, detail: "Ready.") {}
        case .failed(let message):
            Step(title: "The models aren't ready", done: false, detail: message) { Button("Try Again") { app.models.download() } }
        }
    }

    @ViewBuilder private var microphoneStep: some View {
        switch app.microphone {
        case .authorized: Step(title: "Microphone", done: true, detail: "Only on while you dictate.") { LevelMeter(app: app) }
        case .notDetermined:
            Step(title: "Microphone", done: false, detail: "Only on while you dictate.") {
                Button("Allow…") {
                    Task {
                        _ = await Microphone.requestAccess()
                        app.refresh()
                    }
                }
            }
        default:
            Step(title: "Microphone", done: false, detail: "Access is off. Turn on LocalFlow in System Settings.") {
                Button("Open Settings") { Permissions.openSettings("Privacy_Microphone") }
            }
        }
    }

    private var controlStep: some View {
        let detail = switch app.control {
        case .full: "Lets LocalFlow notice the shortcut and paste for you."
        case .someApps: "LocalFlow may only control some apps, so the shortcut and paste won't work everywhere. Choose full access in System Settings."
        case .none where Permissions.hasOverride: "Lets LocalFlow notice the shortcut and paste for you. In System Settings press +, add LocalFlow and choose full access, not \"Choose Apps\"."
        case .none: "Lets LocalFlow notice the shortcut and paste for you. It never records what you type. Without it, your text is copied and you press ⌘V."
        }
        return Step(title: Permissions.controlName, done: app.control == .full, detail: detail) {
            if app.control != .full { Button("Open Settings") { Permissions.askForControl() } }
        }
    }

    private var shortcutHelp: String {
        if app.control != .full { return "Until then: hold \(app.comboName), talk, let go, then press ⌘V." }
        let fn = app.settings.holdKey == .fn ? " In System Settings → Keyboard, set \"Press 🌐 key to\" to \"Do Nothing\"." : ""
        return "Hold it, talk, let go. Tap twice to talk hands-free, then tap once to finish. Esc cancels.\(fn)"
    }
}

private struct Step<Action: View>: View {
    let title: String, done: Bool, detail: String
    @ViewBuilder let action: Action

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary)).font(.title3).frame(width: 22)
                .accessibilityLabel(done ? "Done" : "To do")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(.init(detail)).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            action
        }
        .accessibilityElement(children: .contain)
    }
}

/// Opens the microphone for a few seconds, only when asked.
private struct LevelMeter: View {
    let app: AppDelegate
    @State private var level = 0.0
    @State private var test: Task<Void, Never>?

    var body: some View {
        if test != nil { ProgressView(value: level).frame(width: 90).accessibilityLabel("Microphone level") }
        Button(test == nil ? "Test" : "Stop") { test == nil ? start() : test?.cancel() }
            .disabled(app.dictation.isListening)
            .onDisappear { test?.cancel() }
    }

    private func start() {
        test = Task {
            let microphone = Microphone(), events = microphone.start(deviceID: app.settings.microphoneID)
            let timeout = Task {
                try? await Task.sleep(for: .seconds(5))
                microphone.stop()
            }
            var silence = SilenceDetector()
            for await case .audio(let samples) in events {
                silence.add(samples)
                level = max(min(1, Double(silence.level) * 12), level * 0.85)
            }
            microphone.stop()
            timeout.cancel()
            test = nil
        }
    }
}

struct HoldKeyPicker: View {
    let app: AppDelegate

    var body: some View {
        Picker("Shortcut", selection: Binding(get: { app.settings.holdKey }, set: {
            app.settings.holdKey = $0
            app.refresh()
        })) {
            ForEach(HoldKey.allCases) { Text("Hold \($0.name)").tag(HoldKey?.some($0)) }
            Text("Custom").tag(HoldKey?.none)
        }
        .labelsHidden()
    }
}

/// Launch at login is kept by macOS, not in our settings, so the view asks it each time.
struct LoginToggle: View {
    let app: AppDelegate
    @State private var isOn = false

    var body: some View {
        Toggle("Open at login", isOn: Binding(get: { isOn }, set: {
            app.settings.launchesAtLogin = $0
            isOn = app.settings.launchesAtLogin
        }))
        .onAppear { isOn = app.settings.launchesAtLogin }
    }
}
