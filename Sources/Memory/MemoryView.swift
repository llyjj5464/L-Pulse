// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import PanelUI
import ProcessKit
import SwiftUI

struct MemoryView: View {
    @ObservedObject var monitor: MemoryMonitor

    var body: some View {
        ScrollView {
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var content: some View {
        // 同名进程（如两个 opencode）的行要显示 PID 才能区分
        let duplicated = duplicatedProcessNames(monitor.topProcesses.map(\.name))
        VStack(alignment: .leading, spacing: 12) {
            if let snapshot = monitor.snapshot {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("已使用")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        MetricValue(text: PercentFormatter.string(snapshot.usage))
                    }
                    Spacer()
                    Text("共 \(MemoryFormatter.string(snapshot.total))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // 内存构成条：配色与网络页错开（indigo/orange 在网络页表示下行/上行），
                // 同一个颜色不在两种含义间复用
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        segment(snapshot.app, of: snapshot.total, color: .blue, in: geo.size.width - 6)
                        segment(snapshot.wired, of: snapshot.total, color: .purple, in: geo.size.width - 6)
                        segment(snapshot.compressed, of: snapshot.total, color: .pink, in: geo.size.width - 6)
                        Capsule()
                            .fill(.green)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 6)
                .animation(reduceMotionEnabled() ? nil : .easeInOut(duration: 0.35), value: snapshot.usage)

                VStack(spacing: 10) {
                    MemoryRow(title: "应用内存", value: snapshot.app, color: .blue)
                    MemoryRow(title: "联动内存", value: snapshot.wired, color: .purple)
                    MemoryRow(title: "压缩内存", value: snapshot.compressed, color: .pink)
                    MemoryRow(title: "可用内存", value: snapshot.available, color: .green)
                }
                .padding(.top, 4)

                if !monitor.topProcesses.isEmpty {
                    Text("占用最高进程")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    VStack(spacing: 2) {
                        ForEach(monitor.topProcesses) { process in
                            MemoryProcessRow(process: process, showsPID: duplicated.contains(process.name))
                                .processRowStyle()
                                .contextMenu {
                                    // 上下文菜单约定：不可用的项直接隐藏，不用禁用态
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
            } else if let errorMessage = monitor.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else {
                Spacer()
                Label("正在采样…", systemImage: "memorychip")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func confirmTermination(_ process: MemoryProcessUsage) {
        guard ProcessActions.confirmTermination(name: process.name, pid: process.id) else { return }
        if let message = monitor.terminate(process) {
            ProcessActions.showAlert(title: "无法结束进程", message: message)
        }
    }

    @ViewBuilder
    private func segment(_ value: UInt64, of total: UInt64, color: Color, in width: CGFloat) -> some View {
        Capsule()
            .fill(color)
            .frame(width: segmentWidth(value, of: total, in: width))
    }

    private func segmentWidth(_ value: UInt64, of total: UInt64, in width: CGFloat) -> CGFloat {
        guard total > 0 else { return 0 }
        let fraction = min(max(Double(value) / Double(total), 0), 1)
        return CGFloat(fraction) * width
    }
}

private struct MemoryProcessRow: View {
    let process: MemoryProcessUsage
    let showsPID: Bool

    var body: some View {
        HStack(spacing: 9) {
            ProcessIcon(icon: process.icon)

            ProcessTitle(name: process.name, pid: process.id, showsPID: showsPID)

            Spacer(minLength: 4)

            Text(MemoryFormatter.string(process.bytes))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(process.name)，进程号 \(process.id)，占用 \(MemoryFormatter.string(process.bytes))")
    }
}

private struct MemoryRow: View {
    let title: String
    let value: UInt64
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(MemoryFormatter.string(value))
                .monospacedDigit()
        }
        .font(.system(size: 12, weight: .medium))
    }
}

/// 与网络页保持同一口径（.file，1000 进制）：
/// 同一个"MB"在两页里不再一个是 1000 进制、一个是 1024 进制。
private enum MemoryFormatter {
    static func string(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(min(bytes, UInt64(Int64.max))), countStyle: .file)
    }
}
