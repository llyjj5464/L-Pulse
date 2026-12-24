// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation

/// 带结束回调的面板基类；NSControl.target 是弱引用，但 button 随面板一起释放，不会悬空。
private final class CleaningPanel: NSPanel {
    var onSelect: (() -> Void)?

    @objc func fire(_ sender: Any?) {
        onSelect?()
    }
}

/// 键盘清洁降级方案用的透明 key window：吞掉发给它的按键。
/// ignoresMouseEvents 保证触控板不受影响。
private final class CleaningKeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

/// 未授权引导窗：按钮回调闭包由 CleaningController 注入。
private final class CleaningGuidePanel: NSPanel {
    var onOpenSettings: (() -> Void)?
    var onDismiss: (() -> Void)?

    @objc func openSettings(_ sender: Any?) {
        onOpenSettings?()
    }

    @objc func dismissGuide(_ sender: Any?) {
        onDismiss?()
    }
}

enum CleaningWindows {
    /// 覆盖整屏的透明遮罩；调用方负责 makeKey。
    static func makeKeyOverlay(screen: NSScreen) -> NSWindow {
        let window = CleaningKeyWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // 低于菜单栏，右键菜单栏结束清洁仍可用
        window.level = .statusBar
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.contentView = NSView(frame: screen.frame)
        return window
    }

    /// 键盘清洁的悬浮退出按钮，顶部居中；层级高于遮罩，保证任何情况下可点。
    static func makeExitButton(title: String, action: @escaping () -> Void) -> NSPanel {
        let size = NSSize(width: 150, height: 36)
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let panel = CleaningPanel(
            contentRect: NSRect(
                x: screen.frame.midX - size.width / 2,
                y: screen.frame.maxY - 120,
                width: size.width,
                height: size.height
            ),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false

        let button = NSButton(frame: NSRect(origin: .zero, size: size))
        button.title = title
        button.bezelStyle = .rounded
        button.font = .systemFont(ofSize: 13, weight: .medium)
        button.target = panel
        button.action = #selector(CleaningPanel.fire(_:))
        panel.onSelect = action
        panel.contentView = NSView(frame: NSRect(origin: .zero, size: size))
        panel.contentView?.addSubview(button)
        return panel
    }

    /// 辅助功能未授权时的非阻塞引导窗：不进入模态循环，打开系统设置后立即关闭自身。
    static func makeAccessibilityGuide(
        onOpenSettings: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) -> NSPanel {
        let size = NSSize(width: 380, height: 200)
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let panel = CleaningGuidePanel(
            contentRect: NSRect(
                x: screen.frame.midX - size.width / 2,
                y: screen.frame.midY - size.height / 2,
                width: size.width,
                height: size.height
            ),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        panel.title = "辅助功能未授权"
        // 高于键盘降级遮罩（.statusBar），低于悬浮结束按钮
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false

        let content = NSView(frame: NSRect(origin: .zero, size: size))
        let label = NSTextField(wrappingLabelWithString: "当前已降级为基础锁定，部分系统快捷键（如 Cmd+Tab、媒体键）仍可能响应。\n在「辅助功能」（macOS 27 显示为「系统与 App 保护覆盖」）中为 L-Pulse 打开开关后，会自动升级为完全锁定。")
        label.font = .systemFont(ofSize: 13)
        label.frame = NSRect(x: 20, y: 76, width: size.width - 40, height: 104)
        content.addSubview(label)

        let settingsButton = NSButton(title: "打开系统设置", target: nil, action: nil)
        settingsButton.bezelStyle = .rounded
        settingsButton.keyEquivalent = "\r"
        let dismissButton = NSButton(title: "知道了", target: nil, action: nil)
        dismissButton.bezelStyle = .rounded
        dismissButton.keyEquivalent = "\u{1b}"
        panel.onOpenSettings = onOpenSettings
        panel.onDismiss = onDismiss
        settingsButton.target = panel
        settingsButton.action = #selector(CleaningGuidePanel.openSettings(_:))
        dismissButton.target = panel
        dismissButton.action = #selector(CleaningGuidePanel.dismissGuide(_:))

        let dismissSize = dismissButton.fittingSize
        dismissButton.frame = NSRect(x: 20, y: 20, width: dismissSize.width, height: 30)
        let settingsSize = settingsButton.fittingSize
        settingsButton.frame = NSRect(
            x: size.width - settingsSize.width - 20,
            y: 20,
            width: max(settingsSize.width, 110),
            height: 30
        )
        content.addSubview(settingsButton)
        content.addSubview(dismissButton)
        panel.contentView = content
        return panel
    }

    /// 全屏黑屏面板，中央一个结束清洁按钮；屏幕清洁时每块屏幕各一个。
    static func makeBlackPanel(screen: NSScreen, action: @escaping () -> Void) -> NSPanel {
        let panel = CleaningPanel(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // 盖住菜单栏、通知等其他窗口
        panel.level = .screenSaver
        panel.backgroundColor = .black
        panel.isOpaque = true
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces]

        // 面板其余区域天然吞掉点击，不会误触背后的应用
        let content = NSView(frame: screen.frame)
        let buttonSize = NSSize(width: 160, height: 40)
        let button = NSButton(frame: NSRect(
            x: (screen.frame.width - buttonSize.width) / 2,
            y: (screen.frame.height - buttonSize.height) / 2,
            width: buttonSize.width,
            height: buttonSize.height
        ))
        button.title = "结束清洁"
        button.bezelStyle = .rounded
        button.font = .systemFont(ofSize: 15, weight: .medium)
        button.target = panel
        button.action = #selector(CleaningPanel.fire(_:))
        panel.onSelect = action
        content.addSubview(button)
        panel.contentView = content
        return panel
    }
}
