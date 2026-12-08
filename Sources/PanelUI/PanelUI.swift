// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

/// 浮窗四页（网络 / CPU / 内存 / 风扇）共用的 UI 组件。
/// 抽成独立 target 是为了让进度条、格式化器和进程行只有一份实现，
/// 不再出现 CPUView / FanView / MemoryView 三处各自漂移。
///
/// 注意：当前 CLT 工具链缺少 SwiftUI 宏插件，@State / @Environment 不可用，
/// 状态一律走 @StateObject / @ObservedObject，减弱动态效果直接读 NSWorkspace。

public enum PercentFormatter {
    public static func string(_ value: Double) -> String {
        String(format: "%.1f%%", value * 100)
    }
}

/// 当前系统是否开启「减弱动态效果」。视图每 0.5–1s 随采样数据重算 body，
/// 直接读 NSWorkspace 即可保持新鲜，不必引入 KVO。
public func reduceMotionEnabled() -> Bool {
    NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
}

/// 页面主指标数字：四页统一 22pt 圆体等宽，数值变化时数字滚动过渡。
/// contentTransition 只在 macOS 14+ 可用，旧系统退化为直接换字符串。
public struct MetricValue: View {
    public let text: String

    public init(text: String) { self.text = text }

    public var body: some View {
        Text(text)
            .font(.system(size: 22, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .modifier(NumericTransition(value: text))
    }
}

/// 数值文本过渡：数字滚动（contentTransition 必须配合动画上下文才生效）。
public struct NumericTransition: ViewModifier {
    public let value: String

    public init(value: String) { self.value = value }

    public func body(content: Content) -> some View {
        let reduceMotion = reduceMotionEnabled()
        let animation: Animation? = reduceMotion ? nil : .easeInOut(duration: 0.3)
        if #available(macOS 14.0, *), !reduceMotion {
            content
                .contentTransition(.numericText())
                .animation(animation, value: value)
        } else {
            content
                .animation(animation, value: value)
        }
    }
}

/// 胶囊进度条：轨道为淡色，填充按比例着色，宽度变化平滑过渡。
public struct LoadBar: View {
    public let fraction: Double
    public var height: CGFloat = 6
    public var tint: Color = .accentColor

    public init(fraction: Double, height: CGFloat = 6, tint: Color = .accentColor) {
        self.fraction = fraction
        self.height = height
        self.tint = tint
    }

    public var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(Color.primary.opacity(0.1))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(tint)
                        .frame(width: geo.size.width * CGFloat(min(max(fraction, 0), 1)))
                }
                .clipped()
                .frame(height: height)
        }
        .frame(height: height)
        .animation(reduceMotionEnabled() ? nil : .easeInOut(duration: 0.35), value: fraction)
    }
}

/// 列表中出现多次的进程名。同名进程（如两个 opencode）的行要额外显示 PID 才能区分。
public func duplicatedProcessNames(_ names: [String]) -> Set<String> {
    var counts: [String: Int] = [:]
    for name in names { counts[name, default: 0] += 1 }
    return Set(counts.filter { $0.value > 1 }.keys)
}

/// 进程行标题：名称，名称重复时附 PID 加以区分。
public struct ProcessTitle: View {
    public let name: String
    public let pid: Int
    public let showsPID: Bool

    public init(name: String, pid: Int, showsPID: Bool) {
        self.name = name
        self.pid = pid
        self.showsPID = showsPID
    }

    public var body: some View {
        HStack(spacing: 5) {
            Text(name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
            if showsPID {
                Text("(\(pid))")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// 进程行左侧的 27pt 图标；取不到时用占位图标。
public struct ProcessIcon: View {
    public let icon: NSImage?

    public init(icon: NSImage?) { self.icon = icon }

    public var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
            } else {
                Image(systemName: "app.fill")
                    .resizable()
                    .padding(3)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 27, height: 27)
    }
}

private final class HoverState: ObservableObject {
    @Published var hovered = false
}

/// 进程行统一样式：内边距 + hover 高亮（原先四页的行没有任何 hover 反馈）。
/// 当前工具链缺少 SwiftUI 宏插件，用 @StateObject 承载 hover 状态。
struct ProcessRowStyle: ViewModifier {
    @StateObject private var state = HoverState()

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(state.hovered ? Color.primary.opacity(0.08) : Color.clear)
            )
            .contentShape(Rectangle())
            .onHover { state.hovered = $0 }
    }
}

public extension View {
    func processRowStyle() -> some View {
        modifier(ProcessRowStyle())
    }
}
