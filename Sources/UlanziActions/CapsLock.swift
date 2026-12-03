import IOKit
import IOKit.hidsystem
import os

private let logger = Logger(subsystem: "app.ulanzimate", category: "functions")

/// The system Caps Lock state, as the Caps Lock key toggles it.
enum CapsLock {
    /// Flips Caps Lock on or off; macOS then reports the change (and lights
    /// the key) as if it had been pressed.
    static func toggle() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var connect: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS else {
            logger.error("Caps Lock: can't open the HID system")
            return
        }
        defer { IOServiceClose(connect) }
        var isOn = false
        IOHIDGetModifierLockState(connect, Int32(kIOHIDCapsLockState), &isOn)
        let result = IOHIDSetModifierLockState(connect, Int32(kIOHIDCapsLockState), !isOn)
        logger.notice("Caps Lock \(isOn ? "off" : "on", privacy: .public) (result \(result))")
    }
}
