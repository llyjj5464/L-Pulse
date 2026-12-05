// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import ProcessKit
import SwiftUI

public final class MemoryFeature {
    private let monitor = MemoryMonitor()

    public init() {}

    public func start() {
        monitor.start()
    }

    /// 停止采样。浮窗收起或停在其他页签时由宿主调用。
    public func stop() {
        monitor.stop()
    }

    public func makeContentView() -> AnyView {
        AnyView(MemoryView(monitor: monitor))
    }

    #if DEBUG
    public static func runSelfChecks() {
        let snapshot = MemoryCalculator.snapshot(
            totalBytes: 2_000,
            pageSize: 1,
            internalPages: 1_000,
            purgeablePages: 100,
            wiredPages: 200,
            compressorPages: 100
        )
        assert(snapshot.app == 900)
        assert(snapshot.used == 1_200)
        assert(snapshot.available == 800)
        assert(abs(snapshot.usage - 0.6) < 0.0001)

        let actual = try! MemorySampler.sample()
        assert(actual.total > 0 && actual.used > 0)
        assert(!ProcessActions.sampleProcesses().isEmpty)
    }
    #endif
}
