// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import PanelUI
import ProcessKit
import SwiftUI

struct ContentView: View {
    @ObservedObject var monitor: TrafficMonitor

    var body: some View {
        // 同名进程（如两个 opencode）的行要显示 PID 才能区分
        let duplicated = duplicatedProcessNames(monitor.processes.map(\.name))
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                SpeedView(title: "下载", symbol: "arrow.down", value: monitor.totalDownload, color: .indigo)
                    .frame(maxWidth: .infinity, alignment: .leading)
                SpeedView(title: "上传", symbol: "arrow.up", value: monitor.totalUpload, color: .orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 2)

            if let errorMessage = monitor.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(3)
            } else if monitor.processes.isEmpty {
                Spacer()
                Label("暂无网络活动", systemImage: "network")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                VStack(spacing: 2) {
                    ForEach(monitor.processes) { process in
                        ProcessRow(process: process, showsPID: duplicated.contains(process.name))
                            .processRowStyle()
                            .contextMenu {
                                // 上下文菜单约定：取不到可执行文件路径时整项隐藏，不用禁用态
                                if ProcessActions.executablePath(pid: process.id) != nil {
                                    Button("在访达中显示") {
                                        if let message = ProcessActions.revealInFinder(pid: process.id, name: process.name) {
                                            ProcessActions.showAlert(title: "无法在访达中显示", message: message)
                                        }
                                    }
                                }

                                Button("结束进程…", role: .destructive) {
                                    confirmTermination(process)
                                }
                            }
                            .help("右键可在访达中显示或结束 \(process.name)")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func confirmTermination(_ process: ProcessTraffic) {
        guard ProcessActions.confirmTermination(name: process.name, pid: process.id) else { return }
        if let message = monitor.terminate(process) {
            ProcessActions.showAlert(title: "无法结束进程", message: message)
        }
    }
}

private struct SpeedView: View {
    let title: String
    let symbol: String
    let value: UInt64
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .frame(width: 12, height: 12)
                Text(title)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(color)
            .frame(height: 14)
            MetricValue(text: SpeedFormatter.string(value))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title)速率 \(SpeedFormatter.string(value))")
    }
}

private struct ProcessRow: View {
    let process: ProcessTraffic
    let showsPID: Bool

    var body: some View {
        HStack(spacing: 9) {
            ProcessIcon(icon: process.icon)

            ProcessTitle(name: process.name, pid: process.id, showsPID: showsPID)

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 1) {
                ProcessSpeed(symbol: "arrow.down", value: process.download, color: .indigo)
                ProcessSpeed(symbol: "arrow.up", value: process.upload, color: .orange)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(process.name)，进程号 \(process.id)，下载 \(SpeedFormatter.string(process.download))，上传 \(SpeedFormatter.string(process.upload))")
    }
}

private struct ProcessSpeed: View {
    let symbol: String
    let value: UInt64
    let color: Color

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .foregroundStyle(color)
            Text(SpeedFormatter.string(value))
                .foregroundStyle(.primary)
        }
        .font(.system(size: 11, weight: .medium, design: .rounded))
        .monospacedDigit()
    }
}

enum SpeedFormatter {
    static func string(_ bytesPerSecond: UInt64) -> String {
        let value = Int64(min(bytesPerSecond, UInt64(Int64.max)))
        return ByteCountFormatter.string(fromByteCount: value, countStyle: .file) + "/s"
    }
}
