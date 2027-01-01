import SwiftUI

extension ChargeMode {
    var glyph: String? {
        switch self {
        case .disabled, .onBattery, .charging: return nil
        case .holding: return "pause.fill"
        case .sailing: return "sailboat.fill"
        case .discharging: return "arrow.down"
        case .heatPaused: return "thermometer.high"
        case .topUp: return "arrow.up.to.line"
        case .calibrating: return "arrow.triangle.2.circlepath"
        }
    }

    var tint: Color {
        switch self {
        case .disabled, .onBattery: return .secondary
        case .charging, .topUp: return .green
        case .holding, .sailing: return .blue
        case .discharging: return .orange
        case .heatPaused: return .red
        case .calibrating: return .purple
        }
    }
}

struct StatusText {
    let title: String
    let detail: String
    let tint: Color
}

extension DaemonStatus {
    var headline: String { statusText.title }

    var statusText: StatusText {
        let percent = battery.percent
        let target = decision.target
        let limit = settings.limit
        let tint = decision.mode.tint
        switch decision.mode {
        case .disabled:
            return StatusText(
                title: "Battery protection is off",
                detail: "Your Mac charges to 100% as usual. Turn the switch on to stop charging at your limit.",
                tint: tint
            )
        case .onBattery:
            let left = battery.minutesToEmpty.map { "About \(Format.minutes($0)) left. " } ?? ""
            return StatusText(
                title: "Running on battery",
                detail: "\(left)When you plug in, charging will stop at \(limit)%.",
                tint: tint
            )
        case .charging:
            return StatusText(
                title: "Charging to \(target)%",
                detail: "Charging stops at \(target)% so the battery lasts longer. Your Mac keeps running from the charger after that.",
                tint: tint
            )
        case .holding where percent > target:
            return StatusText(
                title: "Not charging — above your limit",
                detail: "The battery is at \(percent)%, above your \(target)% limit, so it won't charge. It comes down as you use the Mac unplugged, or turn on “Drain to limit”.",
                tint: tint
            )
        case .holding:
            return StatusText(
                title: "Resting at \(percent)%",
                detail: "Your Mac runs straight from the charger while the battery rests at your limit. This is what keeps it healthy.",
                tint: tint
            )
        case .sailing:
            return StatusText(
                title: "Resting — charges again at \(target - settings.sailingRange)%",
                detail: "The battery may drift down a little before it charges again. Fewer tiny top-ups means less wear.",
                tint: tint
            )
        case .discharging:
            return StatusText(
                title: "Draining to \(target)%",
                detail: "The charger is paused, so your Mac uses its battery until it is down to \(target)%. Then the charger takes over again.",
                tint: tint
            )
        case .heatPaused:
            return StatusText(
                title: "Cooling down",
                detail: "Charging is paused because the battery is \(Format.temperature(battery.temperature)). It resumes once it cools to \(Int(settings.maxTemperature - Engine.heatHysteresis)) °C.",
                tint: tint
            )
        case .topUp:
            if percent >= 100 {
                return StatusText(
                    title: "Fully charged",
                    detail: "The battery stays at 100% until you unplug. After that, your \(limit)% limit comes back.",
                    tint: tint
                )
            }
            return StatusText(
                title: "Charging to 100% once",
                detail: "For a day away from a charger. After you unplug, your \(limit)% limit comes back.",
                tint: tint
            )
        case .calibrating:
            return calibrationText(tint: tint)
        }
    }

    private func calibrationText(tint: Color) -> StatusText {
        guard let phase = state.calibration else {
            return StatusText(title: "Recalibrating", detail: "", tint: tint)
        }
        let title = "Recalibrating · step \(phase.step) of 4"
        let detail: String
        switch phase {
        case .dischargeToLow:
            detail = "Using the battery down to \(settings.calibrationLow)% while plugged in. Keep the charger connected."
        case .chargeToFull:
            detail = "Charging all the way to 100%."
        case .holdFull:
            let started = state.calibrationPhaseStarted ?? Date()
            let left = max(0, settings.calibrationHoldMinutes - Int(Date().timeIntervalSince(started) / 60))
            detail = "Resting at 100% for \(Format.minutes(left)) more."
        case .dischargeToLimit:
            detail = "Using the battery down to your \(settings.limit)% limit. Then calibration is done."
        }
        return StatusText(title: title, detail: detail, tint: tint)
    }
}

enum Advice {
    static func limit(_ value: Int) -> String {
        switch value {
        case ..<56: return "Longest battery life. Best for a Mac that is almost always plugged in."
        case ..<71: return "Great for a Mac that mostly sits on a desk."
        case ..<86: return "A good everyday balance between battery life and how long a charge lasts."
        case ..<100: return "More time away from the charger, with a little more wear."
        default: return "Charges fully, as if Even Keel were off. Handy before a long day away from power."
        }
    }

    static func health(_ percent: Double?) -> String {
        guard let percent else { return "Unknown" }
        switch percent {
        case 95...: return "Excellent"
        case 85..<95: return "Good"
        case 80..<85: return "Fair"
        default: return "Worn — Apple suggests service"
        }
    }

    static func temperature(_ celsius: Double) -> String {
        switch celsius {
        case ..<35: return "Normal"
        case ..<40: return "Warm"
        default: return "Hot"
        }
    }
}

enum Format {
    static func temperature(_ celsius: Double) -> String {
        String(format: "%.0f °C", celsius)
    }

    static func watts(_ value: Double) -> String {
        String(format: "%.1f W", value)
    }

    static func minutes(_ value: Int) -> String {
        if value >= 60 {
            let minutes = value % 60
            return minutes == 0 ? "\(value / 60) h" : "\(value / 60) h \(minutes) min"
        }
        return "\(value) min"
    }

    static func weekdays(_ days: Set<Int>) -> String {
        if days.isEmpty { return "Never (pick a day)" }
        if days.count == 7 { return "Every day" }
        if days == [2, 3, 4, 5, 6] { return "Weekdays" }
        if days == [1, 7] { return "Weekends" }
        let symbols = Calendar.current.shortWeekdaySymbols
        return days.sorted().map { symbols[$0 - 1] }.joined(separator: ", ")
    }

    static func batteryPower(_ battery: BatterySnapshot) -> String {
        let power = battery.batteryWatts
        if abs(power) < 0.05 { return "idle" }
        return power > 0 ? "charging at \(watts(power))" : "in use, \(watts(abs(power)))"
    }
}
