// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Combine
import Darwin
import Foundation
import ProcessKit

struct ProcessSample {
    let pid: Int
    let name: String
    let bytesIn: UInt64
    let bytesOut: UInt64
}

struct ProcessTraffic: Identifiable {
    let id: Int
    let name: String
    let icon: NSImage?
    let download: UInt64
    let upload: UInt64

    var total: UInt64 { download + upload }
}

/// 速率 = 相邻两次累计值之差 ÷ 实际间隔。纯函数，便于单测。
enum TrafficRateCalculator {
    struct Rate: Equatable {
        let download: UInt64
        let upload: UInt64

        var total: UInt64 { download + upload }
    }

    /// 首帧没有前一帧（interval 为 0），不产生速率，返回 nil。
    /// 计数器回退（接口复位 / 进程重启）时本次差值按 0 处理，不能算出巨大值。
    static func rate(current: ProcessSample, previous: ProcessSample, interval: TimeInterval) -> Rate? {
        guard interval > 0 else { return nil }
        let received = current.bytesIn >= previous.bytesIn ? current.bytesIn - previous.bytesIn : 0
        let sent = current.bytesOut >= previous.bytesOut ? current.bytesOut - previous.bytesOut : 0
        guard received > 0 || sent > 0 else { return nil }
        return Rate(download: perSecond(received, interval), upload: perSecond(sent, interval))
    }

    private static func perSecond(_ bytes: UInt64, _ interval: TimeInterval) -> UInt64 {
        UInt64((Double(bytes) / interval).rounded())
    }
}

/// 网络流量监视器，两条通路分工：
///
/// - **总速率（菜单栏 + 浮窗顶部）**：`sysctl(NET_RT_IFLIST2)` 读网卡字节计数器。
///   一次系统调用接近零成本，可以常驻 0.5s 一轮。以前这里也用 nettop——
///   nettop 每次启动约 0.07s CPU，0.5s 一轮意味着空闲常驻 ~15% CPU；
///   而常驻流式 nettop 更糟（实测 140%+），它会对全部连接做持续统计。
/// - **每进程速率（浮窗 top 5）**：只有 nettop 能给。spawn 成本高，
///   所以只在浮窗可见且停在网络页时以 1s 一轮运行，浮窗收起即停。
final class TrafficMonitor: ObservableObject {
    @Published private(set) var processes: [ProcessTraffic] = []
    @Published private(set) var totalDownload: UInt64 = 0
    @Published private(set) var totalUpload: UInt64 = 0
    @Published private(set) var errorMessage: String?

    private let queue = DispatchQueue(label: "TrafficWindow.sampling")
    private var interfaceTimer: Timer?
    private var processTimer: Timer?
    private var isSampling = false
    private var previousCounters: InterfaceTrafficSampler.Counters?
    private var previousCountersDate: Date?
    private var previousSamples: [Int: ProcessSample] = [:]
    private var lastSampleDate: Date?

