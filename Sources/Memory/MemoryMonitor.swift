// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Combine
import Darwin
import Foundation
import ProcessKit

struct MemoryProcessUsage: Identifiable {
    let id: Int
    let name: String
    let icon: NSImage?
    let bytes: UInt64
}

struct MemorySnapshot {
    let total: UInt64
    let app: UInt64
    let wired: UInt64
    let compressed: UInt64

    var used: UInt64 { min(app + wired + compressed, total) }
    var available: UInt64 { total - used }
    var usage: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

enum MemoryCalculator {
    static func snapshot(
        totalBytes: UInt64,
        pageSize: UInt64,
        internalPages: UInt64,
        purgeablePages: UInt64,
        wiredPages: UInt64,
        compressorPages: UInt64
    ) -> MemorySnapshot {
        let appPages = internalPages >= purgeablePages ? internalPages - purgeablePages : 0
        return MemorySnapshot(
            total: totalBytes,
            app: appPages * pageSize,
            wired: wiredPages * pageSize,
            compressed: compressorPages * pageSize
        )
    }
}

final class MemoryMonitor: ObservableObject {
    @Published private(set) var snapshot: MemorySnapshot?
    @Published private(set) var topProcesses: [MemoryProcessUsage] = []
    @Published private(set) var errorMessage: String?

    private let queue = DispatchQueue(label: "LPulse.Memory.sampling")
    private var timer: Timer?
    private var isSampling = false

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
    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        guard !isSampling else { return }
        isSampling = true
        queue.async { [weak self] in
            do {
                let snapshot = try MemorySampler.sample()
                let processSamples = ProcessActions.sampleProcesses()
                DispatchQueue.main.async {
                    self?.snapshot = snapshot
                    self?.updateTopProcesses(processSamples)
                    self?.errorMessage = nil
                    self?.isSampling = false
                }
            } catch {
                DispatchQueue.main.async {
                    self?.errorMessage = error.localizedDescription
                    self?.isSampling = false
                }
            }
        }
    }

    private func updateTopProcesses(_ samples: [ProcessSampleEntry]) {
        topProcesses = samples
            .filter { $0.residentBytes > 0 }
            .sorted { $0.residentBytes > $1.residentBytes }
            .prefix(5)
            .map { sample in
                let application = NSRunningApplication(processIdentifier: pid_t(sample.pid))
                return MemoryProcessUsage(
                    id: sample.pid,
                    name: application?.localizedName ?? (sample.name.isEmpty ? "进程 \(sample.pid)" : sample.name),
                    icon: application?.icon,
                    bytes: sample.residentBytes
                )
            }
    }

    func terminate(_ process: MemoryProcessUsage) -> String? {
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

enum MemorySampler {
    static func sample() throws -> MemorySnapshot {
        var statistics = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &statistics) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            throw NSError(
                domain: "LPulse.Memory",
                code: Int(result),
                userInfo: [NSLocalizedDescriptionKey: "内存采样失败：\(String(cString: mach_error_string(result)))"]
            )
        }
        return MemoryCalculator.snapshot(
            totalBytes: ProcessInfo.processInfo.physicalMemory,
            pageSize: UInt64(vm_kernel_page_size),
            internalPages: UInt64(statistics.internal_page_count),
            purgeablePages: UInt64(statistics.purgeable_count),
            wiredPages: UInt64(statistics.wire_count),
            compressorPages: UInt64(statistics.compressor_page_count)
        )
    }
}
