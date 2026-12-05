// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import ApplicationServices
import Foundation

/// 辅助功能（Accessibility）授权状态查询与系统授权引导。
enum AccessibilityAuthorization {
    static func isTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    /// 弹出系统授权引导。即使用户在弹窗中点了「打开系统设置」，
    /// 授权实际生效仍需用户手动开关，因此返回值不代表最终状态，用 isTrusted() 复核。
    @discardableResult
    static func prompt() -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }
}
