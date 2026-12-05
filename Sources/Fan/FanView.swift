// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import PanelUI
import SwiftUI

struct FanView: View {
    @ObservedObject var monitor: FanMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("风扇转速")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(monitor.fans.count) 个风扇")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // 错误与「正在采样…」互斥：出错时只显示错误，
            // 不能像以前那样两个 if 并存、失败后永远停在「正在采样…」。
            if let errorMessage = monitor.errorMessage {
                Spacer()
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else if monitor.fans.isEmpty {
                Spacer()
                Label("正在采样…", systemImage: "fan")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                VStack(spacing: 14) {
                    ForEach(monitor.fans) { fan in
                        FanRow(fan: fan)
                    }
                }
                .padding(.top, 4)
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct FanRow: View {
    let fan: FanReading

    var body: some View {
        VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Circle()
                    .fill(Color.teal)
                    .frame(width: 6, height: 6)
                Text("风扇 \(fan.id + 1)")
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(fan.rpm.rounded()))")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .modifier(NumericTransition(value: "\(Int(fan.rpm.rounded()))"))
                Text("RPM")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 10, weight: .medium))
            LoadBar(fraction: fan.rpm / fan.maxRPM, tint: .teal)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("风扇 \(fan.id + 1)，每分钟 \(Int(fan.rpm.rounded())) 转")
    }
}
