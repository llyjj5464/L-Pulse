// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import ApplicationServices
import Foundation

/// 辅助功能（Accessibility）授权状态查询与系统授权引导。
enum AccessibilityAuthorization {
    static func isTrusted() -> Bool {
        AXIsProcessTrusted()
    }
}
