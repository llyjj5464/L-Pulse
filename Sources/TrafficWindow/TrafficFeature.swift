// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import Combine
import ProcessKit
import SwiftUI

public final class TrafficFeature {
    private let monitor = TrafficMonitor()
    private var cancellable: AnyCancellable?

    public var onRatesChange: ((String, String) -> Void)?

    public init() {}

    public func start() {
        // 性能二分用：LPULSE_NO_TRAFFIC=1 时整个流量定时器都不跑（菜单栏静止）
        #if DEBUG
        if ProcessInfo.processInfo.environment["LPULSE_NO_TRAFFIC"] == "1" { return }
        #endif
        guard cancellable == nil else { return }
        cancellable = monitor.$totalDownload
            .combineLatest(monitor.$totalUpload)
            .sink { [weak self] download, upload in
                self?.onRatesChange?(
                    SpeedFormatter.string(download),
                    SpeedFormatter.string(upload)
                )
            }
        monitor.start()
    }

    /// 每进程 nettop 采样按需启停（浮窗可见且停在网络页时才开）。
    public func setPerProcessSamplingEnabled(_ enabled: Bool) {
        monitor.setPerProcessSamplingEnabled(enabled)
    }

    public func makeContentView() -> AnyView {
        AnyView(ContentView(monitor: monitor))
    }

    #if DEBUG
    public static func runSelfChecks() {
        // 表头里的列序可能随系统版本变化，解析按列名定位；改了 -J 的列不必同步改下标
        let sample = NettopParser.parse(",bytes_in,bytes_out,\nGoogle Chrome.123,100,50,\n")
        assert(sample.count == 1 && sample[0].pid == 123 && sample[0].bytesIn == 100 && sample[0].bytesOut == 50)
        assert(NettopParser.parse(",bytes_out,bytes_in,\nGoogle Chrome.123,100,50,\n").first?.bytesIn == 50)

        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["30"]
        try! sleeper.run()
        let pid = Int(sleeper.processIdentifier)
        let path = ProcessActions.executablePath(pid: pid)
        assert(path?.hasSuffix("/sleep") ?? false)
        assert(ProcessActions.terminate(pid: pid, name: "sleep") == nil)
        sleeper.waitUntilExit()
        assert(sleeper.terminationReason == .uncaughtSignal)
    }
    #endif
}
