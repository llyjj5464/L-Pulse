// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import Combine
import Foundation

struct FanReading: Identifiable {
    let id: Int
    let rpm: Double
    let maxRPM: Double
}

final class FanMonitor: ObservableObject {
    @Published private(set) var fans: [FanReading] = []
    @Published private(set) var errorMessage: String?

    private let fanCount: Int
    /// DEBUG 预览用：生成模拟转速而非读 SMC。
    private let fake: Bool
    private let queue = DispatchQueue(label: "LPulse.Fan.sampling")
    private var timer: Timer?
    private var isSampling = false

    init(fanCount: Int, fake: Bool) {
        self.fanCount = fanCount
        self.fake = fake
    }

    /// 机器风扇数量；无风扇机型（如 MacBook Air）或 SMC 不可用时返回 0。
    static func detectFanCount() -> Int {
        guard let smc = try? SMC() else { return 0 }
        return smc.fanCount()
    }

    func start() {
        guard timer == nil, fanCount > 0 else { return }
        refresh()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// 停止采样。浮窗收起或停在其他页签时由宿主调用；再次 start() 会立即补一次采样。
    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        guard !isSampling else { return }
        isSampling = true
        queue.async { [weak self] in
            let result = Self.sample(fanCount: self?.fanCount ?? 0, fake: self?.fake ?? false)
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let fans):
                    self.fans = fans
                    self.errorMessage = nil
                case .failure(let error):
                    self.errorMessage = error.localizedDescription
                }
                self.isSampling = false
            }
        }
    }

    private static func sample(fanCount: Int, fake: Bool) -> Result<[FanReading], Error> {
        if fake {
            // 正弦波叠加随机抖动，模拟转速起伏
            let t = Date().timeIntervalSince1970
            let fans = (0..<fanCount).map { index in
                let base = 2200.0 + Double(index) * 600
                let rpm = base + sin(t / 3 + Double(index) * 1.7) * 700 + Double.random(in: -40...40)
                return FanReading(id: index, rpm: max(rpm, 0), maxRPM: 6000)
            }
            return .success(fans)
        }
        do {
            let smc = try SMC()
            var fans: [FanReading] = []
            for index in 0..<fanCount {
                guard let rpm = smc.fanValue(index, suffix: "Ac") else { continue }
                // 读不到最大转速时按 6000 RPM 估算，仅影响进度条比例
                let maxRPM = max(smc.fanValue(index, suffix: "Mx") ?? 6000, 1)
                fans.append(FanReading(id: index, rpm: rpm, maxRPM: maxRPM))
            }
            return .success(fans)
        } catch {
            return .failure(error)
        }
    }

    deinit {
        timer?.invalidate()
    }
}
