import Foundation

enum HelperInfo {
    static let version = "1.1.0"
    static let label = "app.evenkeel.helper"
    static let installedBinary = "/Library/PrivilegedHelperTools/app.evenkeel.helper"
    static let launchdPlist = "/Library/LaunchDaemons/app.evenkeel.helper.plist"
    static let socketPath = "/var/run/app.evenkeel.helper.sock"
    static let supportDirectory = "/Library/Application Support/EvenKeel"
    static let logDirectory = "/Library/Logs/EvenKeel"
    static let logFile = "/Library/Logs/EvenKeel/helper.log"
}

enum LEDColor: String, Codable, CaseIterable {
    case system, off, green, orange
}

enum LowPowerPolicy: String, Codable, CaseIterable {
    case system
    case whileDischarging
    case onBatteryBelow
}

enum ScheduleAction: String, Codable, CaseIterable {
    case topUp
    case calibrate
    case setLimit
}

struct ScheduleEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var enabled = true
    var weekdays: Set<Int> = [1, 2, 3, 4, 5, 6, 7]
    var hour = 7
    var minute = 0
    var action: ScheduleAction = .topUp
    var limit = 100
}

extension ScheduleEntry {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ScheduleEntry()
        id = c.value(.id, d.id)
        enabled = c.value(.enabled, d.enabled)
        weekdays = c.value(.weekdays, d.weekdays)
        hour = c.value(.hour, d.hour)
        minute = c.value(.minute, d.minute)
        action = c.value(.action, d.action)
        limit = c.value(.limit, d.limit)
    }
}

struct Settings: Codable, Equatable {
    var enabled = true
    var limit = 80
    var sailing = false
    var sailingRange = 5
    var autoDischarge = false
    var dischargeInClamshell = false
    var heatProtection = false
    var maxTemperature = 35.0
    var controlLED = false
    var sleepControl = true
    var stopChargingWhenSleeping = false
    var lowPower: LowPowerPolicy = .system
    var lowPowerThreshold = 20
    var calibrationLow = 15
    var calibrationHoldMinutes = 60
    var schedule: [ScheduleEntry] = []

    static let limitRange = 20...100
    static let sailingRangeBounds = 1...20
    static let temperatureBounds = 25.0...50.0
    static let lowPowerThresholdBounds = 5...80
    static let calibrationLowBounds = 10...30
    static let calibrationHoldBounds = 0...240

    func sanitized() -> Settings {
        var s = self
        s.limit = s.limit.clamped(to: Self.limitRange)
        s.sailingRange = s.sailingRange.clamped(to: Self.sailingRangeBounds)
        s.maxTemperature = s.maxTemperature.clamped(to: Self.temperatureBounds)
        s.lowPowerThreshold = s.lowPowerThreshold.clamped(to: Self.lowPowerThresholdBounds)
        s.calibrationLow = s.calibrationLow.clamped(to: Self.calibrationLowBounds)
        s.calibrationHoldMinutes = s.calibrationHoldMinutes.clamped(to: Self.calibrationHoldBounds)
        s.schedule = s.schedule.map { entry in
            var entry = entry
            entry.hour = entry.hour.clamped(to: 0...23)
            entry.minute = entry.minute.clamped(to: 0...59)
            entry.limit = entry.limit.clamped(to: Self.limitRange)
            entry.weekdays = entry.weekdays.filter { (1...7).contains($0) }
            return entry
        }
        return s
    }
}

extension Settings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        enabled = c.value(.enabled, d.enabled)
        limit = c.value(.limit, d.limit)
        sailing = c.value(.sailing, d.sailing)
        sailingRange = c.value(.sailingRange, d.sailingRange)
        autoDischarge = c.value(.autoDischarge, d.autoDischarge)
        dischargeInClamshell = c.value(.dischargeInClamshell, d.dischargeInClamshell)
        heatProtection = c.value(.heatProtection, d.heatProtection)
        maxTemperature = c.value(.maxTemperature, d.maxTemperature)
        controlLED = c.value(.controlLED, d.controlLED)
        sleepControl = c.value(.sleepControl, d.sleepControl)
        stopChargingWhenSleeping = c.value(.stopChargingWhenSleeping, d.stopChargingWhenSleeping)
        lowPower = c.value(.lowPower, d.lowPower)
        lowPowerThreshold = c.value(.lowPowerThreshold, d.lowPowerThreshold)
        calibrationLow = c.value(.calibrationLow, d.calibrationLow)
        calibrationHoldMinutes = c.value(.calibrationHoldMinutes, d.calibrationHoldMinutes)
        schedule = c.value(.schedule, d.schedule)
    }
}

struct BatterySnapshot: Codable, Equatable {
    var percent = 0
    var pluggedIn = false
    var isCharging = false
    var fullyCharged = false
    var temperature = 0.0
    var lidClosed = false
    var cycleCount = 0
    var designCapacity = 0
    var maxCapacity = 0
    var voltage = 0.0
    var amperage = 0
    var adapterWatts: Int?
    var adapterName: String?
    var minutesToEmpty: Int?
    var minutesToFull: Int?

    var healthPercent: Double? {
        designCapacity > 0 && maxCapacity > 0 ? Double(maxCapacity) / Double(designCapacity) * 100 : nil
    }

    var batteryWatts: Double { voltage * Double(amperage) / 1000 }
}

enum ChargeMode: String, Codable {
    case disabled
    case onBattery
    case charging
    case holding
    case sailing
    case discharging
    case heatPaused
    case topUp
    case calibrating
}

enum CalibrationPhase: String, Codable, CaseIterable {
    case dischargeToLow
    case chargeToFull
    case holdFull
    case dischargeToLimit

    var step: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 1 }
}

struct EngineState: Codable, Equatable {
    var sailingLatched = false
    var heatLatched = false
    var topUp = false
    var calibration: CalibrationPhase?
    var calibrationPhaseStarted: Date?
    var adapterDisabled = false
    var lastScheduleCheck: Date?

    mutating func enter(_ phase: CalibrationPhase, at date: Date) {
        calibration = phase
        calibrationPhaseStarted = date
    }

    mutating func endCalibration() {
        calibration = nil
        calibrationPhaseStarted = nil
    }

    mutating func resetTransient() {
        sailingLatched = false
        heatLatched = false
        topUp = false
        endCalibration()
    }
}

struct Decision: Codable, Equatable {
    var chargingAllowed: Bool
    var adapterEnabled: Bool
    var led: LEDColor
    var preventSleep: Bool
    var lowPowerMode: Bool?
    var mode: ChargeMode
    var target: Int

    static let handBack = Decision(
        chargingAllowed: true, adapterEnabled: true, led: .system,
        preventSleep: false, lowPowerMode: nil, mode: .disabled, target: 100
    )
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}

extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
}
