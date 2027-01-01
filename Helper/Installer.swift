import Foundation

struct InstallError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

enum Installer {
    private static let serviceTarget = "system/\(HelperInfo.label)"

    static func install(uid: uid_t) throws {
        try requireRoot()
        guard let source = Bundle.main.executablePath else { throw InstallError("Cannot find the helper binary") }
        let fm = FileManager.default

        _ = launchctl(["bootout", serviceTarget])

        try fm.createDirectory(atPath: (HelperInfo.installedBinary as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        let staging = HelperInfo.installedBinary + ".new"
        try? fm.removeItem(atPath: staging)
        try fm.copyItem(atPath: source, toPath: staging)
        try setRootOwned(staging, mode: 0o755)
        guard rename(staging, HelperInfo.installedBinary) == 0 else { throw InstallError("Could not move the helper into place") }

        try fm.createDirectory(atPath: HelperInfo.logDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(atPath: HelperInfo.supportDirectory, withIntermediateDirectories: true)

        let job: [String: Any] = [
            "Label": HelperInfo.label,
            "ProgramArguments": [HelperInfo.installedBinary, "--daemon", "--uid", String(uid)],
            "RunAtLoad": true,
            "KeepAlive": true,
            "StandardOutPath": HelperInfo.logFile,
            "StandardErrorPath": HelperInfo.logFile,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0)
        try data.write(to: URL(fileURLWithPath: HelperInfo.launchdPlist), options: .atomic)
        try setRootOwned(HelperInfo.launchdPlist, mode: 0o644)

        _ = launchctl(["enable", serviceTarget])
        let status = launchctl(["bootstrap", "system", HelperInfo.launchdPlist])
        guard status == 0 else { throw InstallError("launchctl bootstrap failed with status \(status)") }
        print("Even Keel helper \(HelperInfo.version) installed")
    }

    static func uninstall() throws {
        try requireRoot()
        _ = launchctl(["bootout", serviceTarget])
        if let controller = try? ChargeController() {
            try? controller.setAdapter(enabled: true)
            try? controller.setCharging(allowed: true)
            try? controller.setLED(.system)
        }
        let fm = FileManager.default
        try? fm.removeItem(atPath: HelperInfo.launchdPlist)
        try? fm.removeItem(atPath: HelperInfo.installedBinary)
        unlink(HelperInfo.socketPath)
        print("Even Keel helper removed; charging is back under macOS control")
    }

    private static func requireRoot() throws {
        guard geteuid() == 0 else { throw InstallError("This command must run as root") }
    }

    private static func setRootOwned(_ path: String, mode: mode_t) throws {
        guard chown(path, 0, 0) == 0, chmod(path, mode) == 0 else {
            throw InstallError("Could not set ownership of \(path)")
        }
    }

    private static func launchctl(_ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        } catch {
            return -1
        }
    }
}
