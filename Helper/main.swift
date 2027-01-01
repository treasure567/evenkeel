import Foundation

private let arguments = Array(CommandLine.arguments.dropFirst())

private let usage = """
usage: evenkeel-helper --probe
       evenkeel-helper --version
       evenkeel-helper --install --uid <uid>     (root)
       evenkeel-helper --uninstall               (root)
       evenkeel-helper --daemon --uid <uid>      (run by launchd)
"""

private func uidOption() throws -> uid_t {
    guard let index = arguments.firstIndex(of: "--uid"), index + 1 < arguments.count,
          let uid = uid_t(arguments[index + 1]) else { throw InstallError("--uid <uid> is required") }
    return uid
}

private func probe() {
    guard let battery = BatteryReader.read() else {
        print("No battery found")
        exit(1)
    }
    print("Battery \(battery.percent)%, plugged in: \(battery.pluggedIn), charging: \(battery.isCharging), \(String(format: "%.1f", battery.temperature)) °C, lid closed: \(battery.lidClosed)")
    do {
        let controller = try ChargeController()
        print("Keys: \(controller.describe())")
        print("Adapter control: \(controller.supportsAdapterControl), LED control: \(controller.supportsLED)")
    } catch {
        print("Charge control: \(error)")
    }
}

do {
    switch arguments.first {
    case "--daemon":
        Daemon.shared.run(allowedUID: try uidOption())
    case "--install":
        try Installer.install(uid: try uidOption())
    case "--uninstall":
        try Installer.uninstall()
    case "--probe":
        probe()
    case "--version":
        print(HelperInfo.version)
    default:
        print(usage)
        exit(64)
    }
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
