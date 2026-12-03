import AppKit
import Combine
import SwiftUI
import Sparkle

@main
enum MouseGestureApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let state = AppState()
    private var updater: SPUStandardUpdaterController?
    private var availableVersion: String?
    private var statusItem: NSStatusItem?
    private var window: NSWindow?
    private var referenceWindow: NSWindow?
    private var subscriptions: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "cursorarrow.motionlines", accessibilityDescription: "MouseGesture")
        statusItem = item
        if Bundle.main.bundleURL.pathExtension == "app" {
            updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
        }
        installMainMenu()
        state.preferences.$enabled.sink { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if !self.state.preferences.enabled { self.state.monitor.cancel() }
                self.updateMenu()
            }
        }.store(in: &subscriptions)
        state.$running.sink { [weak self] _ in
            DispatchQueue.main.async { self?.updateMenu() }
        }.store(in: &subscriptions)
        state.start()
        updateMenu()
        let event = NSAppleEventManager.shared().currentAppleEvent
        let isLogin = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !isLogin { showSettings() }
    }

    private func installMainMenu() {
        let menu = NSMenu()
        let applicationItem = NSMenuItem()
        let application = NSMenu()
        application.addItem(withTitle: "退出 MouseGesture", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        applicationItem.submenu = application
        menu.addItem(applicationItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "编辑")
        for (title, action, key) in [("剪切", "cut:", "x"), ("复制", "copy:", "c"),
                                    ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        editItem.submenu = edit
        menu.addItem(editItem)
        NSApp.mainMenu = menu
    }

    private func updateMenu() {
        let menu = NSMenu()
        menu.delegate = self
        populateMenu(menu)
        statusItem?.menu = menu
        statusItem?.button?.appearsDisabled = !state.preferences.enabled || !state.running
    }

    func menuNeedsUpdate(_ menu: NSMenu) { populateMenu(menu) }

    private func populateMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let title = !state.preferences.enabled ? "手势已暂停" : (state.running ? "手势运行中" : "等待授权 / 监听不可用")
        let status = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(.separator())
        let toggle = menu.addItem(withTitle: state.preferences.enabled ? "暂停手势" : "启用手势",
                                  action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.target = self
        let settings = menu.addItem(withTitle: "设置", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        let current = NSWorkspace.shared.frontmostApplication
        let bundleID = current?.bundleIdentifier
        let reference = menu.addItem(withTitle: "手势速查", action: #selector(showReference(_:)), keyEquivalent: "")
        reference.target = self
        reference.representedObject = bundleID == Preferences.domain ? nil : bundleID
        if let bundleID, bundleID != Preferences.domain {
            let excluded = state.preferences.excludes(bundleID)
            let name = current?.localizedName ?? bundleID
            let configure = menu.addItem(withTitle: "配置“\(name)”的手势",
                                         action: #selector(configureApplication(_:)), keyEquivalent: "")
            configure.target = self
            configure.representedObject = bundleID
            let exclude = menu.addItem(withTitle: "\(excluded ? "启用" : "停用")“\(name)”的手势",
                                       action: #selector(toggleExcluded(_:)), keyEquivalent: "")
            exclude.target = self
            exclude.representedObject = bundleID
        }
        menu.addItem(.separator())
        if let updater {
            let label = availableVersion.map { "更新到 v\($0)" } ?? "检查更新"
            let check = menu.addItem(withTitle: label, action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
            check.target = updater
        }
        menu.addItem(withTitle: "退出 MouseGesture", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func toggleExcluded(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        state.monitor.cancel()
        state.preferences.setExcluded(id, excluded: !state.preferences.excludes(id))
    }

    @objc private func configureApplication(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        state.editProfile(for: id)
        state.settingsPage = .gestures
        showSettings()
    }

    @objc private func showReference(_ sender: NSMenuItem) {
        if referenceWindow == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 540),
                                 styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            panel.title = "MouseGesture 手势速查"
            panel.isReleasedWhenClosed = false
            panel.minSize = NSSize(width: 480, height: 390)
            panel.center()
            referenceWindow = panel
        }
        referenceWindow?.contentView = NSHostingView(rootView: GestureReferenceView(preferences: state.preferences,
                                                                                   bundleID: sender.representedObject as? String))
        NSApp.activate(ignoringOtherApps: true)
        referenceWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleEnabled() {
        state.preferences.enabled.toggle()
        if !state.preferences.enabled { state.monitor.cancel() }
    }

    @objc private func showSettings() {
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 840, height: 600),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = "MouseGesture 设置"
            window.contentView = NSHostingView(rootView: SettingsView(state: state, preferences: state.preferences))
            window.contentMinSize = NSSize(width: 760, height: 480)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowDidResignKey(_ notification: Notification) { state.stopRecording() }
    func windowWillClose(_ notification: Notification) {
        state.resetCustomDrafts()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { state.stop() }
}

extension AppDelegate: SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !state.userInitiated {
            availableVersion = update.displayVersionString
        }
    }

    func standardUserDriverWillFinishUpdateSession() {
        availableVersion = nil
    }
}
