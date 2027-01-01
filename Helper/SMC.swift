import Foundation
import IOKit

enum SMCError: Error, CustomStringConvertible {
    case serviceNotFound
    case openFailed(kern_return_t)
    case keyNotFound(String)
    case callFailed(String, kern_return_t)
    case smcResult(String, UInt8)
    case sizeMismatch(String, expected: Int, got: Int)

    var description: String {
        switch self {
        case .serviceNotFound: return "AppleSMC service not found"
        case .openFailed(let kr): return "Could not open AppleSMC (\(String(format: "0x%08x", kr)))"
        case .keyNotFound(let key): return "SMC key \(key) not found"
        case .callFailed(let key, let kr): return "SMC call for \(key) failed (\(String(format: "0x%08x", kr)))"
        case .smcResult(let key, let code): return "SMC returned \(code) for \(key)"
        case .sizeMismatch(let key, let expected, let got): return "SMC key \(key) takes \(expected) bytes, got \(got)"
        }
    }
}

private typealias SMCBytes = (
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
)

private struct SMCVersion {
    var major: UInt8 = 0
    var minor: UInt8 = 0
    var build: UInt8 = 0
    var reserved: UInt8 = 0
    var release: UInt16 = 0
}

private struct SMCPLimitData {
    var version: UInt16 = 0
    var length: UInt16 = 0
    var cpuPLimit: UInt32 = 0
    var gpuPLimit: UInt32 = 0
    var memPLimit: UInt32 = 0
}

private struct SMCKeyInfo {
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
}

private struct SMCParam {
    var key: UInt32 = 0
    var vers = SMCVersion()
    var pLimitData = SMCPLimitData()
    var keyInfo = SMCKeyInfo()
    // Swift packs the 9-byte keyInfo without C's tail padding; this keeps the 80-byte kernel layout.
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: SMCBytes = (
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    )
}

final class SMC {
    private enum Selector: UInt8 {
        case read = 5
        case write = 6
        case keyInfo = 9
    }

    private static let handleEvent: UInt32 = 2
    private static let keyNotFoundResult: UInt8 = 0x84

    private let connection: io_connect_t

    init() throws {
        precondition(MemoryLayout<SMCParam>.stride == 80, "SMCParam layout does not match the kernel struct")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != IO_OBJECT_NULL else { throw SMCError.serviceNotFound }
        defer { IOObjectRelease(service) }
        var conn: io_connect_t = 0
        let kr = IOServiceOpen(service, mach_task_self_, 0, &conn)
        guard kr == KERN_SUCCESS else { throw SMCError.openFailed(kr) }
        connection = conn
    }

    deinit {
        IOServiceClose(connection)
    }

    func has(_ key: String) -> Bool {
        (try? info(key)) != nil
    }

    func info(_ key: String) throws -> (size: Int, type: String) {
        let out = try keyInfo(key)
        return (Int(out.dataSize), Self.string(fromFourCC: out.dataType))
    }

    func read(_ key: String) throws -> [UInt8] {
        let info = try keyInfo(key)
        var input = SMCParam()
        input.key = Self.fourCC(key)
        input.keyInfo.dataSize = info.dataSize
        input.data8 = Selector.read.rawValue
        let out = try call(&input, key)
        return withUnsafeBytes(of: out.bytes) { Array($0.prefix(Int(info.dataSize))) }
    }

    func write(_ key: String, _ value: [UInt8]) throws {
        let info = try keyInfo(key)
        guard Int(info.dataSize) == value.count else {
            throw SMCError.sizeMismatch(key, expected: Int(info.dataSize), got: value.count)
        }
        var input = SMCParam()
        input.key = Self.fourCC(key)
        input.keyInfo.dataSize = info.dataSize
        input.data8 = Selector.write.rawValue
        withUnsafeMutableBytes(of: &input.bytes) { buffer in
            for (index, byte) in value.enumerated() { buffer[index] = byte }
        }
        _ = try call(&input, key)
    }

    private func keyInfo(_ key: String) throws -> SMCKeyInfo {
        var input = SMCParam()
        input.key = Self.fourCC(key)
        input.data8 = Selector.keyInfo.rawValue
        return try call(&input, key).keyInfo
    }

    private func call(_ input: inout SMCParam, _ key: String) throws -> SMCParam {
        var output = SMCParam()
        var outputSize = MemoryLayout<SMCParam>.stride
        let kr = IOConnectCallStructMethod(connection, Self.handleEvent, &input, MemoryLayout<SMCParam>.stride, &output, &outputSize)
        guard kr == KERN_SUCCESS else { throw SMCError.callFailed(key, kr) }
        guard output.result == 0 else {
            throw output.result == Self.keyNotFoundResult ? SMCError.keyNotFound(key) : SMCError.smcResult(key, output.result)
        }
        return output
    }

    private static func fourCC(_ key: String) -> UInt32 {
        key.utf8.prefix(4).reduce(0) { $0 << 8 | UInt32($1) }
    }

    private static func string(fromFourCC value: UInt32) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

enum ControlError: Error, CustomStringConvertible {
    case unsupported
    case noAdapterControl

    var description: String {
        switch self {
        case .unsupported: return "This Mac has no known charge-control keys"
        case .noAdapterControl: return "This Mac cannot switch the power adapter off"
        }
    }
}

final class ChargeController {
    private enum ChargeKeys { case chte, ch0bc }
    private enum AdapterKey { case chie, ch0i, none }

    private let smc: SMC
    private let chargeKeys: ChargeKeys
    private let adapterKey: AdapterKey
    let supportsLED: Bool

    var supportsAdapterControl: Bool { adapterKey != .none }

    init() throws {
        smc = try SMC()
        if smc.has("CHTE") {
            chargeKeys = .chte
        } else if smc.has("CH0B") && smc.has("CH0C") {
            chargeKeys = .ch0bc
        } else {
            throw ControlError.unsupported
        }
        if smc.has("CHIE") {
            adapterKey = .chie
        } else if smc.has("CH0I") {
            adapterKey = .ch0i
        } else {
            adapterKey = .none
        }
        supportsLED = smc.has("ACLC")
    }

    func setCharging(allowed: Bool) throws {
        switch chargeKeys {
        case .chte:
            try smc.write("CHTE", allowed ? [0, 0, 0, 0] : [1, 0, 0, 0])
        case .ch0bc:
            try smc.write("CH0B", [allowed ? 0 : 2])
            try smc.write("CH0C", [allowed ? 0 : 2])
        }
    }

    func setAdapter(enabled: Bool) throws {
        switch adapterKey {
        case .chie: try smc.write("CHIE", [enabled ? 0x00 : 0x08])
        case .ch0i: try smc.write("CH0I", [enabled ? 0x00 : 0x01])
        case .none: if !enabled { throw ControlError.noAdapterControl }
        }
    }

    func setLED(_ color: LEDColor) throws {
        guard supportsLED else { return }
        try smc.write("ACLC", [color.smcValue])
    }

    func describe() -> String {
        ["CHTE", "CH0B", "CH0C", "CHIE", "CH0I", "ACLC"].compactMap { key in
            guard let bytes = try? smc.read(key) else { return nil }
            return "\(key)=" + bytes.map { String(format: "%02x", $0) }.joined()
        }.joined(separator: " ")
    }
}

extension LEDColor {
    var smcValue: UInt8 {
        switch self {
        case .system: return 0
        case .off: return 1
        case .green: return 3
        case .orange: return 4
        }
    }
}
