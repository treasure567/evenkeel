import AppIntents

struct EvenKeelIntentError: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

@discardableResult
private func helper<T>(_ body: () throws -> T) throws -> T {
    do {
        return try body()
    } catch {
        throw EvenKeelIntentError(message: error.localizedDescription)
    }
}

struct SetChargeLimitIntent: AppIntent {
    static var title: LocalizedStringResource = "Set Charge Limit"
    static var description = IntentDescription("Sets the level where charging stops. 80% is a good everyday choice.")

    @Parameter(title: "Limit", description: "A percentage from 20 to 100", inclusiveRange: (20, 100))
    var limit: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Set the charge limit to \(\.$limit)%")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let value = limit.clamped(to: Settings.limitRange)
        _ = try helper { try DaemonClient.updateSettings { $0.limit = value } }
        return .result(dialog: "Charge limit set to \(value)%.")
    }
}

struct SetChargeLimitingIntent: AppIntent {
    static var title: LocalizedStringResource = "Turn Battery Protection On or Off"
    static var description = IntentDescription("When on, charging stops at your limit. When off, the Mac charges to 100% as usual.")

    @Parameter(title: "On", default: true)
    var enabled: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Set battery protection to \(\.$enabled)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        _ = try helper { try DaemonClient.updateSettings { $0.enabled = enabled } }
        return .result(dialog: enabled ? "Battery protection is on." : "Battery protection is off. The Mac will charge to 100%.")
    }
}

struct SetDischargeIntent: AppIntent {
    static var title: LocalizedStringResource = "Turn Drain to Limit On or Off"
    static var description = IntentDescription("When on and the battery is above your limit, the Mac runs on battery while plugged in until it gets down to the limit.")

    @Parameter(title: "On", default: true)
    var enabled: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Set drain to limit to \(\.$enabled)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        _ = try helper { try DaemonClient.updateSettings { $0.autoDischarge = enabled } }
        return .result(dialog: enabled ? "Drain to limit is on." : "Drain to limit is off.")
    }
}

struct TopUpIntent: AppIntent {
    static var title: LocalizedStringResource = "Charge to 100% Once"
    static var description = IntentDescription("Charges fully for a day away from power. Your limit comes back after you unplug.")

    @Parameter(title: "Charge to 100%", default: true)
    var on: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Charge to 100% once: \(\.$on)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try helper { try DaemonClient.perform(Request(on ? .topUp : .stopTopUp)) }
        return .result(dialog: on ? "Charging to 100%. Your limit comes back after you unplug." : "Back to your charge limit.")
    }
}

struct StartCalibrationIntent: AppIntent {
    static var title: LocalizedStringResource = "Recalibrate Battery"
    static var description = IntentDescription("Helps macOS measure the battery correctly again. Takes a few hours; keep the charger connected.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try helper { try DaemonClient.perform(Request(.startCalibration)) }
        return .result(dialog: "Recalibration started. It takes a few hours. Keep the charger connected.")
    }
}

struct BatteryStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Battery Status"
    static var description = IntentDescription("Tells you the battery percentage and what Even Keel is doing right now.")

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        if let status = try? DaemonClient.status() {
            return .result(value: status.battery.percent, dialog: "Battery is at \(status.battery.percent)%. \(status.headline).")
        }
        guard let battery = BatteryReader.read() else { throw EvenKeelIntentError(message: "No battery found.") }
        return .result(value: battery.percent, dialog: "Battery is at \(battery.percent)%.")
    }
}

struct EvenKeelShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: BatteryStatusIntent(),
            phrases: ["Check battery in \(.applicationName)", "\(.applicationName) battery status"],
            shortTitle: "Battery Status",
            systemImageName: "battery.75percent"
        )
        AppShortcut(
            intent: TopUpIntent(),
            phrases: ["Charge to full with \(.applicationName)", "Top up with \(.applicationName)"],
            shortTitle: "Charge to 100%",
            systemImageName: "arrow.up.to.line"
        )
        AppShortcut(
            intent: StartCalibrationIntent(),
            phrases: ["Recalibrate battery with \(.applicationName)", "Calibrate battery with \(.applicationName)"],
            shortTitle: "Recalibrate",
            systemImageName: "arrow.triangle.2.circlepath"
        )
    }
}
