import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let launcher = FinderTerminalLauncher()
    private let workerQueue = DispatchQueue(label: "com.opentermhere.launcher", qos: .userInitiated)

    private var shortcutMonitor: FinderShortcutMonitor?
    private var hoverWindowFocusMonitor: HoverWindowFocusMonitor?
    private var permissionTimer: Timer?
    private var enabledItem: NSMenuItem?
    private var hoverFocusItem: NSMenuItem?
    private var statusTextItem: NSMenuItem?
    private var shortcutTextItem: NSMenuItem?
    private var permissionItem: NSMenuItem?
    private var inputMonitoringItem: NSMenuItem?
    private var permissionWindow: PermissionWindowController?
    private var permissionPromptState = PermissionPromptState()
    private var missingPermissions: Set<RequiredPermission> = []
    private var needsAutomationPermission = false
    private var shortcut = ResolvedShortcut.default
    private var configuration = AppConfiguration.default
    private var configurationError: Error?
    private var isEnabled = true
    private var isLaunching = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        loadConfiguration()
        configureStatusItem()
        createMenu()
        refreshMonitoring()

        permissionTimer = Timer.scheduledTimer(
            timeInterval: 2,
            target: self,
            selector: #selector(permissionTimerFired),
            userInfo: nil,
            repeats: true
        )
        RunLoop.main.add(permissionTimer!, forMode: .common)
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        shortcutMonitor?.stop()
        hoverWindowFocusMonitor?.stop()
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else {
            return
        }

        let image = NSImage(
            systemSymbolName: "terminal",
            accessibilityDescription: "OpenTermHere"
        )
        image?.isTemplate = true
        button.image = image
        button.toolTip = "Open Finder folders in iTerm2"
    }

    private func createMenu() {
        let menu = NSMenu()

        let heading = NSMenuItem(
            title: "OpenTermHere",
            action: nil,
            keyEquivalent: ""
        )
        heading.isEnabled = false
        menu.addItem(heading)

        let status = NSMenuItem(
            title: "Checking accessibility access…",
            action: nil,
            keyEquivalent: ""
        )
        status.isEnabled = false
        menu.addItem(status)
        statusTextItem = status

        let shortcut = NSMenuItem(
            title: "Shortcut: \(self.shortcut.displayName)",
            action: nil,
            keyEquivalent: ""
        )
        shortcut.isEnabled = false
        menu.addItem(shortcut)
        shortcutTextItem = shortcut

        menu.addItem(.separator())

        let launch = NSMenuItem(
            title: "Open Current Finder Folder",
            action: #selector(openCurrentFinderFolder),
            keyEquivalent: ""
        )
        launch.target = self
        menu.addItem(launch)

        let enabled = NSMenuItem(
            title: "Enabled",
            action: #selector(toggleEnabled),
            keyEquivalent: ""
        )
        enabled.target = self
        enabled.state = .on
        menu.addItem(enabled)
        enabledItem = enabled

        let hoverFocus = NSMenuItem(
            title: hoverFocusMenuTitle,
            action: #selector(toggleHoverFocus),
            keyEquivalent: ""
        )
        hoverFocus.target = self
        menu.addItem(hoverFocus)
        hoverFocusItem = hoverFocus
        updateHoverFocusMenuState()

        menu.addItem(.separator())

        let openConfiguration = NSMenuItem(
            title: "Open Configuration File…",
            action: #selector(openConfigurationFile),
            keyEquivalent: ""
        )
        openConfiguration.target = self
        menu.addItem(openConfiguration)

        let reloadConfiguration = NSMenuItem(
            title: "Reload Configuration",
            action: #selector(reloadConfiguration),
            keyEquivalent: ""
        )
        reloadConfiguration.target = self
        menu.addItem(reloadConfiguration)

        menu.addItem(.separator())

        let checkPermissions = NSMenuItem(
            title: "Check Permissions…",
            action: #selector(AppDelegate.checkPermissions),
            keyEquivalent: ""
        )
        checkPermissions.target = self
        menu.addItem(checkPermissions)

        let permission = NSMenuItem(
            title: "Open Accessibility Settings…",
            action: #selector(openAccessibilitySettings),
            keyEquivalent: ""
        )
        permission.target = self
        menu.addItem(permission)
        permissionItem = permission

        let inputMonitoring = NSMenuItem(
            title: "Open Input Monitoring Settings…",
            action: #selector(openInputMonitoringSettings),
            keyEquivalent: ""
        )
        inputMonitoring.target = self
        menu.addItem(inputMonitoring)
        inputMonitoringItem = inputMonitoring

        menu.addItem(.separator())

        let about = NSMenuItem(
            title: "About",
            action: #selector(showAbout),
            keyEquivalent: ""
        )
        about.target = self
        menu.addItem(about)

        let quit = NSMenuItem(
            title: "Quit OpenTermHere",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
    }

    @objc private func permissionTimerFired() {
        refreshMonitoring()
    }

    private func refreshMonitoring() {
        let hasAccessibility = InputPermissions.accessibilityGranted
        let hasInputMonitoring = InputPermissions.inputMonitoringGranted
        let hasShortcutAccess = hasAccessibility && hasInputMonitoring
        permissionItem?.isHidden = hasAccessibility
        inputMonitoringItem?.isHidden = hasInputMonitoring

        missingPermissions = []
        if !hasAccessibility { missingPermissions.insert(.accessibility) }
        if !hasInputMonitoring { missingPermissions.insert(.inputMonitoring) }
        if needsAutomationPermission { missingPermissions.insert(.automation) }
        permissionWindow?.update(missing: missingPermissions)
        let shouldPresentPermissions = permissionPromptState.shouldPresent(
            missing: isEnabled ? missingPermissions : []
        )

        guard isEnabled else {
            shortcutMonitor?.stop()
            shortcutMonitor = nil
            hoverWindowFocusMonitor?.stop()
            hoverWindowFocusMonitor = nil
            updateStatus(
                isEnabled: false,
                hasPermissions: hasShortcutAccess,
                shortcutMonitoringIsActive: false,
                hoverFocusIsActive: false
            )
            return
        }

        if !hasShortcutAccess {
            shortcutMonitor?.stop()
            shortcutMonitor = nil
        } else {
            let monitor = shortcutMonitor ?? FinderShortcutMonitor(shortcut: shortcut) { [weak self] in
                self?.openTerminalHere()
            }
            shortcutMonitor = monitor.start() ? monitor : nil
        }

        if configuration.hoverFocus.enabled && hasAccessibility {
            if hoverWindowFocusMonitor == nil {
                let monitor = HoverWindowFocusMonitor(
                    delay: configuration.hoverFocus.delay
                )
                hoverWindowFocusMonitor = monitor.start() ? monitor : nil
            }
        } else {
            hoverWindowFocusMonitor?.stop()
            hoverWindowFocusMonitor = nil
        }

        updateStatus(
            isEnabled: true,
            hasPermissions: hasShortcutAccess,
            shortcutMonitoringIsActive: shortcutMonitor != nil,
            hoverFocusIsActive: hoverWindowFocusMonitor != nil
        )

        if shouldPresentPermissions {
            presentPermissions()
        }
    }

    private func updateStatus(
        isEnabled: Bool,
        hasPermissions: Bool,
        shortcutMonitoringIsActive: Bool,
        hoverFocusIsActive: Bool
    ) {
        if configurationError != nil {
            statusTextItem?.title = "Configuration error; using \(shortcut.displayName)"
        } else if !isEnabled {
            statusTextItem?.title = "OpenTermHere disabled"
        } else if !InputPermissions.accessibilityGranted {
            statusTextItem?.title = "Accessibility permission required"
        } else if !InputPermissions.inputMonitoringGranted {
            statusTextItem?.title = "Input Monitoring permission required"
        } else if needsAutomationPermission {
            statusTextItem?.title = "Finder and iTerm2 Automation permission required"
        } else if shortcutMonitoringIsActive && hoverFocusIsActive {
            statusTextItem?.title =
                "\(shortcut.displayName) and hover focus are active"
        } else if shortcutMonitoringIsActive {
            statusTextItem?.title = "\(shortcut.displayName) is active in Finder"
        } else if hoverFocusIsActive {
            statusTextItem?.title =
                "Hover focus active; could not activate \(shortcut.displayName)"
        } else if hasPermissions {
            statusTextItem?.title = "Could not activate keyboard monitoring"
        }
    }

    private func loadConfiguration() {
        do {
            let configuration = try ConfigurationLoader.loadOrCreate()
            let loadedShortcut = try configuration.shortcut.resolved()

            self.configuration = configuration
            shortcut = loadedShortcut
            configurationError = nil
        } catch {
            configurationError = error
        }

        shortcutTextItem?.title = "Shortcut: \(shortcut.displayName)"
        updateHoverFocusMenuState()
        shortcutMonitor?.stop()
        shortcutMonitor = nil
        hoverWindowFocusMonitor?.stop()
        hoverWindowFocusMonitor = nil
    }

    @objc private func openCurrentFinderFolder() {
        openTerminalHere()
    }

    private func openTerminalHere() {
        guard !isLaunching else {
            return
        }

        isLaunching = true
        workerQueue.async { [weak self] in
            guard let self else {
                return
            }

            let result = Result {
                try self.launcher.openCurrentFinderFolderInITerm()
            }

            DispatchQueue.main.async {
                self.isLaunching = false
                switch result {
                case .success:
                    self.needsAutomationPermission = false
                    self.refreshMonitoring()
                case let .failure(error as FinderTerminalError)
                    where error.requiresAutomationPermission:
                    self.needsAutomationPermission = true
                    self.refreshMonitoring()
                    self.presentPermissions()
                case let .failure(error):
                    self.show(error: error)
                }
            }
        }
    }

    private func show(error: Error) {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Could not open iTerm2"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    @objc private func openConfigurationFile() {
        do {
            try ConfigurationLoader.ensureFileExists()
            NSWorkspace.shared.open(ConfigurationLoader.defaultFileURL)
        } catch {
            showConfigurationError(error)
        }
    }

    @objc private func reloadConfiguration() {
        loadConfiguration()

        if let configurationError {
            showConfigurationError(configurationError)
        }

        refreshMonitoring()
    }

    private func showConfigurationError(_ error: Error) {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Could not load OpenTermHere configuration"
        alert.informativeText = """
        \(error.localizedDescription)

        Configuration file:
        \(ConfigurationLoader.defaultFileURL.path)
        """
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    @objc private func toggleEnabled() {
        isEnabled.toggle()
        enabledItem?.state = isEnabled ? .on : .off
        refreshMonitoring()
    }

    @objc private func toggleHoverFocus() {
        do {
            let updated = try ConfigurationLoader.setHoverFocusEnabled(
                !configuration.hoverFocus.enabled
            )
            configuration = updated
            shortcut = try updated.shortcut.resolved()
            configurationError = nil
            shortcutTextItem?.title = "Shortcut: \(shortcut.displayName)"
            shortcutMonitor?.stop()
            shortcutMonitor = nil
            hoverWindowFocusMonitor?.stop()
            hoverWindowFocusMonitor = nil
        } catch {
            showConfigurationError(error)
            return
        }

        updateHoverFocusMenuState()
        refreshMonitoring()
    }

    private var hoverFocusMenuTitle: String {
        let delay = configuration.hoverFocus.delay
        return "Focus Window on Hover (\(formatSeconds(delay)))"
    }

    private func updateHoverFocusMenuState() {
        hoverFocusItem?.title = hoverFocusMenuTitle
        hoverFocusItem?.state = configuration.hoverFocus.enabled ? .on : .off
    }

    private func formatSeconds(_ seconds: TimeInterval) -> String {
        if seconds.rounded() == seconds {
            return "\(Int(seconds))s"
        }
        return String(format: "%.1fs", seconds)
    }

    @objc private func openAccessibilitySettings() {
        openSettings(for: .accessibility)
    }

    @objc private func openInputMonitoringSettings() {
        openSettings(for: .inputMonitoring)
    }

    private func openSettings(for permission: RequiredPermission) {
        InputPermissions.request(permission)
        NSWorkspace.shared.open(permission.settingsURL)
    }

    @objc private func checkPermissions() {
        refreshMonitoring()
        presentPermissions()
    }

    private func presentPermissions() {
        if permissionWindow == nil {
            permissionWindow = PermissionWindowController(
                openSettings: { [weak self] permission in
                    self?.openSettings(for: permission)
                },
                retry: { [weak self] in
                    guard let self else { return }
                    if self.needsAutomationPermission {
                        self.openTerminalHere()
                    } else {
                        self.refreshMonitoring()
                    }
                }
            )
        }
        permissionWindow?.present(missing: missingPermissions)
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.icon = NSImage(
            systemSymbolName: "apple.terminal",
            accessibilityDescription: "OpenTermHere"
        )
        alert.messageText = "About OpenTermHere"
        alert.informativeText = "A handy tool for macOS. \n© C. Shen 2026."
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
