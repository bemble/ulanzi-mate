import AppKit
import SwiftUI
import UlanziActions
import UlanziDevices

/// The Settings window: devices seen before in a sidebar, one page each (spec 0004).
struct SettingsView: View {
    static let windowID = "settings"

    let model: AppModel
    let input: InputController
    @State private var selection: DeviceModel?

    var body: some View {
        let devices = DeviceModel.allCases.filter(model.knownModels.contains)
        NavigationSplitView {
            List(devices, selection: $selection) { device in
                Label(device.displayName, systemImage: device == .vibeKey ? "keyboard" : "dial.medium")
                    .tag(device)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
        } detail: {
            switch selection {
            case .vibeKey:
                VibeKeySettings(input: input)
            case .d100h:
                ContentUnavailableView(
                    "Coming soon",
                    systemImage: "dial.medium",
                    description: Text("D100H controls will be customizable here.")
                )
            case nil:
                ContentUnavailableView(
                    devices.isEmpty ? "No device yet" : "Select a device",
                    systemImage: "keyboard",
                    description: Text(devices.isEmpty ? "Connect a VibeKey or D100H once to set it up." : "")
                )
            }
        }
        .frame(minWidth: 680, minHeight: 520)
        .onAppear {
            if selection == nil {
                selection = devices.first
            }
        }
    }
}

/// The VibeKey page: profile picker and the ten triggers.
struct VibeKeySettings: View {
    let input: InputController
    @State private var profile: ProfileSelection = .global
    @State private var recording: Trigger?

    var body: some View {
        let mappings = input.vibeKeyMappings
        Form {
            if input.needsAccessibility {
                Section {
                    PermissionNotice(
                        title: "Accessibility access is needed to send shortcuts. Until then the VibeKey keeps its factory behavior."
                    ) {
                        input.requestAccessibility()
                        SystemSettings.openAccessibility()
                    }
                }
            }
            Section {
                HStack {
                    Picker("Profile", selection: $profile) {
                        Text("All applications").tag(ProfileSelection.global)
                        if !mappings.apps.isEmpty {
                            Divider()
                        }
                        ForEach(MappingEditor.apps(mappings), id: \.bundleID) { app in
                            Text(app.name).tag(ProfileSelection.app(bundleID: app.bundleID))
                        }
                    }
                    AddAppMenu { bundleID, name in
                        input.updateVibeKey(MappingEditor.addingApp(mappings, bundleID: bundleID, name: name))
                        profile = .app(bundleID: bundleID)
                    }
                    Button {
                        if case let .app(bundleID) = profile {
                            profile = .global
                            input.updateVibeKey(MappingEditor.removingApp(mappings, bundleID: bundleID))
                        }
                    } label: {
                        Image(systemName: "minus")
                    }
                    .disabled(profile == .global)
                    .help("Remove this app's mapping")
                }
            } footer: {
                Text(profile == .global
                    ? "Applies in every app, unless an app mapping changes it."
                    : "Applies while this app is in front. “Use global” follows All applications.")
                    .foregroundStyle(.secondary)
            }
            Section("Controls") {
                ForEach(Trigger.allCases, id: \.self) { trigger in
                    TriggerRow(input: input, profile: profile, trigger: trigger, recording: $recording)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("VibeKey")
        .onChange(of: profile) { recording = nil }
    }
}

/// One trigger: behavior menu, plus a shortcut recorder for Shortcut.
private struct TriggerRow: View {
    let input: InputController
    let profile: ProfileSelection
    let trigger: Trigger
    @Binding var recording: Trigger?

    var body: some View {
        let mappings = input.vibeKeyMappings
        let isRecording = recording == trigger
        let choice = isRecording ? .shortcut : MappingEditor.choice(mappings, profile, trigger)
        LabeledContent(trigger.title) {
            HStack {
                if choice == .useGlobal {
                    Text(MappingEditor.globalSummary(mappings, trigger))
                        .foregroundStyle(.secondary)
                } else if choice == .factory {
                    Text(MappingEditor.factorySummary(trigger))
                        .foregroundStyle(.secondary)
                }
                if choice == .shortcut {
                    ShortcutRecorder(
                        shortcut: MappingEditor.shortcut(mappings, profile, trigger),
                        isRecording: isRecording,
                        start: { recording = trigger },
                        finish: { shortcut in
                            recording = nil
                            if let shortcut {
                                input.updateVibeKey(MappingEditor.setting(mappings, profile, trigger, to: .shortcut(shortcut)))
                            }
                        }
                    )
                }
                Picker(trigger.title, selection: Binding(
                    get: { choice },
                    set: { newChoice in
                        if newChoice == .shortcut {
                            if MappingEditor.shortcut(mappings, profile, trigger) == nil {
                                recording = trigger
                            }
                        } else {
                            if isRecording {
                                recording = nil
                            }
                            input.updateVibeKey(MappingEditor.choosing(mappings, profile, trigger, newChoice))
                        }
                    }
                )) {
                    ForEach(MappingEditor.choices(for: profile), id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
        }
    }
}

/// Click, then press a key with modifiers. Escape alone cancels.
private struct ShortcutRecorder: View {
    let shortcut: Shortcut?
    let isRecording: Bool
    let start: () -> Void
    let finish: (Shortcut?) -> Void
    @State private var monitor: Any?

    var body: some View {
        Button(action: start) {
            Text(isRecording ? "Press a shortcut…" : shortcut.map(KeyNames.display) ?? "Record…")
                .monospaced(!isRecording && shortcut != nil)
                .frame(minWidth: 110)
        }
        .onChange(of: isRecording, initial: true) { _, recording in
            recording ? install() : remove()
        }
        .onDisappear(perform: remove)
    }

    private func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if event.keyCode == 53, modifiers.isEmpty { // Escape
                finish(nil)
            } else {
                finish(KeyNames.shortcut(from: event))
            }
            return nil // swallow the key
        }
    }

    private func remove() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
    }
}

/// "+": pick a running app, or any app from disk.
private struct AddAppMenu: View {
    let add: (_ bundleID: String, _ name: String) -> Void

    var body: some View {
        Menu {
            ForEach(runningApps, id: \.bundleID) { app in
                Button(app.name) { add(app.bundleID, app.name) }
            }
            if !runningApps.isEmpty {
                Divider()
            }
            Button("Choose…", action: choose)
        } label: {
            Image(systemName: "plus")
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Add an app mapping")
    }

    private var runningApps: [(bundleID: String, name: String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in app.bundleIdentifier.map { ($0, app.localizedName ?? $0) } }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let bundleID = Bundle(url: url)?.bundleIdentifier else { return }
        add(bundleID, FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
    }
}
