import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt

private enum PowerMessage {
    static let canSystemSleep: UInt32 = 0xE000_0270
    static let systemWillSleep: UInt32 = 0xE000_0280
    static let systemHasPoweredOn: UInt32 = 0xE000_0300
}

struct CommandError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

final class Daemon {
    static let shared = Daemon()

    private static let tickInterval: TimeInterval = 10
    private static let reassertInterval: TimeInterval = 60

    private var settings = Settings()
    private var state = EngineState()
    private var controller: ChargeController?
    private var controllerError: String?
    private var battery = BatterySnapshot()
    private var decision = Decision.handBack
    private var applied: Decision?
    private var lastReassert = Date.distantPast
    private var lastError: String?
    private var lastLoggedMode: ChargeMode?
    private var sleepAssertion: IOPMAssertionID = 0
    private var ownsLowPowerMode = false
    private var rootPort: io_connect_t = 0
    private var powerNotifier: io_object_t = 0
    private var server: SocketServer?
    private var timer: Timer?
    private var signalSources: [DispatchSourceSignal] = []

    func run(allowedUID: uid_t) -> Never {
        Log.info("starting \(HelperInfo.version) for uid \(allowedUID)")
        signal(SIGPIPE, SIG_IGN)
        settings = Persistence.loadSettings()
        state = Persistence.loadState()

        do {
            controller = try ChargeController()
            try controller?.setAdapter(enabled: true)
            Log.info("controls: \(controller?.describe() ?? "")")
        } catch {
            controllerError = "\(error)"
            Log.error("charge control unavailable: \(error)")
        }
        state.adapterDisabled = false

        installSignalHandlers()
        registerPowerNotifications()
        do {
            server = try SocketServer(path: HelperInfo.socketPath, allowedUID: allowedUID) { [unowned self] in handle($0) }
        } catch {
            Log.error("\(error)")
        }

        timer = Timer.scheduledTimer(withTimeInterval: Self.tickInterval, repeats: true) { [unowned self] _ in
            tick(force: false)
        }
        tick(force: true)
        RunLoop.main.run()
        exit(0)
    }

    func tick(force: Bool) {
        guard let snapshot = BatteryReader.read() else {
            lastError = "No battery found"
            return
        }
        battery = snapshot
        let now = Date()
        let before = state
        runSchedule(now)
        decision = Engine.decide(settings: settings, battery: battery, state: &state, now: now)
        apply(decision, force: force, now: now)

        var comparable = before
        comparable.lastScheduleCheck = state.lastScheduleCheck
        if comparable != state { Persistence.save(state) }
        if decision.mode != lastLoggedMode {
            Log.info("\(decision.mode.rawValue) at \(battery.percent)% (target \(decision.target)%, \(String(format: "%.1f", battery.temperature)) °C)")
            lastLoggedMode = decision.mode
        }
    }

    private func apply(_ d: Decision, force: Bool, now: Date) {
        let reassert = force || now.timeIntervalSince(lastReassert) >= Self.reassertInterval
        if let controller {
            do {
                if reassert || applied?.adapterEnabled != d.adapterEnabled {
                    try controller.setAdapter(enabled: d.adapterEnabled)
                }
                state.adapterDisabled = !d.adapterEnabled
                if reassert || applied?.chargingAllowed != d.chargingAllowed {
                    try controller.setCharging(allowed: d.chargingAllowed)
                }
                if force || applied?.led != d.led {
                    try controller.setLED(d.led)
                }
                lastError = nil
            } catch {
                lastError = "\(error)"
                Log.error("apply failed: \(error)")
                try? controller.setAdapter(enabled: true)
                state.adapterDisabled = false
            }
        }
        setKeepAwake(d.preventSleep)
        setLowPowerMode(d.lowPowerMode)
        applied = d
        if reassert { lastReassert = now }
    }

    private func runSchedule(_ now: Date) {
        defer { state.lastScheduleCheck = now }
        guard settings.enabled, let last = state.lastScheduleCheck else { return }
        for entry in Schedule.due(settings.schedule, after: last, upTo: now) {
            Log.info("schedule: \(entry.action.rawValue)")
            switch entry.action {
            case .topUp:
                state.topUp = true
                state.sailingLatched = false
            case .calibrate:
                if isPlugged && controller?.supportsAdapterControl == true {
                    state.topUp = false
                    state.enter(.dischargeToLow, at: now)
                }
            case .setLimit:
                settings.limit = entry.limit.clamped(to: Settings.limitRange)
                Persistence.save(settings)
            }
        }
    }

    private var isPlugged: Bool { battery.pluggedIn || state.adapterDisabled }

    private func handle(_ data: Data) -> Data {
        let response: Response
        do {
            let request = try JSONDecoder().decode(Request.self, from: data)
            try perform(request)
            response = Response(ok: true, error: nil, status: status())
        } catch let error as CommandError {
            response = Response(ok: false, error: error.message, status: status())
        } catch {
            response = Response(ok: false, error: "Bad request", status: nil)
        }
        return (try? JSONEncoder().encode(response)) ?? Data()
    }

