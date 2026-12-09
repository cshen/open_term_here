import AppKit

final class PermissionWindowController: NSWindowController {
    private let openSettings: (RequiredPermission) -> Void
    private let retry: () -> Void
    private var missing: Set<RequiredPermission>?

    init(
        openSettings: @escaping (RequiredPermission) -> Void,
        retry: @escaping () -> Void
    ) {
        self.openSettings = openSettings
        self.retry = retry

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 440),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "OpenTermHere Permissions"
        window.isReleasedWhenClosed = false
        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(missing: Set<RequiredPermission>) {
        guard self.missing != missing else { return }
        let previouslyMissing = self.missing
        self.missing = missing
        rebuildContent()

        // Leave Settings in front while the user grants access. Once all
        // missing permissions are resolved, dismiss the guidance automatically.
        if let previouslyMissing, !previouslyMissing.isEmpty, missing.isEmpty {
            close()
        }
    }

    func present(missing: Set<RequiredPermission>) {
        update(missing: missing)
        guard let window else { return }
        if !window.isVisible {
            window.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
    }

    private func rebuildContent() {
        guard let window, let missing else { return }
        let content = NSView()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        let heading = label(
            missing.isEmpty ? "Permissions are ready" : "Enable permissions for OpenTermHere",
            font: .boldSystemFont(ofSize: 20)
        )
        stack.addArrangedSubview(heading)
        stack.addArrangedSubview(label(
            missing.isEmpty
                ? "Keyboard and window access are enabled."
                : "Enable the permissions below in System Settings. OpenTermHere checks for changes automatically.",
            font: .systemFont(ofSize: 13)
        ))

        for permission in RequiredPermission.allCases
            where permission != .automation || missing.contains(.automation) {
            let row = permissionRow(permission, isMissing: missing.contains(permission))
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        if !missing.isEmpty {
            stack.addArrangedSubview(label(
                """
                If OpenTermHere is already enabled but access still fails, remove its old entry and add this app again. \
                Accessibility may appear as “Device Control and Data Access”.
                """,
                font: .systemFont(ofSize: 11),
                color: .secondaryLabelColor
            ))
            let path = label(
                "App location: \(Bundle.main.bundlePath)",
                font: .systemFont(ofSize: 11),
                color: .secondaryLabelColor
            )
            path.isSelectable = true
            stack.addArrangedSubview(path)
        }

        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = 10
        let dismiss = NSButton(
            title: missing.isEmpty ? "Done" : "Later",
            target: self,
            action: #selector(dismissWindow)
        )
        dismiss.bezelStyle = .rounded
        buttons.addArrangedSubview(dismiss)
        if !missing.isEmpty {
            let check = NSButton(
                title: missing.contains(.automation) ? "Try Again" : "Check Again",
                target: self,
                action: #selector(checkPermissions)
            )
            check.bezelStyle = .rounded
            buttons.addArrangedSubview(check)
        }
        stack.addArrangedSubview(buttons)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24),
            stack.widthAnchor.constraint(equalToConstant: 552)
        ])
        // Constrain wrapping labels to the available width before fitting.
        for view in stack.arrangedSubviews {
            view.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor).isActive = true
        }
        window.contentView = content
        content.layoutSubtreeIfNeeded()
        window.setContentSize(content.fittingSize)
    }

    private func permissionRow(_ permission: RequiredPermission, isMissing: Bool) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12

        let icon = NSImageView()
        icon.image = NSImage(
            systemSymbolName: isMissing ? "exclamationmark.circle.fill" : "checkmark.circle.fill",
            accessibilityDescription: isMissing ? "Permission needed" : "Permission granted"
        )
        icon.contentTintColor = isMissing ? .systemOrange : .systemGreen
        icon.setContentHuggingPriority(.required, for: .horizontal)
        row.addArrangedSubview(icon)

        let text = NSStackView()
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 4
        text.addArrangedSubview(label(permission.title, font: .boldSystemFont(ofSize: 13)))
        let explanation = label(
            isMissing ? permission.explanation : "Enabled",
            font: .systemFont(ofSize: 12),
            color: .secondaryLabelColor
        )
        text.addArrangedSubview(explanation)
        explanation.widthAnchor.constraint(equalTo: text.widthAnchor).isActive = true
        row.addArrangedSubview(text)

        if isMissing {
            let button = NSButton(
                title: "Open \(permission.title) Settings…",
                target: self,
                action: #selector(openPermissionSettings(_:))
            )
            button.identifier = NSUserInterfaceItemIdentifier(permission.rawValue)
            button.bezelStyle = .rounded
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            row.addArrangedSubview(button)
        }
        return row
    }

    private func label(
        _ text: String,
        font: NSFont,
        color: NSColor = .labelColor
    ) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = font
        label.textColor = color
        return label
    }

    @objc private func openPermissionSettings(_ sender: NSButton) {
        guard let identifier = sender.identifier?.rawValue,
              let permission = RequiredPermission(rawValue: identifier) else { return }
        openSettings(permission)
    }

    @objc private func checkPermissions() {
        retry()
    }

    @objc private func dismissWindow() {
        close()
    }
}