    /// 总速率采样：常驻，菜单栏靠它。
    func start() {
        guard interfaceTimer == nil else { return }
        refreshCounters()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.refreshCounters()
        }
        RunLoop.main.add(timer, forMode: .common)
        interfaceTimer = timer
    }

    /// 每进程采样：浮窗可见且停在网络页时才开。
    func setPerProcessSamplingEnabled(_ enabled: Bool) {
        if enabled {
            guard processTimer == nil else { return }
            refreshProcesses()
            let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                self?.refreshProcesses()
            }
            RunLoop.main.add(timer, forMode: .common)
            processTimer = timer
        } else {
            processTimer?.invalidate()
            processTimer = nil
        }
    }

    // MARK: 总速率（sysctl）

    private func refreshCounters() {
        guard !isSampling else { return }
        isSampling = true
        queue.async { [weak self] in
            let counters = InterfaceTrafficSampler.counters()
            DispatchQueue.main.async {
                self?.updateCounters(counters)
                self?.isSampling = false
            }
        }
    }

    private func updateCounters(_ counters: InterfaceTrafficSampler.Counters?) {
        guard let counters else {
            errorMessage = errorMessage ?? "无法读取网卡流量计数（sysctl NET_RT_IFLIST2）"
            isSampling = false
            return
        }
        let now = Date()
        let interval = previousCountersDate.map { now.timeIntervalSince($0) } ?? 0
        if let previous = previousCounters, interval > 0 {
            let rate = TrafficRateCalculator.rate(
                current: ProcessSample(pid: 0, name: "", bytesIn: counters.bytesIn, bytesOut: counters.bytesOut),
                previous: ProcessSample(pid: 0, name: "", bytesIn: previous.bytesIn, bytesOut: previous.bytesOut),
                interval: interval)
            // 网络静默（差值为 0）时归零，不能停留在上一轮的旧速率
            totalDownload = rate?.download ?? 0
            totalUpload = rate?.upload ?? 0
        }
        previousCounters = counters
        previousCountersDate = now
        isSampling = false
    }

    // MARK: 每进程速率（nettop）

    private func refreshProcesses() {
        guard !isSampling else { return }
        isSampling = true
        queue.async { [weak self] in
            do {
                let samples = try NettopSampler.sample()
                DispatchQueue.main.async {
                    self?.update(samples)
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

    private func update(_ samples: [ProcessSample]) {
        let now = Date()
        let interval = lastSampleDate.map { now.timeIntervalSince($0) } ?? 0
        var currentSamples: [Int: ProcessSample] = [:]
        var ranked: [(sample: ProcessSample, rate: TrafficRateCalculator.Rate)] = []

        for sample in samples {
            currentSamples[sample.pid] = sample
            guard let previous = previousSamples[sample.pid],
                  let rate = TrafficRateCalculator.rate(current: sample, previous: previous, interval: interval) else { continue }
            ranked.append((sample, rate))
        }

        ranked.sort { $0.rate.total > $1.rate.total }
        // 先排序取前 5，再解析应用名和图标：NSRunningApplication.icon 不便宜，
        // 不值得为最终不显示的进程各取一次。
        processes = ranked.prefix(5).map { entry in
            let application = NSRunningApplication(processIdentifier: pid_t(entry.sample.pid))
            return ProcessTraffic(
                id: entry.sample.pid,
                name: application?.localizedName ?? entry.sample.name,
                icon: application?.icon,
                download: entry.rate.download,
                upload: entry.rate.upload
            )
        }
        previousSamples = currentSamples
        lastSampleDate = now
        errorMessage = nil
    }

    func terminate(_ process: ProcessTraffic) -> String? {
        let message = ProcessActions.terminate(pid: process.id, name: process.name)
        if message == nil {
            processes.removeAll { $0.id == process.id }
        }
        return message
    }

    deinit {
        interfaceTimer?.invalidate()
        processTimer?.invalidate()
    }
}

private enum NettopSampler {
    /// `-n` 关闭地址到域名的反解析。nettop 默认会为每个连接做反解析，单次采样要等约 5 秒；
    /// `-J bytes_in,bytes_out` 的输出里根本没有地址列，关掉它单次采样只要约 0.03 秒。
    static let arguments = ["-n", "-P", "-x", "-L", "1", "-J", "bytes_in,bytes_out"]

    static func sample() throws -> [ProcessSample] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = arguments

        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let errorData = errors.fileHandleForReading.readDataToEndOfFile()
            let detail = String(data: errorData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw NSError(
                domain: "TrafficWindow",
                code: Int(process.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: detail.isEmpty ? "nettop 执行失败" : detail]
            )
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw NSError(
                domain: "TrafficWindow",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "无法解析 nettop 输出"]
            )
        }
        // 表头里找不到需要的列，说明 nettop 的输出格式变了；明确报错，不要静默显示成"暂无网络活动"
        guard NettopParser.columnIndices(in: text) != nil else {
            throw NSError(
                domain: "TrafficWindow",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "nettop 输出格式与预期不符（找不到 bytes_in / bytes_out 列），请更新 L-Pulse"]
            )
        }
        return NettopParser.parse(text)
    }
}

