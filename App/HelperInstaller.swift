import AppKit

struct HelperInstallError: LocalizedError {
    let errorDescription: String?
    let cancelled: Bool
}

enum HelperInstaller {
    private static let userCancelledCode = -128

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: HelperInfo.launchdPlist)
    }

    static func install() throws {
        try runAsAdministrator(["--install", "--uid", String(getuid())])
    }

    static func uninstall() throws {
        try runAsAdministrator(["--uninstall"])
    }

    // macOS shows its own password dialog; the app never sees the password.
    private static func runAsAdministrator(_ arguments: [String]) throws {
        guard let helper = Bundle.main.path(forAuxiliaryExecutable: "evenkeel-helper") else {
            throw HelperInstallError(errorDescription: "The helper is missing from the app bundle.", cancelled: false)
        }
        let command = ([helper] + arguments).map(shellQuoted).joined(separator: " ")
        let source = "do shell script \"\(appleScriptEscaped(command))\" with administrator privileges"
        var errorInfo: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&errorInfo)
        if let errorInfo {
            let code = errorInfo[NSAppleScript.errorNumber] as? Int
            let message = errorInfo[NSAppleScript.errorMessage] as? String ?? "The helper could not be changed."
            throw HelperInstallError(errorDescription: message, cancelled: code == userCancelledCode)
        }
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func appleScriptEscaped(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
