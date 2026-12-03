import Testing
import UlanziDevices
@testable import UlanziMate
import UlanziProtocol

struct DeviceSettingsEditorTests {
    @Test(arguments: [
        (45, "45 s"), (60, "1 min"), (300, "5 min"), (3600, "1 h"), (5400, "1 h 30 min"), (28800, "8 h"), (0, "0 s"), (
            3661,
            "1 h 1 min 1 s"
        )
    ] as [(UInt32, String)])
    func labels(seconds: UInt32, label: String) {
        #expect(DeviceSettingsEditor.label(seconds: seconds) == label)
    }

    @Test func currentValueIsAddedInOrderWhenNotAChoice() {
        #expect(DeviceSettingsEditor.choices([60, 300, 600], current: 450) == [60, 300, 450, 600])
        #expect(DeviceSettingsEditor.choices([60, 300], current: 300) == [60, 300])
        #expect(DeviceSettingsEditor.choices([60, 300], current: nil) == [60, 300])
    }

    @Test func noNeverChoiceAndAtMostEightHours() {
        #expect(!DeviceSettingsEditor.turnOffChoices.contains(0))
        #expect(DeviceSettingsEditor.turnOffChoices.max() == 28800)
        #expect(!DeviceSettingsEditor.standbyChoices.contains(0))
    }

    @Test func editableOnlyWhileOnAndAwake() {
        var status = VibeKeyStatus()
        #expect(!DeviceSettingsEditor.isEditable(nil))
        #expect(!DeviceSettingsEditor.isEditable(status), "unknown power")
        status.power = .on
        #expect(DeviceSettingsEditor.isEditable(status))
        #expect(DeviceSettingsEditor.unavailableReason(status) == nil)
        status.isStale = true
        #expect(!DeviceSettingsEditor.isEditable(status))
        #expect(DeviceSettingsEditor.unavailableReason(status)?.contains("asleep") == true)
        status.isStale = false
        status.power = .off
        #expect(DeviceSettingsEditor.unavailableReason(status) == "Turn on the VibeKey to change these settings.")
        #expect(DeviceSettingsEditor.unavailableReason(nil)?.contains("receiver") == true)
    }

    @Test func mergingKeepsValuesTheStatusDoesntHave() {
        let stored = VibeKeyDeviceSettings(standbySeconds: 60, turnOffSeconds: 600, ledMode: .off)
        var status = VibeKeyStatus()
        #expect(stored.merging(status) == stored)
        status.standbyTimeoutSeconds = 1800
        status.ledMode = .on
        #expect(stored.merging(status) == VibeKeyDeviceSettings(standbySeconds: 1800, turnOffSeconds: 600, ledMode: .on))
    }

    @Test func automaticOnlyShowsWhenCurrent() {
        #expect(DeviceSettingsEditor.ledChoices(current: nil) == [.on, .off])
        #expect(DeviceSettingsEditor.ledChoices(current: .off) == [.on, .off])
        #expect(DeviceSettingsEditor.ledChoices(current: .auto) == [.on, .off, .auto])
    }

    @Test func factoryValues() {
        #expect(DeviceSettingsEditor.factory == [.standbyTimeout(seconds: 300), .sleepTimeout(seconds: 3600), .ledMode(.auto)])
    }
}
