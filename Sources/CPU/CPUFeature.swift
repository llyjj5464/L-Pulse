// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import ProcessKit
import SwiftUI

public final class CPUFeature {
    private let monitor = CPUMonitor()

    public init() {}

    public func start() {
        monitor.start()
    }

    /// 停止采样。浮窗收起或停在其他页签时由宿主调用。
    public func stop() {
        monitor.stop()
    }

    public func makeContentView() -> AnyView {
        AnyView(CPUView(monitor: monitor))
    }

    #if DEBUG
    public static func runSelfChecks() {
        let previous = [CoreCPUTicks(user: 100, system: 100, idle: 800, nice: 0)]
        let current = [CoreCPUTicks(user: 150, system: 150, idle: 850, nice: 0)]
        let usage = CPUUsageCalculator.usages(current: current, previous: previous)
        assert(usage.count == 1 && abs(usage[0] - 2.0 / 3.0) < 0.0001)
        assert(CPUUsageCalculator.usages(current: current, previous: []).isEmpty)
        assert(abs(CPUUsageCalculator.totalUsage(current: current, previous: previous) - 2.0 / 3.0) < 0.0001)
        assert(CPUUsageCalculator.totalUsage(current: current, previous: []) == 0)
        assert(try! CPUSampler.sample().isEmpty == false)
        assert(CPUClock.ticksPerSecond > 0)
        assert(!ProcessActions.sampleProcesses().isEmpty)
    }
    #endif
}
