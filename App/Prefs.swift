import Foundation

enum PrefKey {
    static let menuBarStyle = "menuBarStyle"
    static let menuBarIcon = "menuBarIcon"
    static let menuBarStateGlyph = "menuBarStateGlyph"
    static let popoverHealth = "popoverHealth"
    static let popoverTemperature = "popoverTemperature"
    static let popoverPower = "popoverPower"
    static let popoverPresets = "popoverPresets"
    static let popoverActions = "popoverActions"
    static let popoverSchedule = "popoverSchedule"
}

enum MenuBarStyle: String, CaseIterable, Identifiable {
    case iconAndPercent
    case iconOnly
    case percentOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iconAndPercent: return "Icon and percentage"
        case .iconOnly: return "Icon only"
        case .percentOnly: return "Percentage only"
        }
    }

    var showsIcon: Bool { self != .percentOnly }
    var showsPercent: Bool { self != .iconOnly }
}

enum MenuBarIcon: String, CaseIterable, Identifiable {
    case battery
    case bolt
    case leaf
    case plug
    case gauge

    var id: String { rawValue }

    var title: String {
        switch self {
        case .battery: return "Battery level"
        case .bolt: return "Bolt"
        case .leaf: return "Leaf"
        case .plug: return "Plug"
        case .gauge: return "Gauge"
        }
    }

    func symbol(percent: Int, charging: Bool) -> String {
        switch self {
        case .battery:
            if charging { return "battery.100percent.bolt" }
            switch percent {
            case ..<13: return "battery.0percent"
            case ..<38: return "battery.25percent"
            case ..<63: return "battery.50percent"
            case ..<88: return "battery.75percent"
            default: return "battery.100percent"
            }
        case .bolt: return charging ? "bolt.fill" : "bolt"
        case .leaf: return "leaf.fill"
        case .plug: return "powerplug.fill"
        case .gauge: return "gauge.with.dots.needle.67percent"
        }
    }
}
