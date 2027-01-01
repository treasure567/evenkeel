import Foundation
import Testing
@testable import EvenKeelCore

private func battery(_ percent: Int, plugged: Bool = true, temperature: Double = 30, lidClosed: Bool = false, full: Bool = false) -> BatterySnapshot {
    var b = BatterySnapshot()
    b.percent = percent
    b.pluggedIn = plugged
    b.temperature = temperature
    b.lidClosed = lidClosed
    b.fullyCharged = full
    return b
}

private func decide(_ settings: Settings, _ b: BatterySnapshot, _ state: inout EngineState, at now: Date = Date()) -> Decision {
    let d = Engine.decide(settings: settings, battery: b, state: &state, now: now)
    state.adapterDisabled = !d.adapterEnabled
    return d
}

@Suite struct ChargeLimitTests {
    @Test func disabledHandsControlBackToMacOS() {
        var settings = Settings()
        settings.enabled = false
        var state = EngineState(topUp: true, calibration: .holdFull)
        #expect(decide(settings, battery(90), &state) == .handBack)
        #expect(state.topUp == false)
        #expect(state.calibration == nil)
    }

    @Test func chargesBelowTheLimitAndKeepsTheMacAwake() {
        var state = EngineState()
        let d = decide(Settings(), battery(60), &state)
        #expect(d.mode == .charging)
        #expect(d.chargingAllowed)
        #expect(d.adapterEnabled)
        #expect(d.preventSleep)
    }

    @Test func holdsAtTheLimit() {
        var state = EngineState()
        let d = decide(Settings(), battery(80), &state)
        #expect(d.mode == .holding)
        #expect(!d.chargingAllowed)
        #expect(d.adapterEnabled)
        #expect(!d.preventSleep)
    }

    @Test func withoutSailingChargingResumesOnePercentBelow() {
        var state = EngineState()
        _ = decide(Settings(), battery(80), &state)
        #expect(decide(Settings(), battery(79), &state).mode == .charging)
    }

    @Test func sailingWaitsForTheWholeRange() {
        var settings = Settings()
        settings.sailing = true
        settings.sailingRange = 5
        var state = EngineState()
        _ = decide(settings, battery(80), &state)
        #expect(decide(settings, battery(77), &state).mode == .sailing)
        #expect(decide(settings, battery(76), &state).mode == .sailing)
        #expect(decide(settings, battery(75), &state).mode == .charging)
        #expect(decide(settings, battery(78), &state).mode == .charging)
    }

    @Test func autoDischargeTurnsTheAdapterOffAboveTheLimit() {
        var settings = Settings()
        settings.autoDischarge = true
        var state = EngineState()
        let d = decide(settings, battery(95), &state)
        #expect(d.mode == .discharging)
        #expect(!d.adapterEnabled)
        #expect(!d.chargingAllowed)
    }

    @Test func dischargeContinuesWhileTheMacReportsBatteryPower() {
        var settings = Settings()
        settings.autoDischarge = true
        var state = EngineState(adapterDisabled: true)
        #expect(decide(settings, battery(90, plugged: false), &state).mode == .discharging)
        let stop = decide(settings, battery(80, plugged: false), &state)
        #expect(stop.adapterEnabled)
        #expect(stop.mode == .holding)
    }

    @Test func closedLidBlocksDischargeUnlessAllowed() {
        var settings = Settings()
        settings.autoDischarge = true
        var state = EngineState()
        #expect(decide(settings, battery(95, lidClosed: true), &state).adapterEnabled)
        settings.dischargeInClamshell = true
        #expect(!decide(settings, battery(95, lidClosed: true), &state).adapterEnabled)
    }

    @Test func heatProtectionPausesWithHysteresis() {
        var settings = Settings()
        settings.heatProtection = true
        settings.maxTemperature = 35
        var state = EngineState()
        #expect(decide(settings, battery(50, temperature: 36), &state).mode == .heatPaused)
        #expect(decide(settings, battery(50, temperature: 34), &state).mode == .heatPaused)
        #expect(decide(settings, battery(50, temperature: 33), &state).mode == .charging)
    }

    @Test func topUpChargesToFullAndEndsOnUnplug() {
        var state = EngineState(topUp: true)
        let d = decide(Settings(), battery(85), &state)
        #expect(d.mode == .topUp)
        #expect(d.target == 100)
        #expect(!d.preventSleep)
        _ = decide(Settings(), battery(100, plugged: false), &state)
        #expect(!state.topUp)
        #expect(decide(Settings(), battery(98), &state).mode == .holding)
    }

    @Test func onBatteryPreparesForTheNextPlugIn() {
        var state = EngineState()
        let d = decide(Settings(), battery(90, plugged: false), &state)
        #expect(d.mode == .onBattery)
        #expect(!d.chargingAllowed)
        #expect(d.led == .system)
    }

    @Test func ledFollowsTheChargeState() {
        var settings = Settings()
        settings.controlLED = true
        settings.autoDischarge = true
        var state = EngineState()
        #expect(decide(settings, battery(50), &state).led == .orange)
        #expect(decide(settings, battery(80), &state).led == .green)
        #expect(decide(settings, battery(95), &state).led == .off)
    }

