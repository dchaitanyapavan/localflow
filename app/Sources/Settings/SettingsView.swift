import KeyboardShortcuts
import LocalFlowCore
import LocalFlowSpeech
import SwiftUI

struct SettingsView: View {
    let app: AppDelegate
    @State private var microphones = Microphone.devices

    var body: some View {
        @Bindable var settings = app.settings
        Form {
            Section("Shortcut") {
                LabeledContent("Talk") { HoldKeyPicker(app: app) }
                Picker("A short tap", selection: $settings.style) {
                    Text("Tap twice for hands-free").tag(SessionMachine.Style.holdOrDoubleTap)
                    Text("Tap once for hands-free").tag(SessionMachine.Style.tapToToggle)
                    Text("Does nothing").tag(SessionMachine.Style.holdOnly)
                }
                if settings.holdKey == nil || app.control != .full { KeyboardShortcuts.Recorder("Key combination", name: .dictate) }
                KeyboardShortcuts.Recorder("Paste last dictation", name: .pasteLast)
            }
            Section {
                Toggle("Show words while you talk", isOn: $settings.liveText)
                Toggle("Clean up the text", isOn: $settings.cleanup)
                Toggle("Play sounds", isOn: $settings.sounds)
                Picker("Microphone", selection: $settings.microphoneID) {
                    Text("Automatic").tag(String?.none)
                    ForEach(microphones) { Text($0.name).tag(String?.some($0.id)) }
                    if let id = settings.microphoneID, !microphones.contains(where: { $0.id == id }) { Text("Not connected").tag(String?.some(id)) }
                }
                Picker("Longest dictation", selection: $settings.maxMinutes) {
                    ForEach([2.0, 5, 10, 20], id: \.self) { Text("\(Int($0)) minutes").tag($0) }
                }
            } header: {
                Text("Dictation")
            } footer: {
                Text(settings.cleanup ? "Removes fillers, applies your corrections and fixes formatting." : "Pastes exactly what was heard.")
            }
            ModelSection(app: app)
            Section {
                Toggle("Keep a history", isOn: $settings.keepsHistory)
                LoginToggle(app: app)
            } header: {
                Text("General")
            } footer: {
                Text("The history keeps the last \(History.maxItems) dictations of the past week, only on this Mac.")
            }
            Section {
                Toggle("Copy instead of pasting", isOn: $settings.alwaysCopy)
                Toggle("Find the cursor in Electron apps", isOn: $settings.helpsElectron)
                if !ClipboardSwap.canRead(.general) {
                    LabeledContent("Clipboard") {
                        Button("Open Settings") { Permissions.openSettings("Privacy_Pasteboard") }
                    }
                }
                LabeledContent("Dictations", value: "\(settings.dictations)")
                LabeledContent("Partly left as heard", value: "\(settings.fallbacks)")
            } header: {
                Text("Advanced")
            } footer: {
                Text(ClipboardSwap.canRead(.general)
                    ? "Electron apps such as Slack can get slightly slower when asked about their text fields."
                    : "macOS doesn't let LocalFlow read the clipboard without asking, so what you copied before a dictation is lost. Allow it under Privacy & Security → Paste from Other Apps.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 640)
        .onChange(of: settings.engine) { app.models.start() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            microphones = Microphone.devices
            app.models.measure()
        }
    }
}

/// The speech engine, memory use and the model files on disk.
private struct ModelSection: View {
    let app: AppDelegate

    var body: some View {
        @Bindable var settings = app.settings
        Section {
            Picker("Speech engine", selection: $settings.engine) {
                ForEach(SpeechEngine.allCases) { Text($0.name).tag($0) }
            }
            switch app.models.state {
            case .missing:
                LabeledContent("Needs \(app.models.size.formatted(.byteCount(style: .file)))") { Button("Download") { app.models.download() } }
            case .downloading(let bytes):
                LabeledContent("Downloading") {
                    ProgressView(value: Double(bytes), total: Double(app.models.size)).frame(width: 140)
                    Button("Pause") { app.models.pause() }
                }
            case .failed(let message):
                LabeledContent(message) { Button("Try Again") { app.models.download() } }
            case .loading, .ready, .unloaded: EmptyView()
            }
            Picker("Free memory when idle", selection: $settings.freeMemoryAfter) {
                Text("Never").tag(0.0)
                Text("After 15 minutes").tag(15.0)
                Text("After 1 hour").tag(60.0)
            }
            ForEach(ModelSpec.bundled, id: \.name) { spec in
                let bytes = app.models.usage[spec.name] ?? 0
                if bytes > 0 {
                    LabeledContent(spec.name) {
                        Text(bytes.formatted(.byteCount(style: .file))).foregroundStyle(.secondary)
                        Button("Move to Trash", systemImage: "trash") { app.models.remove(spec.name) }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                }
            }
        } header: {
            Text("Models")
        } footer: {
            Text(app.settings.engine == .whisper
                ? "Whisper makes fewer mistakes with corrections, but you wait 2–3 seconds after letting go."
                : "Nemotron streams as you talk, so text appears about half a second after you let go.")
        }
        .onChange(of: settings.freeMemoryAfter) { app.models.touch() }
    }
}

struct HistoryView: View {
    let app: AppDelegate
    @State private var search = ""
    @State private var showsRaw = false
    @State private var confirmsClear = false

    private var items: [HistoryItem] {
        app.history.items.filter { search.isEmpty || $0.text.localizedStandardContains(search) || $0.raw.localizedStandardContains(search) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Search", text: $search).textFieldStyle(.roundedBorder)
                Toggle("As heard", isOn: $showsRaw)
                Button("Clear…") { confirmsClear = true }.disabled(app.history.items.isEmpty)
            }
            .padding(12)
            Divider()
            if items.isEmpty {
                ContentUnavailableView(search.isEmpty ? "No dictations yet" : "Nothing found", systemImage: "waveform")
            } else {
                List(items) { item in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(showsRaw ? item.raw : item.text).textSelection(.enabled)
                            Text(item.date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Copy", systemImage: "doc.on.doc") { ClipboardSwap.copy(showsRaw ? item.raw : item.text) }
                        Button("Delete", systemImage: "trash") { app.history.remove(item) }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .padding(.vertical, 4)
                }
            }
        }
        .frame(minWidth: 480, minHeight: 360)
        .confirmationDialog("Delete the whole history?", isPresented: $confirmsClear) {
            Button("Delete", role: .destructive) { app.history.clear() }
        } message: {
            Text("This can't be undone.")
        }
    }
}

struct AboutView: View {
    private func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "–" }

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text("LocalFlow").font(.title2.bold())
            Text("Build \(info("LFCommit")), \(info("LFBuildDate"))").font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            Text("Local dictation with a cleanup model fine-tuned on a laptop. Apache License 2.0.").multilineTextAlignment(.center)
            VStack(spacing: 4) {
                Link("Speech: NVIDIA Nemotron, Core ML by FluidInference", destination: URL(string: "https://huggingface.co/FluidInference/nemotron-speech-streaming-en-0.6b-coreml")!)
                Link("Cleanup: fine-tuned from Qwen3 0.6B", destination: URL(string: "https://huggingface.co/Qwen/Qwen3-0.6B")!)
            }
            .font(.callout)
        }
        .padding(28)
        .frame(width: 400)
    }
}
