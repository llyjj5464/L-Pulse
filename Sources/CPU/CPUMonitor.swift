// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Combine
import Darwin
import Foundation
import ProcessKit

struct CPUProcessUsage: Identifiable {
    let id: Int
    let name: String
    let icon: NSImage?
    let usage: Double
}

enum CPUClock {
    /// pti_total_user/system 的单位是本机 mach 时基 ticks，按 timebase 换算每秒 ticks。
    /// shortcut: 若未来系统改用固定纳秒返回，timebase 换算仍自动正确，无需升级
    static let ticksPerSecond: Double = {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return 1e9 * Double(timebase.denom) / Double(timebase.numer)
    }()
}

struct CoreCPUTicks {
    let user: UInt64
    let system: UInt64
    let idle: UInt64
    let nice: UInt64
}

enum CPUUsageCalculator {
    static func usages(current: [CoreCPUTicks], previous: [CoreCPUTicks]) -> [Double] {
        guard current.count == previous.count else { return [] }
        return zip(current, previous).map { core, old in
            let user = core.user >= old.user ? core.user - old.user : 0
            let system = core.system >= old.system ? core.system - old.system : 0
            let idle = core.idle >= old.idle ? core.idle - old.idle : 0
            let nice = core.nice >= old.nice ? core.nice - old.nice : 0
            let total = user + system + idle + nice
            guard total > 0 else { return 0 }
            return Double(user + system + nice) / Double(total)
        }
    }

    /// 整机占用率：全部核心的忙碌时间之和 / 时间之和。
    /// Apple Silicon 大小核频率和 tick 口径不同，逐核等权平均不等于整机占用率。
    static func totalUsage(current: [CoreCPUTicks], previous: [CoreCPUTicks]) -> Double {
        guard current.count == previous.count, !current.isEmpty else { return 0 }
        var busy: UInt64 = 0
        var total: UInt64 = 0
        for (core, old) in zip(current, previous) {
            let user = core.user >= old.user ? core.user - old.user : 0
            let system = core.system >= old.system ? core.system - old.system : 0
            let idle = core.idle >= old.idle ? core.idle - old.idle : 0
            let nice = core.nice >= old.nice ? core.nice - old.nice : 0
            busy += user + system + nice
            total += user + system + idle + nice
        }
        guard total > 0 else { return 0 }
        return Double(busy) / Double(total)
    }
}

final class CPUMonitor: ObservableObject {
    @Published private(set) var totalUsage = 0.0
    @Published private(set) var coreUsages: [Double] = []
    @Published private(set) var topProcesses: [CPUProcessUsage] = []
    @Published private(set) var errorMessage: String?

    private let queue = DispatchQueue(label: "LPulse.CPU.sampling")
    private var timer: Timer?
    private var isSampling = false
    private var previousTicks: [CoreCPUTicks] = []
    private var previousProcessTicks: [Int: UInt64] = [:]
    private var lastSampleDate: Date?

    func start() {
        guard timer == nil else { return }
        refresh()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// 停止采样。浮窗收起或停在其他页签时由宿主调用；再次 start() 会立即补一次采样。
    /// 停止期间 `previousProcessTicks` / `previousTicks` 保留，恢复后首帧的差值按整段间隔摊平。
    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        guard !isSampling else { return }
        isSampling = true
        queue.async { [weak self] in
            do {
                let ticks = try CPUSampler.sample()
                let processSamples = ProcessActions.sampleProcesses()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.coreUsages = CPUUsageCalculator.usages(current: ticks, previous: self.previousTicks)
                    self.totalUsage = CPUUsageCalculator.totalUsage(current: ticks, previous: self.previousTicks)
                    self.previousTicks = ticks
                    self.updateProcessUsages(processSamples)
                    self.errorMessage = nil
                    self.isSampling = false
                }
            } catch {
                DispatchQueue.main.async {
                    self?.errorMessage = error.localizedDescription
                    self?.isSampling = false
                }
            }
        }
    }

    private func updateProcessUsages(_ samples: [ProcessSampleEntry]) {
        let now = Date()
        let interval = lastSampleDate.map { now.timeIntervalSince($0) } ?? 0
        var currentTicks: [Int: UInt64] = [:]
        var usages: [(pid: Int, name: String, usage: Double)] = []

        for sample in samples {
            currentTicks[sample.pid] = sample.cpuTicks
            // 计数器会重置：cpuTicks < previous 时当 0 处理
            guard interval > 0, let previous = previousProcessTicks[sample.pid], sample.cpuTicks > previous else { continue }
            let fraction = Double(sample.cpuTicks - previous) / (interval * CPUClock.ticksPerSecond)
            guard fraction > 0.001 else { continue }
            usages.append((pid: sample.pid, name: sample.name, usage: fraction))
        }

        // 先排序取前 5，再解析应用名和图标：NSRunningApplication.icon 不便宜
        topProcesses = usages.sorted { $0.usage > $1.usage }.prefix(5).map { entry in
            let application = NSRunningApplication(processIdentifier: pid_t(entry.pid))
            return CPUProcessUsage(
                id: entry.pid,
                name: application?.localizedName ?? (entry.name.isEmpty ? "进程 \(entry.pid)" : entry.name),
                icon: application?.icon,
                usage: entry.usage
            )
        }
        previousProcessTicks = currentTicks
        lastSampleDate = now
    }

    func terminate(_ process: CPUProcessUsage) -> String? {
        let message = ProcessActions.terminate(pid: process.id, name: process.name)
        if message == nil {
            topProcesses.removeAll { $0.id == process.id }
        }
        return message
    }

    deinit {
        timer?.invalidate()
    }
}

enum CPUSampler {
    static func sample() throws -> [CoreCPUTicks] {
        var coreCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &coreCount,
            &info,
            &infoCount
        )
        guard result == KERN_SUCCESS, let info else {
            throw NSError(
                domain: "LPulse.CPU",
                code: Int(result),
                userInfo: [NSLocalizedDescriptionKey: "CPU 采样失败：\(String(cString: mach_error_string(result)))"]
            )
        }
        defer {
            _ = vm_deallocate(
                mach_task_self_,
                vm_address_t(UInt(bitPattern: info)),
                vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            )
        }

        return (0..<Int(coreCount)).map { core in
            let base = core * Int(CPU_STATE_MAX)
            return CoreCPUTicks(
                user: UInt64(info[base + Int(CPU_STATE_USER)]),
                system: UInt64(info[base + Int(CPU_STATE_SYSTEM)]),
                idle: UInt64(info[base + Int(CPU_STATE_IDLE)]),
                nice: UInt64(info[base + Int(CPU_STATE_NICE)])
            )
        }
    }
}
