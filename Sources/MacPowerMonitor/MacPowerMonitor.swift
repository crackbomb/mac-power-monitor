import AppKit
import SwiftUI

@main
enum MacPowerMonitorApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    let model: BatteryMonitorModel
    private(set) var window: NSWindow?
    private(set) var statusItem: NSStatusItem?
    private(set) var popover = NSPopover()
    private var quitting = false
    private var approvedExit = false
    private var menuSymbol: String?

    init(model: BatteryMonitorModel = BatteryMonitorModel(settings: AppSettings())) {
        self.model = model
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = model.settings.appearance.native
        buildMenu()
        installStatus()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            center.addObserver(self, selector: #selector(sleepNow), name: name, object: nil)
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            center.addObserver(self, selector: #selector(wakeNow), name: name, object: nil)
        }
        if model.settings.menuOnly && statusItem?.button != nil {
            NSApp.setActivationPolicy(.accessory)
            model.setVisible(false)
        } else {
            showWindow(.live)
        }
        model.start()
    }

    private func buildMenu() {
        let bar = NSMenu()
        func group(_ title: String) -> NSMenu {
            let parent = bar.addItem(withTitle: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            parent.submenu = menu
            return menu
        }
        let app = group("功率监视器")
        app.addItem(withTitle: "关于功率监视器", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "设置…", action: #selector(settings), keyEquivalent: ",").target = self
        app.addItem(withTitle: "隐藏功率监视器", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        app.addItem(withTitle: "退出功率监视器", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = group("文件")
        file.addItem(withTitle: "导出所有记录…", action: #selector(exportAll), keyEquivalent: "e").target = self
        file.addItem(withTitle: "备份数据库…", action: #selector(backup), keyEquivalent: "").target = self
        file.addItem(.separator())
        file.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = group("编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let view = group("显示")
        view.addItem(withTitle: "实时概览", action: #selector(overview), keyEquivalent: "1").target = self
        view.addItem(withTitle: "历史记录", action: #selector(history), keyEquivalent: "2").target = self
        view.addItem(withTitle: "立即刷新", action: #selector(refresh), keyEquivalent: "r").target = self
        let windows = group("窗口")
        windows.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windows
        NSApp.mainMenu = bar
    }

    @objc private func overview() { showWindow(.live) }
    @objc private func history() { showWindow(.history) }
    @objc private func settings() { showWindow(.settings) }
    @objc private func refresh() { model.refresh() }
    @objc private func exportAll() { model.export() }
    @objc private func backup() { model.export(backup: true) }
    @objc private func sleepNow() { model.setSleeping(true) }
    @objc private func wakeNow() { model.setSleeping(false) }

    private func installStatus() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        item.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        item.button?.imagePosition = .imageLeading
        item.button?.imageScaling = .scaleProportionallyDown
        item.button?.setAccessibilityLabel("功率监视器")
        popover.behavior = .transient
        popover.delegate = self
        popover.animates = false
        popover.contentViewController = NSHostingController(rootView: MenuPanel(model: model, open: { [weak self] screen in
            self?.showWindow(screen)
        }, quit: { [weak self] in
            self?.popover.performClose(nil)
            NSApp.terminate(nil)
        }))
        model.statusChanged = { [weak self] in self?.updateStatus() }
        updateStatus()
    }

    private func updateStatus() {
        guard let button = statusItem?.button else { return }
        let value = model.reading
        let fallbackIcon = model.noInternalBattery ? "desktopcomputer" : "bolt.slash"
        let symbol = model.recordingError == nil ? (value?.symbol ?? fallbackIcon) : "exclamationmark.triangle"
        if menuSymbol != symbol {
            let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
            let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: value?.title ?? "等待读数")?
                .withSymbolConfiguration(config)
            icon?.isTemplate = true
            button.image = icon
            menuSymbol = symbol
        }
        let fallbackText = model.noInternalBattery ? "无内置电池" : "—"
        let text = " " + (value?.menuText(includeCharge: model.settings.menuIncludesCharge) ?? fallbackText)
        if button.title != text { button.title = text }
        let explanation = value.map { "\($0.title)\(text) · \($0.status) · \($0.source)" }
            ?? model.sensorError ?? "正在等待读数"
        button.toolTip = model.recordingError ?? model.sensorError ?? explanation
        button.setAccessibilityValue(explanation)
    }

    @objc func togglePanel() {
        guard let button = statusItem?.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        model.setVisible(true)
        model.refresh()
    }

    func popoverDidClose(_ notification: Notification) { syncVisibility() }

    func showWindow(_ screen: Screen) {
        if popover.isShown { popover.performClose(nil) }
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 932, height: 680),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "功率监视器"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.contentMinSize = NSSize(width: 740, height: 580)
            w.contentView = NSHostingView(rootView: ContentView(model: model))
            w.setContentSize(NSSize(width: 932, height: 680))
            w.center()
            w.setFrameAutosaveName("MacPowerMonitor.MainWindow.v2")
            w.delegate = self
            window = w
        }
        model.screen = screen
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.setVisible(true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow(model.screen)
        return true
    }

    private func syncVisibility() {
        let active = window?.isVisible == true && window?.isMiniaturized == false && !NSApp.isHidden
        model.setVisible(active || popover.isShown)
    }

    func windowDidMiniaturize(_ notification: Notification) { syncVisibility() }
    func windowDidDeminiaturize(_ notification: Notification) { syncVisibility() }
    func applicationDidHide(_ notification: Notification) { syncVisibility() }
    func applicationDidUnhide(_ notification: Notification) { syncVisibility() }

    func windowWillClose(_ notification: Notification) {
        model.setVisible(popover.isShown)
        if !quitting && statusItem?.button != nil { NSApp.setActivationPolicy(.accessory) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if approvedExit { return .terminateNow }
        guard !quitting else { return .terminateCancel }
        if model.exporting {
            showWindow(model.screen)
            let alert = NSAlert()
            alert.messageText = "正在保存导出文件"
            alert.informativeText = "请等文件保存完成后再退出。"
            alert.runModal()
            return .terminateCancel
        }
        quitting = true
        if model.pendingCount == 0 { return .terminateNow }
        // A deferred AppKit termination runs a nested event loop. If invoked
        // from the main executor it can starve the task finishing the write.
        // End this request, drain pending saves, then issue one approved quit.
        Task { @MainActor in
            var canQuit = await model.finish()
            if !canQuit {
                let alert = NSAlert()
                alert.messageText = "还有 \(model.pendingCount) 条记录未保存"
                alert.informativeText = "历史库暂时无法写入。继续运行会自动重试，强制退出会丢弃本次尚未保存的样本。"
                alert.addButton(withTitle: "继续运行")
                alert.addButton(withTitle: "仍然退出")
                canQuit = alert.runModal() == .alertSecondButtonReturn
            }
            if canQuit {
                approvedExit = true
                sender.terminate(nil)
            } else {
                quitting = false
                model.continueMonitoring()
            }
        }
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
    }
}
