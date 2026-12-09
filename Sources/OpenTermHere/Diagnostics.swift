import ApplicationServices
import AppKit
import CoreGraphics

enum Diagnostics {
    static func report() throws {
        // Probe the actual active tap as well as the permission preflights.
        // The probe passes all events through and is immediately invalidated.
        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1) << CGEventType.keyDown.rawValue,
            callback: { _, _, event, _ in Unmanaged.passUnretained(event) },
            userInfo: nil
        )
        let tapAvailable = tap != nil
        if let tap {
            CFMachPortInvalidate(tap)
        }

        var report: [String: Any] = [
            "executable": Bundle.main.executablePath ?? "",
            "bundleIdentifier": Bundle.main.bundleIdentifier ?? "",
            "permissionContext": "This process only. When run from a terminal, macOS may attribute permission checks to the terminal instead of the app.",
            "accessibilityGranted": InputPermissions.accessibilityGranted,
            "listenEventAccess": CGPreflightListenEventAccess(),
            "postEventAccess": CGPreflightPostEventAccess(),
            "activeEventTapAvailable": tapAvailable,
            "configurationPath": ConfigurationLoader.defaultFileURL.path,
            "frontmostApplication": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        ]
        do {
            let data = try Data(contentsOf: ConfigurationLoader.defaultFileURL)
            let configuration = try JSONDecoder().decode(AppConfiguration.self, from: data)
            report["shortcut"] = try configuration.shortcut.resolved().displayName
        } catch {
            report["configurationError"] = error.localizedDescription
        }
        let data = try JSONSerialization.data(
            withJSONObject: report,
            options: [.prettyPrinted, .sortedKeys]
        )
        print(String(decoding: data, as: UTF8.self))
    }
}
