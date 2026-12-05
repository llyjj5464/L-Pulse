// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

public final class FanFeature {
    private let fanCount: Int
    private let monitor: FanMonitor

    public init() {
        #if DEBUG
        // 无风扇机器上预览风扇页：`LPULSE_FAKE_FANS=2 .build/debug/L-Pulse`
        if let raw = ProcessInfo.processInfo.environment["LPULSE_FAKE_FANS"],
           let count = Int(raw), count > 0 {
            fanCount = count
            monitor = FanMonitor(fanCount: count, fake: true)
            return
        }
        #endif
        let count = FanMonitor.detectFanCount()
        fanCount = count
        monitor = FanMonitor(fanCount: count, fake: false)
    }

    /// 机器是否带风扇；无风扇机型（如 MacBook Air）宿主不应展示风扇页签。
    public var hasFans: Bool { fanCount > 0 }

    public func start() {
        monitor.start()
    }

    /// 停止采样。浮窗收起或停在其他页签时由宿主调用。
    public func stop() {
        monitor.stop()
    }

    public func makeContentView() -> AnyView {
        AnyView(FanView(monitor: monitor))
    }

    #if DEBUG
    public static func runSelfChecks() {
        assert(SMC.fourCharCode("F0Ac") == 0x46304163)
        assert(SMC.fourCharCode("FNum") == 0x464E756D)
        // fpe2：14.2 定点大端，0x0B80 = 2944 / 4 = 736
        assert(SMCValue.decode(bytes: [0x0B, 0x80], type: SMCValue.fpe2Type) == 736)
        // flt ：小端 float
        let bits = Float(1234.5).bitPattern
        let fltBytes = [
            UInt8(bits & 0xFF),
            UInt8((bits >> 8) & 0xFF),
            UInt8((bits >> 16) & 0xFF),
            UInt8((bits >> 24) & 0xFF)
        ]
        assert(SMCValue.decode(bytes: fltBytes, type: SMCValue.floatType) == 1234.5)
        assert(SMCValue.decode(bytes: [7], type: SMCValue.uint8Type) == 7)
        // 字节数不足或未知类型返回 nil
        assert(SMCValue.decode(bytes: [0x0B, 0x80], type: SMCValue.floatType) == nil)
        assert(SMCValue.decode(bytes: [1, 2, 3, 4], type: 0) == nil)
    }
    #endif
}
