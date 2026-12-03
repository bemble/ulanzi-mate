import IOKit.hid

/// The macOS Input Monitoring permission, needed to read HID devices.
public enum InputMonitoringStatus: Equatable, Sendable {
    case granted
    case denied
    /// The user hasn't been asked yet.
    case undetermined
}

/// Reads and requests the Input Monitoring permission.
public protocol InputMonitoringPermission: Sendable {
    var status: InputMonitoringStatus { get }
    /// Shows the macOS prompt if the user hasn't been asked yet.
    /// Returns `true` if access is granted.
    @discardableResult func request() -> Bool
}

/// ``InputMonitoringPermission`` backed by `IOHIDCheckAccess` / `IOHIDRequestAccess`.
public struct SystemInputMonitoringPermission: InputMonitoringPermission {
    public init() {}

    public var status: InputMonitoringStatus {
        switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
        case kIOHIDAccessTypeGranted: .granted
        case kIOHIDAccessTypeDenied: .denied
        default: .undetermined
        }
    }

    @discardableResult
    public func request() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }
}
