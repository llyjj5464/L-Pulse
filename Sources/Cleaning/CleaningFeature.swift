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
    private var guidePanel: NSPanel?
    private var permissionCheckTimer: Timer?

    /// 返回 true 表示事件级锁定；false 表示已降级为遮罩方案。
    @discardableResult
    func startKeyboardCleaning() -> Bool {
        stop()
        var locked = false
        if AccessibilityAuthorization.isTrusted() {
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
            showAccessibilityGuide()
        }
        return locked
    }

    /// 非阻塞授权引导：不抢系统设置的焦点，后台每秒复核一次，授权后自动升级为完全锁定。
    private func showAccessibilityGuide() {
        let panel = CleaningWindows.makeAccessibilityGuide(
            onOpenSettings: { [weak self] in
                self?.openAccessibilitySettings()
                self?.dismissAccessibilityGuide()
            },
            onDismiss: { [weak self] in self?.dismissAccessibilityGuide() }
        )
        guidePanel = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)

        permissionCheckTimer?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.upgradeKeyboardLockIfTrusted()
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionCheckTimer = timer
    }

    private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func dismissAccessibilityGuide() {
        guidePanel?.orderOut(nil)
        guidePanel = nil
    }

    private func upgradeKeyboardLockIfTrusted() {
        guard mode == .keyboard, AccessibilityAuthorization.isTrusted() else { return }
        let lock = KeyboardLock()
        guard lock.acquire() else { return }
        keyboardLock = lock
        fallbackOverlay?.orderOut(nil)
        fallbackOverlay = nil
        permissionCheckTimer?.invalidate()
        permissionCheckTimer = nil
        dismissAccessibilityGuide()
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
        permissionCheckTimer?.invalidate()
        permissionCheckTimer = nil
        dismissAccessibilityGuide()
        mode = nil
    }

    private func rebuildScreenPanels() {
        screenPanels.forEach { $0.orderOut(nil) }
        screenPanels = NSScreen.screens.map { screen in
            CleaningWindows.makeBlackPanel(screen: screen) { [weak self] in self?.stop() }
        }
        screenPanels.forEach { $0.orderFrontRegardless() }
    }
}
