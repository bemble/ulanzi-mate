import Foundation
import IOKit

/// The HID event services macOS creates for a device: the senders of the
/// events it produces (ADR 0003). Their registry IDs change on reconnect.
public enum HIDEventServices {
    public static func registryIDs(vendorID: UInt16, productID: UInt16) -> Set<UInt64> {
        guard let matching = IOServiceMatching("IOHIDEventService") as NSMutableDictionary? else { return [] }
        matching["VendorID"] = Int(vendorID)
        matching["ProductID"] = Int(productID)
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var ids: Set<UInt64> = []
        var service = IOIteratorNext(iterator)
        while service != 0 {
            var id: UInt64 = 0
            if IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS {
                ids.insert(id)
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return ids
    }
}