enum NettopParser {
    /// 表头里 bytes_in / bytes_out 的列下标。
    struct ColumnIndices: Equatable {
        let bytesIn: Int
        let bytesOut: Int
    }

    /// 按表头列名定位下标。nettop 帮助写明 `-J` 的列序可能在后续版本变化，
    /// 按"倒数第几列"取值一旦系统升级就会静默算出错速率。
    static func columnIndices(in text: String) -> ColumnIndices? {
        guard let headerLine = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first else {
            return nil
        }
        let names = fields(headerLine)
        guard let bytesIn = names.firstIndex(of: "bytes_in"),
              let bytesOut = names.firstIndex(of: "bytes_out") else { return nil }
        return ColumnIndices(bytesIn: bytesIn, bytesOut: bytesOut)
    }

    static func parse(_ text: String) -> [ProcessSample] {
        guard let columns = columnIndices(in: text) else { return [] }
        var samples: [ProcessSample] = []
        // 首行是表头，跳过
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).dropFirst() {
            let fields = fields(line)
            guard fields.count > max(columns.bytesIn, columns.bytesOut) else { continue }
            let identifier = fields[0]
            guard let dot = identifier.lastIndex(of: "."),
                  let pid = Int(identifier[identifier.index(after: dot)...]),
                  let bytesIn = UInt64(fields[columns.bytesIn]),
                  let bytesOut = UInt64(fields[columns.bytesOut]) else { continue }
            let name = String(identifier[..<dot])
            guard !name.isEmpty else { continue }
            samples.append(ProcessSample(pid: pid, name: name, bytesIn: bytesIn, bytesOut: bytesOut))
        }
        return samples
    }

    private static func fields(_ line: Substring) -> [Substring] {
        line.split(separator: ",", omittingEmptySubsequences: false)
    }
}

/// 网卡字节计数器：`sysctl(CTL_NET / PF_ROUTE / NET_RT_IFLIST2)` 一次调用返回所有
/// 接口的 `if_msghdr2`，其中 `if_data64.ifi_ibytes / ifi_obytes` 是开机以来的累计值。
/// 汇总所有非回环接口，速率由 TrafficRateCalculator 按差值 ÷ 实际间隔计算。
enum InterfaceTrafficSampler {
    struct Counters: Equatable {
        let bytesIn: UInt64
        let bytesOut: UInt64
    }

    static func counters() -> Counters? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length: Int = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return nil }

        var bytesIn: UInt64 = 0
        var bytesOut: UInt64 = 0
        var offset = 0
        buffer.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            while offset + 4 <= length {
                // 通用 msghdr 头：u_short msglen, u_char version, u_char type
                let msglen = raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self)
                guard msglen >= 4, Int(msglen) <= length - offset else { break }
                let type = raw.loadUnaligned(fromByteOffset: offset + 3, as: UInt8.self)
                // 同一列表里还混着 RTM_NEWADDR 等更短的消息，按 msglen 跳过而不是中断
                if type == UInt8(RTM_IFINFO2), Int(msglen) >= MemoryLayout<if_msghdr2>.size {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if !isLoopback(flags: message.ifm_flags) {
                        bytesIn &+= message.ifm_data.ifi_ibytes
                        bytesOut &+= message.ifm_data.ifi_obytes
                    }
                }
                offset += Int(msglen)
            }
        }
        guard bytesIn > 0 || bytesOut > 0 else { return nil }
        return Counters(bytesIn: bytesIn, bytesOut: bytesOut)
    }

    static func isLoopback(flags: Int32) -> Bool {
        (UInt32(truncatingIfNeeded: flags) & UInt32(truncatingIfNeeded: IFF_LOOPBACK)) != 0
    }
}
