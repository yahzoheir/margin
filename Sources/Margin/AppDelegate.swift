import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static let repoURL = URL(string: "https://github.com/yahzoheir/margin")!

    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let bridge = MultitouchBridge()
    private let tap = EventTap()
    private var permissionTimer: Timer?

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let (config, error) = ConfigStore.load()
        GestureEngine.shared.config = config

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "rectangle.dashed", accessibilityDescription: "Margin")
        menu.delegate = self
        statusItem.menu = menu

        if !bridge.start() {
            alert("No trackpad found",
                  "Margin couldn't find a Force Touch or Magic Trackpad. Connect one and choose Reload Settings.")
        }
        if let error { alert("config.json has an error — using defaults", error) }

        log.notice("accessibility trusted: \(AXIsProcessTrusted(), privacy: .public)")
        ensureAccessibility(prompt: true)

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        GestureEngine.shared.reset()
        bridge.stop()
    }

    // MARK: - Permission

    private func ensureAccessibility(prompt: Bool) {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        if AXIsProcessTrustedWithOptions(options) {
            startTap()
            return
        }
        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { timer in
            MainActor.assumeIsolated {
                guard AXIsProcessTrusted() else { return }
                timer.invalidate()
                (NSApp.delegate as? AppDelegate)?.startTap()
            }
        }
    }

    private func startTap() {
        if !tap.start() {
            alert("Couldn't start", "Margin needs Accessibility access. Open System Settings → Privacy & Security → Accessibility and turn Margin on.")
        }
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let header = NSMenuItem(title: "Margin \(version)", action: nil, keyEquivalent: "")
        menu.addItem(header)
        menu.addItem(.separator())

        addItem("Enabled", #selector(toggleEnabled)).state = GestureEngine.shared.config.enabled ? .on : .off
        addItem("Swipe Without Clicking", #selector(toggleSwipe)).state = GestureEngine.shared.config.swipeMode ? .on : .off

        if AXIsProcessTrusted() {
            menu.addItem(NSMenuItem(title: "Accessibility: granted", action: nil, keyEquivalent: ""))
        } else {
            addItem("Grant Accessibility…", #selector(openAccessibility))
        }
        addItem("Launch at Login", #selector(toggleLogin)).state =
            SMAppService.mainApp.status == .enabled ? .on : .off

        menu.addItem(.separator())
        addItem("Settings…", #selector(openSettings), key: ",")
        addItem("Edit Config File…", #selector(editConfig))
        addItem("Reload Settings", #selector(reloadConfig), key: "r")
        menu.addItem(.separator())
        addItem("Margin on GitHub", #selector(openRepo))
        addItem("Quit Margin", #selector(quit), key: "q")
    }

    @discardableResult
    private func addItem(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func toggleEnabled() {
        GestureEngine.shared.config.enabled.toggle()
        if !GestureEngine.shared.config.enabled { GestureEngine.shared.reset() }
        ConfigStore.save(GestureEngine.shared.config)
    }

    @objc private func openSettings() {
        SettingsWindowController.shared.show(
            openAccessibility: { [weak self] in self?.openAccessibility() },
            openConfigFile: { [weak self] in self?.editConfig() })
    }

    @objc private func toggleSwipe() {
        GestureEngine.shared.reset()
        GestureEngine.shared.config.swipeMode.toggle()
        ConfigStore.save(GestureEngine.shared.config)
    }

    @objc private func openAccessibility() {
        ensureAccessibility(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            alert("Couldn't change Launch at Login", "\(error.localizedDescription)\n\nMove Margin.app to /Applications and try again.")
        }
    }

    @objc private func editConfig() {
        let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([ConfigStore.url], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
    }

    @objc private func reloadConfig() {
        let (config, error) = ConfigStore.load()
        GestureEngine.shared.reset()
        GestureEngine.shared.config = config
        bridge.restart()
        if let error { alert("config.json has an error — using defaults", error) }
    }

    @objc private func openRepo() {
        NSWorkspace.shared.open(Self.repoURL)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func didWake() {
        bridge.restart()
    }

    private func alert(_ title: String, _ message: String) {
        NSApp.activate()
        let a = NSAlert()
        a.messageText = title
        a.informativeText = message
        a.runModal()
    }
}
