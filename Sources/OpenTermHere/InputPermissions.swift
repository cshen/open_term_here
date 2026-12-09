import ApplicationServices
import CoreGraphics

enum RequiredPermission: String, CaseIterable {
    case accessibility
    case inputMonitoring
    case automation

    var title: String {
        switch self {
        case .accessibility: return "Accessibility"
        case .inputMonitoring: return "Input Monitoring"
        case .automation: return "Automation"
        }
    }

    var explanation: String {
        switch self {
        case .accessibility:
            return "Allows the Finder shortcut to be intercepted and terminal windows to be focused."
        case .inputMonitoring:
            return "Allows the app to receive your keyboard shortcut while Finder is active."
        case .automation:
            return "Enable Finder and iTerm2 under OpenTermHere so it can open a tab in the current folder."
        }
    }

    var settingsURL: URL {
        let pane: String
        switch self {
        case .accessibility: pane = "Privacy_Accessibility"
        case .inputMonitoring: pane = "Privacy_ListenEvent"
        case .automation: pane = "Privacy_Automation"
        }
        return URL(
            string: "x-apple.systempreferences:com.apple.preference.security?\(pane)"
        )!
    }
}

/// Show new permission failures once, without reopening a dismissed window on
/// every timer tick. A grant followed by a revocation is a new failure.
struct PermissionPromptState {
    private var previousMissing: Set<RequiredPermission> = []

    mutating func shouldPresent(missing: Set<RequiredPermission>) -> Bool {
        let newlyMissing = missing.subtracting(previousMissing)
        previousMissing = missing
        return !newlyMissing.isEmpty
    }
}

enum InputPermissions {
    static var accessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    static var inputMonitoringGranted: Bool {
        CGPreflightListenEventAccess()
    }

    static func request(_ permission: RequiredPermission) {
        switch permission {
        case .accessibility where !accessibilityGranted:
            let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            let options = [promptKey: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        case .inputMonitoring where !inputMonitoringGranted:
            _ = CGRequestListenEventAccess()
        default:
            break
        }
    }
}
