// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import CPU
import Fan
import Memory
import SwiftUI
import TrafficWindow

final class PanelModel: ObservableObject {
    @Published var selection: PanelTab = .network
    /// 实际展示的页签；无风扇机型不含 .fan，由宿主在创建视图前设置。
    var tabs: [PanelTab] = PanelTab.allCases
}

enum PanelTab: String, CaseIterable, Identifiable {
    case network
    case cpu
    case memory
    case fan

    var id: String { rawValue }

    var title: String {
        switch self {
        case .network: "网络"
        case .cpu: "CPU"
        case .memory: "内存"
        case .fan: "风扇"
        }
    }
}

struct PanelView: View {
    @ObservedObject var model: PanelModel
    let traffic: TrafficFeature
    let cpu: CPUFeature
    let memory: MemoryFeature
    let fan: FanFeature
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 27, height: 27)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.22, green: 0.52, blue: 0.98), Color(red: 0.43, green: 0.31, blue: 0.91)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                Text("L-Pulse")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .modifier(GlassChip(shape: AnyShape(Circle())))
                .accessibilityLabel("收起浮窗")
            }

            Picker("模块", selection: animatedSelection) {
                ForEach(model.tabs) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .modifier(GlassChip(shape: AnyShape(Capsule().inset(by: 1))))

            // .id 让页签切换时整块内容重建，配合 transition 做淡入淡出；
            // 动画由 animatedSelection 的 setter 里的 withAnimation 驱动。
            Group {
                switch model.selection {
                case .network:
                    traffic.makeContentView()
                case .cpu:
                    cpu.makeContentView()
                case .memory:
                    memory.makeContentView()
                case .fan:
                    fan.makeContentView()
                }
            }
            .id(model.selection)
            .transition(.opacity)
        }
        .padding(16)
        .frame(width: 300, height: 420, alignment: .top)
        .background(WindowDragArea())
        .modifier(LiquidGlassBackground())
    }

    /// 切页签时包一层 withAnimation，让上面的 .transition 生效；减弱动态效果时直切。
    private var animatedSelection: Binding<PanelTab> {
        Binding(
            get: { model.selection },
            set: { newValue in
                guard newValue != model.selection else { return }
                if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    model.selection = newValue
                } else {
                    withAnimation(.easeInOut(duration: 0.18)) { model.selection = newValue }
                }
            }
        )
    }
}

/// 窗口内容层里浮动的交互控件（页签选择器、关闭钮）取玻璃态：
/// liquid-glass.md 允许的例外——玻璃只给临时的交互控件，不进内容层。
/// 旧系统没有 glassEffect，回退 .quaternary 底。
struct GlassChip: ViewModifier {
    let shape: AnyShape

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content.background(.quaternary, in: shape)
        }
    }
}

struct LiquidGlassBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            // 玻璃的边缘高光由系统随背景内容绘制，叠一条静态白边会在浅色背景下发脏
            content
                .glassEffect(.regular, in: .rect(cornerRadius: 24))
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                }
        }
    }
}

struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragView {
        WindowDragView()
    }

    func updateNSView(_ nsView: WindowDragView, context: Context) {}
}

final class WindowDragView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}
