// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import IOKit

/// SMC 只读访问：读风扇数量（FNum）、实际转速（FnAc）、最大转速（FnMx）。
/// SMCKeyData 的字段布局与 AppleSMC 内核接口是契约，勿增删字段或调整顺序。
final class SMC {
    enum SMCError: LocalizedError {
        case serviceUnavailable
        case connectionFailed(kern_return_t)
        case callFailed(kern_return_t)
        case keyFailed(String, UInt8)
        case unsupportedType(String)

        var errorDescription: String? {
            switch self {
            case .serviceUnavailable:
                "未找到 SMC 服务"
            case .connectionFailed(let code):
                "SMC 连接失败（\(code)）"
            case .callFailed(let code):
                "SMC 调用失败（\(code)）"
            case .keyFailed(let key, let result):
                "读取 SMC 键 \(key) 失败（\(result)）"
            case .unsupportedType(let key):
                "SMC 键 \(key) 的数据类型不支持"
            }
        }
    }

    typealias SMCBytes = (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    )

    struct SMCVersion {
        var major: UInt8 = 0
        var minor: UInt8 = 0
        var build: UInt8 = 0
        var reserved: UInt8 = 0
        var release: UInt16 = 0
    }

    struct SMCPLimitData {
        var version: UInt16 = 0
        var length: UInt16 = 0
        var cpuPLimit: UInt32 = 0
        var gpuPLimit: UInt32 = 0
        var memPLimit: UInt32 = 0
    }

    struct SMCKeyInfoData {
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var dataAttributes: UInt8 = 0
    }

    struct SMCKeyData {
        var key: UInt32 = 0
        var vers = SMCVersion()
        var pLimitData = SMCPLimitData()
        var keyInfo = SMCKeyInfoData()
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: SMCBytes = (
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        )
    }

    private static let kernelIndex: UInt32 = 2
    private static let commandReadKey: UInt8 = 5
    private static let commandGetKeyInfo: UInt8 = 9

    private var connection: io_connect_t = 0

    init() throws {
        #if arch(arm64)
        let serviceName = "AppleSMCKeysEndpoint"
        #else
        let serviceName = "AppleSMC"
        #endif
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(serviceName))
        guard service != 0 else { throw SMCError.serviceUnavailable }
        defer { IOObjectRelease(service) }
        let result = IOServiceOpen(service, mach_task_self_, 0, &connection)
        guard result == KERN_SUCCESS else { throw SMCError.connectionFailed(result) }
    }

    deinit {
        if connection != 0 {
            IOServiceClose(connection)
        }
    }

    /// 风扇数量；无风扇或读取失败时返回 0。
    func fanCount() -> Int {
        (try? readValue(key: "FNum")).map(Int.init) ?? 0
    }

    /// 第 index 个风扇的某个键值（"Ac" 实际转速、"Mx" 最大转速）；失败返回 nil。
    func fanValue(_ index: Int, suffix: String) -> Double? {
        try? readValue(key: "F\(index)\(suffix)")
    }

    static func fourCharCode(_ string: String) -> UInt32 {
        string.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private func readValue(key: String) throws -> Double {
        let keyCode = Self.fourCharCode(key)

        var infoInput = SMCKeyData()
        infoInput.key = keyCode
        infoInput.data8 = Self.commandGetKeyInfo
        let info = try call(infoInput, key: key)

        var readInput = SMCKeyData()
        readInput.key = keyCode
        readInput.data8 = Self.commandReadKey
        readInput.keyInfo.dataSize = info.keyInfo.dataSize
        let output = try call(readInput, key: key)

        var bytes = output.bytes
        let array = withUnsafeBytes(of: &bytes) { Array($0) }
        guard let value = SMCValue.decode(bytes: array, type: info.keyInfo.dataType) else {
            throw SMCError.unsupportedType(key)
        }
        return value
    }

    private func call(_ input: SMCKeyData, key: String) throws -> SMCKeyData {
        var input = input
        var output = SMCKeyData()
        var outputSize = MemoryLayout<SMCKeyData>.stride
        let result = IOConnectCallStructMethod(
            connection,
            Self.kernelIndex,
            &input,
            MemoryLayout<SMCKeyData>.stride,
            &output,
            &outputSize
        )
        guard result == KERN_SUCCESS else { throw SMCError.callFailed(result) }
        guard output.result == 0 else { throw SMCError.keyFailed(key, output.result) }
        return output
    }
}

/// SMC 数据解码：风扇转速在 Apple Silicon 上是 `flt `（小端 float），Intel 上是 `fpe2`（14.2 定点大端）。
enum SMCValue {
    static let floatType = SMC.fourCharCode("flt ")
    static let fpe2Type = SMC.fourCharCode("fpe2")
    static let uint8Type = SMC.fourCharCode("ui8 ")

    static func decode(bytes: [UInt8], type: UInt32) -> Double? {
        switch type {
        case floatType where bytes.count >= 4:
            let raw = UInt32(bytes[0])
                | UInt32(bytes[1]) << 8
                | UInt32(bytes[2]) << 16
                | UInt32(bytes[3]) << 24
            return Double(Float(bitPattern: raw))
        case fpe2Type where bytes.count >= 2:
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1])) / 4
        case uint8Type where !bytes.isEmpty:
            return Double(bytes[0])
        default:
            return nil
        }
    }
}
