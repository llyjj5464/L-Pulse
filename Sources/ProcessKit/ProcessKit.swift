// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Darwin
import Foundation

/// 单个进程的原始采样结果。
public struct ProcessSampleEntry {
    public let pid: Int
    public let name: String
    /// CPU 累计占用时间，单位为本机 mach 时基 ticks（用 mach_timebase_info 校准换算）。
    public let cpuTicks: UInt64
    public let residentBytes: UInt64
}

/// 进程列表采样与进程操作（结束、访达定位）。
public enum ProcessActions {
    /// 遍历全部进程读取 taskinfo。其他用户的进程和 kernel_task 无权限读取，直接跳过。
    public static func sampleProcesses() -> [ProcessSampleEntry] {
        let count = Int(proc_listallpids(nil, 0))
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: count)
        let listed = proc_listallpids(&pids, Int32(count * MemoryLayout<pid_t>.stride))
        guard listed > 0 else { return [] }

        var allinfo = proc_taskallinfo()
        var info = proc_taskinfo()
        let allSize = Int32(MemoryLayout<proc_taskallinfo>.size)
        let infoSize = Int32(MemoryLayout<proc_taskinfo>.size)

        var entries: [ProcessSampleEntry] = []
        entries.reserveCapacity(Int(listed))
        for index in 0..<Int(listed) {
            let pid = pids[index]
            guard pid >= 0 else { continue }
            if proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &allinfo, allSize) == allSize {
                let task = allinfo.ptinfo
                let name = string(from: allinfo.pbsd.pbi_name)
                    .map { $0.isEmpty ? string(from: allinfo.pbsd.pbi_comm) ?? "" : $0 } ?? ""
                entries.append(ProcessSampleEntry(pid: Int(pid), name: name, cpuTicks: task.pti_total_user + task.pti_total_system, residentBytes: task.pti_resident_size))
            } else if proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, infoSize) == infoSize {
                entries.append(ProcessSampleEntry(pid: Int(pid), name: "", cpuTicks: info.pti_total_user + info.pti_total_system, residentBytes: info.pti_resident_size))
            }
        }
        return entries
    }

    /// 结束指定进程（SIGTERM）。返回 nil 表示成功（或进程已退出）。
    public static func terminate(pid: Int, name: String) -> String? {
        guard Darwin.kill(pid_t(pid), SIGTERM) != 0 else { return nil }
        let code = errno
        if code == ESRCH { return nil }
        if code == EPERM {
            return "没有权限结束 \(name)。系统进程或其他用户的进程不能直接结束。"
        }
        return "结束 \(name) 失败：\(String(cString: strerror(code)))"
    }

    /// 进程可执行文件路径；进程已退出或无权限读取时返回 nil。
    public static func executablePath(pid: Int) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let length = proc_pidpath(pid_t(pid), &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(cString: buffer)
    }

    @discardableResult
    public static func revealInFinder(pid: Int, name: String) -> String? {
        guard let path = executablePath(pid: pid) else {
            return "找不到 \(name) 的可执行文件，进程可能已退出。"
        }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        return nil
    }

    /// 弹窗确认结束进程；返回 true 表示用户确认。
    public static func confirmTermination(name: String, pid: Int) -> Bool {
        let alert = NSAlert()
        alert.messageText = "结束进程？"
        alert.informativeText = "将结束 \(name)（PID \(pid)）。未保存的数据可能丢失。"
        alert.addButton(withTitle: "结束进程")
        alert.addButton(withTitle: "取消")
        alert.buttons[0].hasDestructiveAction = true
        return alert.runModal() == .alertFirstButtonReturn
    }

    public static func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "知道了")
        alert.runModal()
    }

    /// C 固定长度字符数组（Swift 导入为元组）转字符串；全空返回 nil。
    private static func string<T>(from chars: T) -> String? {
        var buffer = [CChar](repeating: 0, count: MemoryLayout<T>.size + 1)
        withUnsafeBytes(of: chars) { raw in
            _ = buffer.withUnsafeMutableBytes { destination in
                memcpy(destination.baseAddress, raw.baseAddress, raw.count)
            }
        }
        let value = String(cString: buffer)
        return value.isEmpty ? nil : value
    }
}
