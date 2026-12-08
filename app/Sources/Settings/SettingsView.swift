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
                LabeledContent("Hold to talk") { HoldKeyPicker(app: app) }
                if settings.holdKey == nil || app.control != .full { KeyboardShortcuts.Recorder("Key combination", name: .dictate) }
            }
            Section("Recording") {
                Picker("Microphone", selection: $settings.microphoneID) {
                    Text("Automatic").tag(String?.none)
                    ForEach(microphones) { Text($0.name).tag(String?.some($0.id)) }
                    if let id = settings.microphoneID, !microphones.contains(where: { $0.id == id }) { Text("Not connected").tag(String?.some(id)) }
                }
                Picker("Longest dictation", selection: $settings.maxMinutes) {
                    ForEach([2.0, 5, 10, 20], id: \.self) { Text("\(Int($0)) minutes").tag($0) }
                }
            }
            Section {
                Toggle("Keep a history", isOn: $settings.keepsHistory)
            } footer: {
                Text("The last \(History.maxItems) dictations of the past week, stored only on this Mac.")
            }
            if !ClipboardSwap.canRead(.general) {
                Section("Clipboard") {
                    Text("macOS doesn't let LocalFlow read the clipboard without asking, so what you copied before a dictation is lost. Allow it under Privacy & Security → Paste from Other Apps.")
                        .font(.callout)
                    Button("Open Settings") { Permissions.openSettings("Privacy_Pasteboard") }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in microphones = Microphone.devices }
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
            Image(systemName: "waveform").font(.system(size: 40)).foregroundStyle(.tint)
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
