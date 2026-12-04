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
                VibeKeySettings(model: model, input: input)
            case .d100h:
                D100HSettings(input: input)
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

/// The VibeKey page: device settings, then its mappings.
struct VibeKeySettings: View {
    let model: AppModel
    let input: InputController

    var body: some View {
        Form {
            AccessibilityNotice(input: input)
            VibeKeyDeviceSection(model: model)
            MappingSections(input: input, device: .vibeKey)
        }
        .formStyle(.grouped)
        .navigationTitle("VibeKey")
    }
}

/// The D100H page: its mappings (spec 0008).
struct D100HSettings: View {
    let input: InputController

    var body: some View {
        Form {
            AccessibilityNotice(input: input)
            MappingSections(input: input, device: .d100h)
        }
        .formStyle(.grouped)
        .navigationTitle("D100H")
    }
}

/// Shown while something is mapped but Accessibility is missing.
private struct AccessibilityNotice: View {
    let input: InputController

    var body: some View {
        if input.needsAccessibility {
            Section {
                PermissionNotice(
                    title: "Accessibility access is needed to send shortcuts. Until then your devices keep their factory behavior."
                ) {
                    input.requestAccessibility()
                    SystemSettings.openAccessibility()
                }
            }
        }
    }
}

/// A device's profile picker and its triggers.
private struct MappingSections: View {
    let input: InputController
    let device: MappedDevice
    @State private var profile: ProfileSelection = .global
    @State private var recording: Trigger?
    @State private var pickingFunction: Trigger?

    var body: some View {
        let mappings = input.mappings(for: device)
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
                    input.update(device, MappingEditor.addingApp(mappings, bundleID: bundleID, name: name))
                    profile = .app(bundleID: bundleID)
                }
                Button {
                    if case let .app(bundleID) = profile {
                        profile = .global
                        input.update(device, MappingEditor.removingApp(mappings, bundleID: bundleID))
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
            ForEach(Trigger.all(for: device), id: \.self) { trigger in
                TriggerRow(
                    input: input,
                    device: device,
                    profile: profile,
                    trigger: trigger,
                    recording: $recording,
                    pickingFunction: $pickingFunction
                )
            }
        }
        .onChange(of: profile) {
            recording = nil
            pickingFunction = nil
        }
    }
}

/// One trigger: behavior menu, plus a shortcut recorder for Shortcut or a
/// function menu for Function.
private struct TriggerRow: View {
    let input: InputController
    let device: MappedDevice
    let profile: ProfileSelection
    let trigger: Trigger
    @Binding var recording: Trigger?
    @Binding var pickingFunction: Trigger?

    var body: some View {
        let mappings = input.mappings(for: device)
        let isRecording = recording == trigger
        let isPicking = pickingFunction == trigger
        let choice = isRecording ? .shortcut : isPicking ? .function : MappingEditor.choice(mappings, profile, trigger)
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
                                input.update(device, MappingEditor.setting(mappings, profile, trigger, to: .shortcut(shortcut)))
                            }
                        }
                    )
                }
                if choice == .function {
                    FunctionMenu(function: MappingEditor.function(mappings, profile, trigger)) { function in
                        pickingFunction = nil
                        input.update(device, MappingEditor.setting(mappings, profile, trigger, to: .function(function)))
                    }
                }
                Picker(trigger.title, selection: Binding(
                    get: { choice },
                    set: { newChoice in
                        if isRecording {
                            recording = nil
                        }
                        if isPicking {
                            pickingFunction = nil
                        }
                        switch newChoice {
                        case .shortcut where MappingEditor.shortcut(mappings, profile, trigger) == nil:
                            recording = trigger
                        case .function where MappingEditor.function(mappings, profile, trigger) == nil:
                            pickingFunction = trigger
                        default:
                            input.update(device, MappingEditor.choosing(mappings, profile, trigger, newChoice))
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

/// The function catalog, grouped by category (spec 0005).
private struct FunctionMenu: View {
    let function: SystemFunction?
    let pick: (SystemFunction) -> Void

    var body: some View {
        Menu(function?.title ?? "Choose…") {
            ForEach(SystemFunction.catalog, id: \.category) { group in
                Section(group.category.rawValue) {
                    ForEach(group.functions, id: \.self) { function in
                        Button(function.title) { pick(function) }
                    }
                }
            }
        }
        .fixedSize()
    }
}

/// Click, then press a key with modifiers. Escape alone cancels. The keystroke
/// is taken before any app sees it, so it doesn't trigger anything.
private struct ShortcutRecorder: View {
    let shortcut: Shortcut?
    let isRecording: Bool
    let start: () -> Void
    let finish: (Shortcut?) -> Void
    @State private var monitor: Any?
    @State private var capture = KeyCapture()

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
        // System-wide first, so the shortcut being recorded doesn't fire in its app.
        if capture.start(finish) {
            return
        }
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
        capture.cancel()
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
