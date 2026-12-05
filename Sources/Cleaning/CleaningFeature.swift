// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Combine
import Foundation

/// 清洁模式。
public enum CleaningMode {
    /// 键盘锁定，仅触控板可用。
    case keyboard
    /// 所有屏幕黑屏，中央显示结束按钮。
    case screen
}

/// 清洁功能公开入口。
public final class CleaningFeature {
    private let controller = CleaningController()

    public init() {}

    /// 当前激活的清洁模式；nil 表示未在清洁。
    public var mode: AnyPublisher<CleaningMode?, Never> { controller.$mode.eraseToAnyPublisher() }

    /// 开启键盘清洁。
    /// - Returns: true 表示拿到事件级锁定；false 表示辅助功能未授权，已降级为遮罩方案。
    @discardableResult
    public func startKeyboardCleaning() -> Bool {
        controller.startKeyboardCleaning()
    }

    /// 开启屏幕清洁：所有屏幕黑屏，中央显示结束按钮。不锁键盘。
    public func startScreenCleaning() {
        controller.startScreenCleaning()
    }

    /// 结束当前清洁模式（幂等）。
    public func stop() {
        controller.stop()
    }

    #if DEBUG
    public static func runSelfChecks() {
        assert(KeyboardLock.eventMask & (1 << CGEventType.keyDown.rawValue) != 0)
        assert(KeyboardLock.eventMask & (1 << CGEventType.keyUp.rawValue) != 0)
        assert(KeyboardLock.eventMask & (1 << CGEventType.flagsChanged.rawValue) != 0)
        assert(KeyboardLock.eventMask & (1 << 14) != 0)
    }
    #endif
}

final class CleaningController: ObservableObject {
    @Published private(set) var mode: CleaningMode?

    private var keyboardLock: KeyboardLock?
    private var fallbackOverlay: NSWindow?
    private var exitButtonPanel: NSPanel?
    private var screenPanels: [NSPanel] = []
    private var screenObserver: NSObjectProtocol?
    private var didPromptAccessibility = false

    /// 返回 true 表示事件级锁定；false 表示已降级为遮罩方案。
    @discardableResult
    func startKeyboardCleaning() -> Bool {
        stop()
        var locked = false
        if requestAccessibility() {
            let lock = KeyboardLock()
            locked = lock.acquire()
            keyboardLock = locked ? lock : nil
        }
        let panel = CleaningWindows.makeExitButton(title: "结束键盘清洁") { [weak self] in self?.stop() }
        panel.orderFrontRegardless()
        exitButtonPanel = panel
        mode = .keyboard
        if !locked {
            // 降级：透明遮罩作为 key window 吞掉普通按键；Cmd+Tab、媒体键等系统级按键挡不住
            let overlay = CleaningWindows.makeKeyOverlay(screen: NSScreen.main ?? NSScreen.screens[0])
            overlay.makeKeyAndOrderFront(nil)
            fallbackOverlay = overlay
            retryAfterAlert(title: "辅助功能未授权", message: "已降级为基础锁定，部分系统快捷键（如 Cmd+Tab、媒体键）仍可能响应。请授权 L-Pulse 后点「重新检测」升级为完全锁定。")
        }
        return locked
    }

    /// 弹降级提示；用户授权后可当场重新检测，成功则拆掉遮罩升级为完全锁定。
    private func retryAfterAlert(title: String, message: String) {
        var loop = true
        while loop {
            loop = false
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = message
            alert.addButton(withTitle: "打开系统设置")
            alert.addButton(withTitle: "重新检测")
            alert.addButton(withTitle: "知道了")
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                    NSWorkspace.shared.open(url)
                }
                loop = true // 设置页打开后回来继续引导
            case .alertSecondButtonReturn:
                if let lock = keyboardLock ?? ({ let l = KeyboardLock(); keyboardLock = l; return l }()) {
                    if lock.acquire() {
                        fallbackOverlay?.orderOut(nil)
                        fallbackOverlay = nil
                    } else {
                        loop = true
                    }
                }
            default:
                break
            }
        }
    }

    func startScreenCleaning() {
        stop()
        rebuildScreenPanels()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.rebuildScreenPanels()
        }
        mode = .screen
    }

    func stop() {
        keyboardLock?.release()
        keyboardLock = nil
        fallbackOverlay?.orderOut(nil)
        fallbackOverlay = nil
        exitButtonPanel?.orderOut(nil)
        exitButtonPanel = nil
        screenPanels.forEach { $0.orderOut(nil) }
        screenPanels = []
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        screenObserver = nil
        mode = nil
    }

    /// 提示一次授权并复核；用户此前已授权则直接通过。
    private func requestAccessibility() -> Bool {
        if AccessibilityAuthorization.isTrusted() { return true }
        if !didPromptAccessibility {
            didPromptAccessibility = true
            AccessibilityAuthorization.prompt()
        }
        return AccessibilityAuthorization.isTrusted()
    }

    private func rebuildScreenPanels() {
        screenPanels.forEach { $0.orderOut(nil) }
        screenPanels = NSScreen.screens.map { screen in
            CleaningWindows.makeBlackPanel(screen: screen) { [weak self] in self?.stop() }
        }
        screenPanels.forEach { $0.orderFrontRegardless() }
    }

    private func showAlert(title: String, message: String, showSettingsButton: Bool = false) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        if showSettingsButton {
            alert.addButton(withTitle: "打开系统设置")
        }
        alert.addButton(withTitle: "知道了")
        // 授权开关不会即时生效，回来后仍需下次清洁时自行复核，这里只负责带用户到设置页
        if alert.runModal() == .alertFirstButtonReturn && showSettingsButton {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
