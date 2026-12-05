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
