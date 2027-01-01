import Foundation
import IOKit

enum BatteryReader {
    static func read() -> BatterySnapshot? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }

        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let props = unmanaged?.takeRetainedValue() as? [String: Any] else { return nil }

        var b = BatterySnapshot()
        let current = number(props, "CurrentCapacity") ?? 0
        let maxCapacity = number(props, "MaxCapacity") ?? 100
        let percent = maxCapacity > 0 ? Int((Double(current) * 100 / Double(maxCapacity)).rounded()) : current
        b.percent = percent.clamped(to: 0...100)
        b.pluggedIn = props["ExternalConnected"] as? Bool ?? false
        b.isCharging = props["IsCharging"] as? Bool ?? false
        b.fullyCharged = props["FullyCharged"] as? Bool ?? false
        b.temperature = Double(number(props, "Temperature") ?? 0) / 100
        b.cycleCount = number(props, "CycleCount") ?? 0
        b.designCapacity = number(props, "DesignCapacity") ?? 0
        b.maxCapacity = number(props, "AppleRawMaxCapacity") ?? (maxCapacity > 100 ? maxCapacity : 0)
        b.voltage = Double(number(props, "Voltage") ?? 0) / 1000
        b.amperage = number(props, "Amperage") ?? 0
        if let adapter = props["AdapterDetails"] as? [String: Any] {
            b.adapterWatts = number(adapter, "Watts")
            b.adapterName = (adapter["Name"] as? String)?.trimmingCharacters(in: .whitespaces)
        }
        b.minutesToEmpty = minutes(number(props, "AvgTimeToEmpty"))
        b.minutesToFull = minutes(number(props, "AvgTimeToFull"))
        b.lidClosed = lidClosed()
        return b
    }

    static func lidClosed() -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != IO_OBJECT_NULL else { return false }
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
        return value as? Bool ?? false
    }

    private static func number(_ dict: [String: Any], _ key: String) -> Int? {
        (dict[key] as? NSNumber).map { Int(truncatingIfNeeded: $0.int64Value) }
    }

    private static func minutes(_ value: Int?) -> Int? {
        guard let value, value > 0, value < 65535 else { return nil }
        return value
    }
}
