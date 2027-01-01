import Foundation

enum Engine {
    static let hardFloor = 5
    static let heatHysteresis = 2.0
    static let chargeToFullTimeout: TimeInterval = 5 * 60 * 60

    static func decide(settings: Settings, battery: BatterySnapshot, state: inout EngineState, now: Date) -> Decision {
        guard settings.enabled else {
            state.resetTransient()
            return .handBack
        }

        // While the adapter is switched off the Mac reports "on battery", so the cable is assumed to still be there.
        let plugged = battery.pluggedIn || state.adapterDisabled

        updateHeatLatch(settings, battery, &state)

        if !plugged {
            state.topUp = false
            state.endCalibration()
        }

        advanceCalibration(settings, battery, &state, now)
        if let phase = state.calibration {
            return calibrationDecision(phase, settings, battery, state)
        }

        let percent = battery.percent
        let target = state.topUp ? 100 : settings.limit

        if percent >= target { state.sailingLatched = true }
        let resumeAt = settings.sailing ? target - settings.sailingRange : target - 1
        if state.sailingLatched && percent <= resumeAt { state.sailingLatched = false }

        let charge = !state.sailingLatched && percent < target && !state.heatLatched

        let lidBlocksDischarge = battery.lidClosed && !settings.dischargeInClamshell
        let discharge = plugged && settings.autoDischarge && !state.topUp
            && percent > target && percent > hardFloor && !lidBlocksDischarge
        let adapterOn = !discharge

        let mode: ChargeMode
        if !plugged {
            mode = .onBattery
        } else if discharge {
            mode = .discharging
        } else if charge {
            mode = state.topUp ? .topUp : .charging
        } else if state.heatLatched && percent < target {
            mode = .heatPaused
        } else if percent < target {
            mode = .sailing
        } else {
            mode = .holding
        }

        let led: LEDColor
        if !settings.controlLED || !plugged {
            led = .system
        } else if discharge {
            led = .off
        } else {
            led = charge ? .orange : .green
        }

        let keepAwake = settings.sleepControl && plugged && ((charge && target < 100) || discharge)

        return Decision(
            chargingAllowed: charge,
            adapterEnabled: adapterOn,
            led: led,
            preventSleep: keepAwake,
            lowPowerMode: lowPowerWish(settings, plugged: plugged, discharging: discharge, percent: percent),
            mode: mode,
            target: target
        )
    }

    private static func updateHeatLatch(_ settings: Settings, _ battery: BatterySnapshot, _ state: inout EngineState) {
        guard settings.heatProtection else {
            state.heatLatched = false
            return
        }
        if battery.temperature >= settings.maxTemperature {
            state.heatLatched = true
        } else if battery.temperature <= settings.maxTemperature - heatHysteresis {
            state.heatLatched = false
        }
    }

    private static func advanceCalibration(_ settings: Settings, _ battery: BatterySnapshot, _ state: inout EngineState, _ now: Date) {
        for _ in CalibrationPhase.allCases {
            guard let phase = state.calibration else { return }
            let elapsed = now.timeIntervalSince(state.calibrationPhaseStarted ?? now)
            switch phase {
            case .dischargeToLow:
                guard battery.percent <= settings.calibrationLow else { return }
                state.enter(.chargeToFull, at: now)
            case .chargeToFull:
                guard battery.percent >= 100 || battery.fullyCharged || elapsed >= chargeToFullTimeout else { return }
                state.enter(.holdFull, at: now)
            case .holdFull:
                guard elapsed >= Double(settings.calibrationHoldMinutes * 60) else { return }
                state.enter(.dischargeToLimit, at: now)
            case .dischargeToLimit:
                guard battery.percent <= settings.limit else { return }
                state.endCalibration()
                state.sailingLatched = true
                return
            }
        }
    }

    private static func calibrationDecision(_ phase: CalibrationPhase, _ settings: Settings, _ battery: BatterySnapshot, _ state: EngineState) -> Decision {
        let draining = phase == .dischargeToLow || phase == .dischargeToLimit
        let lidBlocksDischarge = battery.lidClosed && !settings.dischargeInClamshell
        let discharge = draining && battery.percent > hardFloor && !lidBlocksDischarge
        let charge = !draining && !state.heatLatched

        let target: Int
        switch phase {
        case .dischargeToLow: target = settings.calibrationLow
        case .chargeToFull, .holdFull: target = 100
        case .dischargeToLimit: target = settings.limit
        }

        let led: LEDColor
        if !settings.controlLED {
            led = .system
        } else if discharge {
            led = .off
        } else {
            led = phase == .holdFull ? .green : .orange
        }

        return Decision(
            chargingAllowed: charge,
            adapterEnabled: !discharge,
            led: led,
            preventSleep: true,
            lowPowerMode: lowPowerWish(settings, plugged: true, discharging: discharge, percent: battery.percent),
            mode: .calibrating,
            target: target
        )
    }

    private static func lowPowerWish(_ settings: Settings, plugged: Bool, discharging: Bool, percent: Int) -> Bool? {
        switch settings.lowPower {
        case .system: return nil
        case .whileDischarging: return discharging
        case .onBatteryBelow: return !plugged && percent <= settings.lowPowerThreshold
        }
    }
}