    private func perform(_ request: Request) throws {
        switch request.command {
        case .status:
            return
        case .updateSettings:
            guard let new = request.settings else { throw CommandError("Missing settings") }
            settings = new.sanitized()
            Persistence.save(settings)
        case .topUp:
            guard settings.enabled else { throw CommandError("Turn the charge limiter on first") }
            state.endCalibration()
            state.topUp = true
            state.sailingLatched = false
        case .stopTopUp:
            state.topUp = false
        case .startCalibration:
            guard settings.enabled else { throw CommandError("Turn the charge limiter on first") }
            guard controller?.supportsAdapterControl == true else { throw CommandError("This Mac cannot discharge while plugged in") }
            guard isPlugged else { throw CommandError("Plug in the charger to calibrate") }
            state.topUp = false
            state.enter(.dischargeToLow, at: Date())
        case .stopCalibration:
            state.endCalibration()
        }
        Persistence.save(state)
        tick(force: true)
    }

    private func status() -> DaemonStatus {
        DaemonStatus(
            helperVersion: HelperInfo.version,
            battery: battery,
            settings: settings,
            decision: decision,
            state: state,
            controlsAvailable: controller != nil,
            adapterControlAvailable: controller?.supportsAdapterControl ?? false,
            lastError: lastError ?? controllerError
        )
    }

    private func setKeepAwake(_ on: Bool) {
        if on && sleepAssertion == 0 {
            var id: IOPMAssertionID = 0
            let result = IOPMAssertionCreateWithName(
                "PreventUserIdleSystemSleep" as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Even Keel is managing the battery charge" as CFString,
                &id
            )
            if result == kIOReturnSuccess { sleepAssertion = id }
        } else if !on && sleepAssertion != 0 {
            IOPMAssertionRelease(sleepAssertion)
            sleepAssertion = 0
        }
    }

    private func setLowPowerMode(_ wanted: Bool?) {
        let current = ProcessInfo.processInfo.isLowPowerModeEnabled
        if wanted == true {
            if !current && Self.pmsetLowPower(true) { ownsLowPowerMode = true }
        } else if ownsLowPowerMode {
            if current { _ = Self.pmsetLowPower(false) }
            ownsLowPowerMode = false
        }
    }

    private static func pmsetLowPower(_ on: Bool) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-a", "lowpowermode", on ? "1" : "0"]
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            Log.error("pmset failed: \(error)")
            return false
        }
    }

    private func registerPowerNotifications() {
        if let source = IOPSNotificationCreateRunLoopSource({ _ in Daemon.shared.tick(force: false) }, nil)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        var port: IONotificationPortRef?
        rootPort = IORegisterForSystemPower(nil, &port, { _, _, messageType, argument in
            Daemon.shared.systemPower(messageType, argument)
        }, &powerNotifier)
        if rootPort != 0, let port {
            CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(port).takeUnretainedValue(), .defaultMode)
        } else {
            Log.error("could not register for sleep notifications")
        }
    }

    private func systemPower(_ messageType: UInt32, _ argument: UnsafeMutableRawPointer?) {
        switch messageType {
        case PowerMessage.canSystemSleep:
            IOAllowPowerChange(rootPort, Int(bitPattern: argument))
        case PowerMessage.systemWillSleep:
            prepareForSleep()
            IOAllowPowerChange(rootPort, Int(bitPattern: argument))
        case PowerMessage.systemHasPoweredOn:
            Log.info("wake")
            applied = nil
            tick(force: true)
        default:
            break
        }
    }

    // The helper cannot watch the battery while the Mac sleeps, so nothing may be left draining.
    private func prepareForSleep() {
        guard let controller else { return }
        if state.adapterDisabled {
            try? controller.setAdapter(enabled: true)
            state.adapterDisabled = false
        }
        if settings.enabled && settings.stopChargingWhenSleeping && decision.mode == .charging {
            try? controller.setCharging(allowed: false)
        }
        applied = nil
        Log.info("sleep")
    }

    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [unowned self] in shutdown() }
            source.resume()
            signalSources.append(source)
        }
    }

    // The charge stop is left as it is so a Mac shutting down at its limit does not charge to 100% while off.
    private func shutdown() -> Never {
        Log.info("stopping")
        try? controller?.setAdapter(enabled: true)
        try? controller?.setLED(.system)
        setKeepAwake(false)
        setLowPowerMode(nil)
        server?.stop()
        exit(0)
    }
}

enum Persistence {
    private static let directory = URL(fileURLWithPath: HelperInfo.supportDirectory, isDirectory: true)
    private static let settingsURL = directory.appendingPathComponent("settings.json")
    private static let stateURL = directory.appendingPathComponent("state.json")

    static func loadSettings() -> Settings {
        guard let data = try? Data(contentsOf: settingsURL),
              let settings = try? JSONDecoder().decode(Settings.self, from: data) else { return Settings() }
        return settings.sanitized()
    }

    static func loadState() -> EngineState {
        guard let data = try? Data(contentsOf: stateURL),
              var state = try? JSONDecoder().decode(EngineState.self, from: data) else { return EngineState() }
        state.adapterDisabled = false
        state.heatLatched = false
        state.lastScheduleCheck = nil
        return state
    }

    static func save(_ settings: Settings) { write(settings, to: settingsURL) }
    static func save(_ state: EngineState) { write(state, to: stateURL) }

    private static func write<T: Encodable>(_ value: T, to url: URL) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(value).write(to: url, options: .atomic)
        } catch {
            Log.error("could not save \(url.lastPathComponent): \(error)")
        }
    }
}

enum Log {
    private static let formatter = ISO8601DateFormatter()

    static func info(_ message: String) { write("INFO", message) }
    static func error(_ message: String) { write("ERROR", message) }

    private static func write(_ level: String, _ message: String) {
        let line = "\(formatter.string(from: Date())) \(level) \(message)\n"
        FileHandle.standardError.write(Data(line.utf8))
    }
}
