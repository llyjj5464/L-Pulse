// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Cleaning
import Combine
import CPU
import Fan
import Memory
import SwiftUI
import TrafficWindow

@main
enum LPulseApp {
    static func main() {
        #if DEBUG
        TrafficFeature.runSelfChecks()
        CPUFeature.runSelfChecks()
        MemoryFeature.runSelfChecks()
        FanFeature.runSelfChecks()
        CleaningFeature.runSelfChecks()
        #endif

        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
        _ = delegate
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let traffic = TrafficFeature()
    private let cpu = CPUFeature()
    private let memory = MemoryFeature()
    private let fan = FanFeature()
    private let cleaning = CleaningFeature()
    private let panelModel = PanelModel()
    private let settingsViewModel = SettingsViewModel()
    private lazy var generalSettingsModel = GeneralSettingsModel()
    private lazy var cleaningSettingsModel = CleaningSettingsModel(cleaning: cleaning)
    private var panel: NSPanel?
    private var settingsPanel: NSPanel?
    private var statusItem: NSStatusItem?
    private var rateView: StatusRateView?
    private var clickMonitor: Any?
    private var cleaningCancellable: AnyCancellable?
    private var selectionCancellable: AnyCancellable?
    private var panelVisible = false
    private var settingsVisible = false
    private var lastToggleTime = Date.distantPast
    private var lastSettingsToggleTime = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 无风扇机型不展示风扇页签
        if !fan.hasFans {
            panelModel.tabs = PanelTab.allCases.filter { $0 != .fan }
        }

        #if DEBUG
        // 性能测量用：LPULSE_AUTO_SHOW=1 启动后自动开浮窗，LPULSE_TAB 指定初始页签
        if ProcessInfo.processInfo.environment["LPULSE_AUTO_SHOW"] == "1" {
            if let tab = ProcessInfo.processInfo.environment["LPULSE_TAB"],
               let parsed = PanelTab(rawValue: tab), panelModel.tabs.contains(parsed) {
                panelModel.selection = parsed
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.togglePanel()
            }
        }
        #endif

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 340),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        // 隐藏期间不挂 SwiftUI 内容：浮窗收起时 monitor 仍在发布，
        // 留着视图树会让 SwiftUI + 玻璃效果 + 数字动画在不可见的窗口里空转（实测 ~10% CPU）。
        // 显示时由 showPanelContent() 再挂载；页签状态在 PanelModel 里，不受影响。
        self.panel = panel

        let settingsPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        settingsPanel.level = .floating
        settingsPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        settingsPanel.backgroundColor = .clear
        settingsPanel.isOpaque = false
        settingsPanel.hasShadow = true
        settingsPanel.hidesOnDeactivate = false
        settingsPanel.isMovableByWindowBackground = true
        settingsPanel.isReleasedWhenClosed = false
        settingsPanel.contentViewController = NSHostingController(
            rootView: SettingsView(
                viewModel: settingsViewModel,
                general: generalSettingsModel,
                cleaning: cleaningSettingsModel,
                onClose: { [weak self] in self?.closeSettingsPanel() }
            )
        )
        self.settingsPanel = settingsPanel

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let rateView = StatusRateView()
        rateView.onToggle = { [weak self] in self?.togglePanel() }
        rateView.onOpenSettings = { [weak self] in self?.toggleSettingsPanel() }
        rateView.onQuit = { [weak self] in
            self?.cleaning.stop()
            NSApp.terminate(nil)
        }
        item.view = rateView
        statusItem = item
        self.rateView = rateView

        // 清洁模式激活时，右键菜单加「结束清洁」项（与悬浮按钮互为双保险）
        cleaningCancellable = cleaning.mode.sink { [weak self] mode in
            guard let rateView = self?.rateView else { return }
            rateView.onStopCleaning = mode == nil ? nil : { self?.cleaning.stop() }
            switch mode {
            case .keyboard:
                rateView.stopCleaningTitle = "结束键盘清洁"
            case .screen:
                rateView.stopCleaningTitle = "结束屏幕清洁"
            case nil:
                rateView.stopCleaningTitle = nil
            }
        }

