// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation

/// CGEventTap 键盘锁：在事件分发源头吞掉键盘事件。
/// 需要辅助功能授权；未授权时 acquire() 返回 false，由调用方降级为遮罩方案。
final class KeyboardLock {
    /// 关心的事件：keyDown / keyUp / flagsChanged / NX_SYSDEFINED（音量、亮度等硬件键，值为 14）。
    static let eventMask: CGEventMask =
        (1 << CGEventType.keyDown.rawValue)
        | (1 << CGEventType.keyUp.rawValue)
        | (1 << CGEventType.flagsChanged.rawValue)
        | (1 << 14)

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    deinit { release() }

    @discardableResult
    func acquire() -> Bool {
        guard AccessibilityAuthorization.isTrusted(), tap == nil else { return tap != nil }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.eventMask,
            callback: keyboardTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func release() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        // 必须移除 acquire() 里加进去的那个 source；新建一个再 remove 是无效操作
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        CFMachPortInvalidate(tap)
        self.tap = nil
    }

    /// tap 因超时或被系统禁用后恢复；系统撤销授权时 reenable 无效，按键恢复响应。
    fileprivate func reenable() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: true)
    }
}

private func keyboardTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let userInfo {
            Unmanaged<KeyboardLock>.fromOpaque(userInfo).takeUnretainedValue().reenable()
        }
        return Unmanaged.passUnretained(event)
    }
    // 吞掉按键：返回 nil 表示事件不继续分发
    return nil
}