    @Test func lowPowerPolicies() {
        var settings = Settings()
        var state = EngineState()
        #expect(decide(settings, battery(50), &state).lowPowerMode == nil)
        settings.lowPower = .onBatteryBelow
        settings.lowPowerThreshold = 20
        #expect(decide(settings, battery(19, plugged: false), &state).lowPowerMode == true)
        #expect(decide(settings, battery(40, plugged: false), &state).lowPowerMode == false)
        settings.lowPower = .whileDischarging
        settings.autoDischarge = true
        #expect(decide(settings, battery(95), &state).lowPowerMode == true)
    }
}

@Suite struct CalibrationTests {
    @Test func runsAllFourPhases() {
        var settings = Settings()
        settings.calibrationLow = 15
        settings.calibrationHoldMinutes = 60
        let start = Date(timeIntervalSince1970: 1_000_000)
        var state = EngineState()
        state.enter(.dischargeToLow, at: start)

        var d = decide(settings, battery(70), &state, at: start)
        #expect(d.mode == .calibrating)
        #expect(!d.adapterEnabled)
        #expect(d.target == 15)
        #expect(d.preventSleep)

        d = decide(settings, battery(15, plugged: false), &state, at: start.addingTimeInterval(3600))
        #expect(state.calibration == .chargeToFull)
        #expect(d.adapterEnabled && d.chargingAllowed)

        _ = decide(settings, battery(100), &state, at: start.addingTimeInterval(7200))
        #expect(state.calibration == .holdFull)
        _ = decide(settings, battery(100), &state, at: start.addingTimeInterval(7200 + 1800))
        #expect(state.calibration == .holdFull)

        d = decide(settings, battery(100), &state, at: start.addingTimeInterval(7200 + 3600))
        #expect(state.calibration == .dischargeToLimit)
        #expect(!d.adapterEnabled)

        d = decide(settings, battery(80, plugged: false), &state, at: start.addingTimeInterval(20000))
        #expect(state.calibration == nil)
        #expect(d.mode == .holding)
        #expect(d.adapterEnabled)
    }

    @Test func skipsPhasesThatAreAlreadyDone() {
        let now = Date()
        var state = EngineState()
        state.enter(.dischargeToLow, at: now)
        _ = decide(Settings(), battery(10), &state, at: now)
        #expect(state.calibration == .chargeToFull)
    }

    @Test func unpluggingCancelsCalibration() {
        let now = Date()
        var state = EngineState()
        state.enter(.chargeToFull, at: now)
        _ = decide(Settings(), battery(50, plugged: false), &state, at: now)
        #expect(state.calibration == nil)
    }

    @Test func chargeToFullGivesUpAfterTimeout() {
        let start = Date()
        var state = EngineState()
        state.enter(.chargeToFull, at: start)
        _ = decide(Settings(), battery(95), &state, at: start.addingTimeInterval(Engine.chargeToFullTimeout + 1))
        #expect(state.calibration == .holdFull)
    }

    @Test func neverDischargesBelowTheHardFloor() {
        let now = Date()
        var settings = Settings()
        settings.calibrationLow = 10
        var state = EngineState(adapterDisabled: true)
        state.enter(.dischargeToLow, at: now)
        let d = decide(settings, battery(Engine.hardFloor), &state, at: now)
        #expect(d.adapterEnabled)
    }
}

@Suite struct ScheduleAndSettingsTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
        return c
    }

    @Test func firesOnceInsideTheWindow() {
        let cal = calendar
        let entry = ScheduleEntry(weekdays: [1, 2, 3, 4, 5, 6, 7], hour: 7, minute: 0, action: .topUp)
        let before = cal.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 6, minute: 59, second: 55))!
        let after = before.addingTimeInterval(10)
        #expect(Schedule.due([entry], after: before, upTo: after, calendar: cal).count == 1)
        #expect(Schedule.due([entry], after: after, upTo: after.addingTimeInterval(10), calendar: cal).isEmpty)
    }

    @Test func skipsStaleAndDisabledEntries() {
        let cal = calendar
        var entry = ScheduleEntry(weekdays: [2], hour: 7, minute: 0, action: .calibrate)
        let monday7 = cal.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 7))!
        #expect(Schedule.due([entry], after: monday7.addingTimeInterval(-60), upTo: monday7.addingTimeInterval(7200), calendar: cal).isEmpty)
        entry.enabled = false
        #expect(Schedule.due([entry], after: monday7.addingTimeInterval(-60), upTo: monday7.addingTimeInterval(60), calendar: cal).isEmpty)
    }

    @Test func decodingFillsMissingFieldsWithDefaults() throws {
        let decoded = try JSONDecoder().decode(Settings.self, from: Data(#"{"limit": 70, "future": true}"#.utf8))
        #expect(decoded.limit == 70)
        #expect(decoded.sleepControl == Settings().sleepControl)
        #expect(decoded.schedule.isEmpty)
    }

    @Test func sanitizeClampsEveryValue() {
        var s = Settings()
        s.limit = 5
        s.maxTemperature = 99
        s.schedule = [ScheduleEntry(weekdays: [0, 3, 9], hour: 30, minute: -4, limit: 150)]
        let clean = s.sanitized()
        #expect(clean.limit == 20)
        #expect(clean.maxTemperature == 50)
        #expect(clean.schedule[0].weekdays == [3])
        #expect(clean.schedule[0].hour == 23)
        #expect(clean.schedule[0].minute == 0)
        #expect(clean.schedule[0].limit == 100)
    }
}
