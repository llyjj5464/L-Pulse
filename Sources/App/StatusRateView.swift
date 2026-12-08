// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Combine
import SwiftUI

/// 菜单栏速率的视图模型；rootView 只建一次，速率变化走 @Published 刷新。
final class StatusSpeedModel: ObservableObject {
    @Published var download = ""
    @Published var upload = ""
}

final class StatusRateView: NSView {
    var onToggle: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onQuit: (() -> Void)?
    var onStopCleaning: (() -> Void)?
    /// 清洁模式激活时显示「结束清洁」菜单项的标题；nil 表示不显示。
    var stopCleaningTitle: String?
    private let model = StatusSpeedModel()
    private lazy var hostingView = NSHostingView(rootView: StatusSpeeds(model: model))

    /// 宽度固定：菜单栏单元宽度不再随 KB/s ↔ MB/s 切换抖动，
    /// 也不再每 0.5s 重算一次 fittingSize 触发布局。
    static let preferredSize = NSSize(width: 78, height: 22)

    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(origin: .zero, size: Self.preferredSize))
        hostingView.autoresizingMask = [.width, .height]
        hostingView.frame = bounds
        addSubview(hostingView)
        // 左键开浮窗、右键才有设置/退出——UI 内唯一的提示就是这条 tooltip
        toolTip = "左键打开或收起浮窗，右键可设置或退出"
        setAccessibilityElement(true)
        setAccessibilityLabel("网络上下行速率，点按打开或收起浮窗")
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError("未实现") }

    func update(download: String, upload: String) {
        // 性能二分用：LPULSE_STATIC_STATUS=1 时菜单栏不刷新
        #if DEBUG
        if ProcessInfo.processInfo.environment["LPULSE_STATIC_STATUS"] == "1" { return }
        #endif
        model.download = download
        model.upload = upload
    }

    override func hitTest(_ point: NSPoint) -> NSView? { self }

    override func mouseDown(with event: NSEvent) { onToggle?() }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        if let stopCleaningTitle {
            let stopItem = NSMenuItem(title: stopCleaningTitle, action: #selector(stopCleaning), keyEquivalent: "")
            stopItem.target = self
            menu.addItem(stopItem)
            menu.addItem(.separator())
        }
        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "退出 L-Pulse", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        menu.popUp(positioning: nil, at: .zero, in: self)
    }

    @objc private func openSettings() {
        onOpenSettings?()
    }

    @objc private func stopCleaning() {
        onStopCleaning?()
    }

    @objc private func quit() {
        onQuit?()
    }
}

private struct StatusSpeeds: View {
    @ObservedObject var model: StatusSpeedModel

    var body: some View {
        VStack(alignment: .center, spacing: 0) {
            Label(model.download, systemImage: "arrow.down")
            Label(model.upload, systemImage: "arrow.up")
        }
        // 菜单栏高度只有 22–24pt：11pt 两行放不下会裁切，
        // 折中取 10pt（原 9pt 明显偏小）；行高压到 11pt 保证两行都在框内。
        .font(.system(size: 10, weight: .medium, design: .rounded))
        .labelStyle(StatusSpeedLabelStyle())
        .padding(.horizontal, 4)
        .frame(width: StatusRateView.preferredSize.width, height: StatusRateView.preferredSize.height)
    }
}

private struct StatusSpeedLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon
                .font(.system(size: 8, weight: .medium))
            configuration.title
                .monospacedDigit()
        }
        .frame(height: 11)
    }
}
