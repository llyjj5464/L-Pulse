// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import Cleaning
import Combine
import ServiceManagement
import SwiftUI

// MARK: - 设置页签

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case cleaning
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "通用"
        case .cleaning: "清洁"
        case .about: "关于"
        }
    }

    var symbol: String {
        switch self {
        case .general: "switch.2"
        case .cleaning: "sparkles"
        case .about: "info.circle"
        }
    }
}

// MARK: - 通用

final class GeneralSettingsModel: ObservableObject {
    @Published private(set) var launchAtLogin: Bool
    @Published private(set) var errorMessage: String?

    init() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
            errorMessage = launchAtLogin == enabled ? nil : "设置失败，请确认 L-Pulse.app 在「应用程序」文件夹中"
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            errorMessage = "设置失败：\(error.localizedDescription)"
        }
    }
}

private struct GeneralSettingsView: View {
    @ObservedObject var model: GeneralSettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("开机自启", isOn: Binding(
                get: { model.launchAtLogin },
                set: { model.setLaunchAtLogin($0) }
            ))
            .toggleStyle(.switch)

            if let errorMessage = model.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Spacer(minLength: 0)
        }
    }
}

// MARK: - 清洁

final class CleaningSettingsModel: ObservableObject {
    @Published private(set) var mode: CleaningMode?

    private let cleaning: CleaningFeature
    private var cancellable: AnyCancellable?

    init(cleaning: CleaningFeature) {
        self.cleaning = cleaning
        cancellable = cleaning.mode.sink { [weak self] mode in
            self?.mode = mode
        }
    }

    var keyboardButtonTitle: String { mode == .keyboard ? "结束键盘清洁" : "清洁键盘" }
    var screenButtonTitle: String { mode == .screen ? "结束屏幕清洁" : "清洁屏幕" }

    func toggleKeyboardCleaning() {
        if mode == .keyboard {
            cleaning.stop()
        } else {
            cleaning.startKeyboardCleaning()
        }
    }

    func toggleScreenCleaning() {
        if mode == .screen {
            cleaning.stop()
        } else {
            cleaning.startScreenCleaning()
        }
    }
}

private struct CleaningSettingsView: View {
    @ObservedObject var model: CleaningSettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button(model.keyboardButtonTitle) {
                    model.toggleKeyboardCleaning()
                }
                Button(model.screenButtonTitle) {
                    model.toggleScreenCleaning()
                }
            }

            Text("键盘清洁：锁定全部按键，仅触控板可用。\n屏幕清洁：所有显示器黑屏，点击中央按钮结束。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
    }
}

// MARK: - 关于

private struct AboutSettingsView: View {
    /// 裸二进制（swift run）没有 Info.plist；只有 .app 形态才显示 bundle 版本和图标。
    private var isPackaged: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    private var version: String {
        guard let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String else {
            return "开发版"
        }
        if let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String {
            return "版本 \(short)（\(build)）"
        }
        return "版本 \(short)"
    }

    var body: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            if isPackaged {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
            } else {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.22, green: 0.52, blue: 0.98), Color(red: 0.43, green: 0.31, blue: 0.91)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
            }
            Text("L-Pulse")
                .font(.system(size: 16, weight: .semibold))
            Text(version)
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("Copyright (C) 2026 Thunder")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("许可证 GPL-3.0-or-later · 对外分发二进制须随附对应源码")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 设置窗口

/// 页签选择等视图状态；放 model 里统一管理，不用 @State。
final class SettingsViewModel: ObservableObject {
    @Published var selection: SettingsTab = .general
}

struct SettingsView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @ObservedObject var general: GeneralSettingsModel
    @ObservedObject var cleaning: CleaningSettingsModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            HStack(spacing: 0) {
                sidebar
                Divider()
                    .opacity(0.3)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(16)
            }
        }
        .frame(width: 480, height: 320)
        .background(WindowDragArea())
        .modifier(LiquidGlassBackground())
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.22, green: 0.52, blue: 0.98), Color(red: 0.43, green: 0.31, blue: 0.91)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
            Text("设置")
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
            .accessibilityLabel("关闭设置窗口")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var sidebar: some View {
        VStack(spacing: 2) {
            ForEach(SettingsTab.allCases) { tab in
                sidebarItem(tab)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(width: 128)
        .frame(maxHeight: .infinity)
    }

    private func sidebarItem(_ tab: SettingsTab) -> some View {
        let selected = viewModel.selection == tab
        // 用 Button 而不是 onTapGesture：sidebar 项进得了焦点链，
        // Full Keyboard Access 和 VoiceOver 才能到达；onTapGesture 只是鼠标手势，没有控件语义
        return Button {
            viewModel.selection = tab
        } label: {
            HStack(spacing: 6) {
                Image(systemName: tab.symbol)
                    .frame(width: 16)
                Text(tab.title)
                Spacer(minLength: 0)
            }
            .font(.system(size: 13, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.selection {
        case .general:
            GeneralSettingsView(model: general)
        case .cleaning:
            CleaningSettingsView(model: cleaning)
        case .about:
            AboutSettingsView()
        }
    }
}