        traffic.onRatesChange = { [weak self] download, upload in
            self?.rateView?.update(download: download, upload: upload)
        }

        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp, .rightMouseUp]) { [weak self] _ in
            guard let self else { return }
            if self.panelVisible, Date().timeIntervalSince(self.lastToggleTime) > 0.3 {
                self.closePanel()
            }
            if self.settingsVisible, Date().timeIntervalSince(self.lastSettingsToggleTime) > 0.3 {
                self.closeSettingsPanel()
            }
        }

        // 只有网络模块常驻：菜单栏速率靠它。CPU / 内存 / 风扇只在浮窗停在对应页签时采样，
        // 浮窗收起后这三个 1 秒定时器不再空转。
        traffic.start()
        // $selection 在赋值前发出新值；此时 panelVisible 还没变，直接用传入的页签判断。
        selectionCancellable = panelModel.$selection
            .sink { [weak self] tab in
                self?.updateSampling(for: tab, panelVisible: self?.panelVisible ?? false)
            }
    }

    /// 任何退出路径（菜单栏「退出」、Cmd+Q、注销、关机）都先结束清洁模式：AGENTS 约定退出前必须先 stop()。
    func applicationWillTerminate(_ notification: Notification) {
        cleaning.stop()
    }

    /// CPU / 内存 / 风扇按「浮窗可见且停在对应页签」启停；网络页同理控制
    /// 每进程 nettop 采样（spawn 成本高，浮窗收起就停）。总速率走 sysctl 常驻。
    private func updateSampling(for tab: PanelTab, panelVisible: Bool) {
        traffic.setPerProcessSamplingEnabled(panelVisible && tab == .network)
        if panelVisible && tab == .cpu { cpu.start() } else { cpu.stop() }
        if panelVisible && tab == .memory { memory.start() } else { memory.stop() }
        if panelVisible && tab == .fan { fan.start() } else { fan.stop() }
    }

    @objc private func togglePanel() {
        guard let panel else { return }
        lastToggleTime = Date()
        if panelVisible {
            closePanel()
        } else {
            closeSettingsPanel()
            showPanelContent()
            positionPanelAtStatusItem()
            showWithFade(panel)
            panelVisible = true
            updateSampling(for: panelModel.selection, panelVisible: true)
        }
    }

    /// 浮窗显示前挂载内容；隐藏期间 contentViewController 为 nil，视图树已释放。
    private func showPanelContent() {
        guard let panel, panel.contentViewController == nil else { return }
        panel.contentViewController = NSHostingController(
            rootView: PanelView(
                model: panelModel,
                traffic: traffic,
                cpu: cpu,
                memory: memory,
                fan: fan,
                onClose: { [weak self] in self?.closePanel() }
            )
        )
        panel.contentView?.layoutSubtreeIfNeeded()
    }

    @objc private func toggleSettingsPanel() {
        guard let settingsPanel else { return }
        lastSettingsToggleTime = Date()
        if settingsVisible {
            closeSettingsPanel()
        } else {
            closePanel()
            settingsPanel.center()
            showWithFade(settingsPanel)
            settingsVisible = true
        }
    }

    // MARK: - 显隐过渡

    /// 只做 alpha 淡入淡出，不动位置（位置由 positionPanelAtStatusItem / center 决定）。
    /// 系统「减弱动态效果」开启时直接显隐，不加过渡。
    private func showWithFade(_ window: NSPanel) {
        window.orderFrontRegardless()
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            window.alphaValue = 1
            return
        }
        window.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1
        }
    }

    private func hideWithFade(_ window: NSPanel, completion: @escaping () -> Void) {
        guard window.isVisible else {
            completion()
            return
        }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            window.orderOut(nil)
            completion()
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            window.animator().alphaValue = 0
        }, completionHandler: {
            window.orderOut(nil)
            window.alphaValue = 1
            completion()
        })
    }

    /// 浮窗贴着菜单栏速率图标弹出，而不是停留在上一次拖拽后的位置。
    private func positionPanelAtStatusItem() {
        guard let panel, let item = statusItem else { return }
        let anchor: NSView? = item.view ?? item.button
        guard let anchor, let window = anchor.window else {
            panel.center()
            return
        }

        let rect = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let panelSize = panel.frame.size
        let visible = window.screen?.visibleFrame

        // 屏幕坐标系 y 向上增长，菜单栏占顶部；visibleFrame 的上沿就是菜单栏下沿。
        let menuBarBottom = visible?.maxY ?? rect.minY
        var origin = NSPoint(
            x: rect.maxX - panelSize.width,
            y: menuBarBottom - panelSize.height - 6
        )

        if let visible {
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - panelSize.width - 8)
            origin.y = max(origin.y, visible.minY)
        }

        panel.setFrameOrigin(origin)
    }

    private func closePanel() {
        guard let panel else {
            panelVisible = false
            return
        }
        hideWithFade(panel) { [weak self] in
            guard let self else { return }
            // 淡出完成后立刻释放视图树，隐藏期间不再有 SwiftUI 求值
            panel.contentViewController = nil
            self.updateSampling(for: self.panelModel.selection, panelVisible: false)
        }
        panelVisible = false
    }

    private func closeSettingsPanel() {
        guard let settingsPanel else {
            settingsVisible = false
            return
        }
        hideWithFade(settingsPanel) {}
        settingsVisible = false
    }
}
