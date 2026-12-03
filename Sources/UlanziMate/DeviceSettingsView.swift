import SwiftUI
import UlanziDevices
import UlanziProtocol

/// The Device section of the VibeKey page: settings stored in the VibeKey
/// itself (spec 0007). Each change is sent at once and confirmed by the device.
struct VibeKeyDeviceSection: View {
    let model: AppModel
    @State private var pending: VibeKeySetting?
    @State private var isRestoring = false
    @State private var confirmingRestore = false
    @State private var error: String?

    var body: some View {
        let settings = model.vibeKeyDeviceSettings
        let isEditable = DeviceSettingsEditor.isEditable(model.vibeKeyStatus) && pending == nil && !isRestoring
        Section {
            Picker("Standby after", selection: timeout(settings.standbySeconds, VibeKeySetting.standbyTimeout)) {
                ForEach(DeviceSettingsEditor.choices(DeviceSettingsEditor.standbyChoices, current: settings.standbySeconds), id: \.self) {
                    Text(DeviceSettingsEditor.label(seconds: $0)).tag(Optional($0))
                }
            }
            Picker("Turn off after", selection: timeout(settings.turnOffSeconds, VibeKeySetting.sleepTimeout)) {
                ForEach(DeviceSettingsEditor.choices(DeviceSettingsEditor.turnOffChoices, current: settings.turnOffSeconds), id: \.self) {
                    Text(DeviceSettingsEditor.label(seconds: $0)).tag(Optional($0))
                }
            }
            Picker("LED ring", selection: Binding(
                get: { settings.ledMode },
                set: { mode in mode.map { change(.ledMode($0)) } }
            )) {
                ForEach(DeviceSettingsEditor.ledChoices, id: \.self) {
                    Text(DeviceSettingsEditor.label($0)).tag(Optional($0))
                }
            }
            HStack {
                if pending != nil || isRestoring {
                    ProgressView().controlSize(.small)
                    Text("Waiting for the VibeKey…").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Restore Factory Settings…") { confirmingRestore = true }
            }
        } header: {
            Text("Device")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let error {
                    Text(error).foregroundStyle(.red)
                } else if let reason = DeviceSettingsEditor.unavailableReason(model.vibeKeyStatus) {
                    Text(reason).foregroundStyle(.secondary)
                }
                Text("""
                Standby turns the LED ring off; any key wakes the VibeKey, without sending that key. \
                Turn off powers the VibeKey off: hold its power button to turn it on again. \
                Automatic keeps the LED ring dark at rest.
                """)
                .foregroundStyle(.secondary)
            }
        }
        .disabled(!isEditable)
        .confirmationDialog(
            "Restore the VibeKey's factory settings?",
            isPresented: $confirmingRestore
        ) {
            Button("Restore") { restore() }
        } message: {
            Text("Standby after 5 min, turn off after 1 h, LED ring automatic.")
        }
    }

    private func timeout(_ current: UInt32?, _ make: @escaping (UInt32) -> VibeKeySetting) -> Binding<UInt32?> {
        Binding(
            get: { current },
            set: { seconds in
                if let seconds, seconds != current {
                    change(make(seconds))
                }
            }
        )
    }

    private func change(_ setting: VibeKeySetting) {
        guard pending == nil else { return }
        pending = setting
        error = nil
        Task {
            do throws(VibeKeySettingError) {
                try await model.changeVibeKeySetting(setting)
            } catch {
                self.error = DeviceSettingsEditor.message(for: error)
            }
            pending = nil
        }
    }

    private func restore() {
        isRestoring = true
        error = nil
        Task {
            do throws(VibeKeySettingError) {
                try await model.restoreVibeKeyFactorySettings()
            } catch {
                self.error = DeviceSettingsEditor.message(for: error)
            }
            isRestoring = false
        }
    }
}
