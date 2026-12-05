// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import PanelUI
import ProcessKit
import SwiftUI

struct CPUView: View {
    @ObservedObject var monitor: CPUMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("总占用")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    MetricValue(text: PercentFormatter.string(monitor.totalUsage))
                }
                Spacer()
                Text("\(monitor.coreUsages.count) 核")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            LoadBar(fraction: monitor.totalUsage, height: 10, tint: .indigo)

            if let errorMessage = monitor.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else if monitor.coreUsages.isEmpty {
                Spacer()
                Label("正在采样…", systemImage: "cpu")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.flexible()), GridItem(.flexible())],
                        spacing: 10
                    ) {
                        ForEach(Array(monitor.coreUsages.enumerated()), id: \.offset) { index, usage in
                            CoreUsageView(index: index, usage: usage)
                        }
                    }
                    .padding(.vertical, 2)

                    if !monitor.topProcesses.isEmpty {
                        Text("占用最高进程")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 6)

                        VStack(spacing: 2) {
                            ForEach(monitor.topProcesses) { process in
                                CPUProcessRow(process: process)
                                    .processRowStyle()
                                    .contextMenu {
                                        Button("在访达中显示") {
                                            if let message = ProcessActions.revealInFinder(pid: process.id, name: process.name) {
                                                ProcessActions.showAlert(title: "无法在访达中显示", message: message)
                                            }
                                        }
                                        .disabled(ProcessActions.executablePath(pid: process.id) == nil)

                                        Button("结束进程…", role: .destructive) {
                                            confirmTermination(process)
                                        }
                                    }
                                    .help("右键可在访达中显示或结束 \(process.name)")
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func confirmTermination(_ process: CPUProcessUsage) {
        guard ProcessActions.confirmTermination(name: process.name, pid: process.id) else { return }
        if let message = monitor.terminate(process) {
            ProcessActions.showAlert(title: "无法结束进程", message: message)
        }
    }
}

private struct CoreUsageView: View {
    let index: Int
    let usage: Double

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.indigo)
                    .frame(width: 6, height: 6)
                Text("CPU \(index + 1)")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(PercentFormatter.string(usage))
                    .monospacedDigit()
            }
            .font(.system(size: 10, weight: .medium))
            LoadBar(fraction: usage, tint: .indigo)
        }
    }
}

private struct CPUProcessRow: View {
    let process: CPUProcessUsage

    var body: some View {
        HStack(spacing: 9) {
            ProcessIcon(icon: process.icon)

            Text(process.name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 4)

            Text(PercentFormatter.string(process.usage))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.indigo)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(process.name)，占用 \(PercentFormatter.string(process.usage))")
    }
}
