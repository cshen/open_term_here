import ApplicationServices
import AppKit
import CoreGraphics

enum HoverFocusTargetPolicy {
    static let supportedTerminalBundleIdentifiers: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty"
    ]

    static func isSupportedTerminal(bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier else {
            return false
        }
        return supportedTerminalBundleIdentifiers.contains(bundleIdentifier)
    }
}

struct HoverWindowCandidate: Equatable {
    let processIdentifier: pid_t
    let windowNumber: Int
    let layer: Int
    let alpha: Double
    let bounds: CGRect

    func isEligible(at point: CGPoint, excludingPID excludedPID: pid_t) -> Bool {
        processIdentifier > 0
            && processIdentifier != excludedPID
            && layer == 0
            && alpha > 0
            && bounds.contains(point)
    }
}

enum HoverWindowResolver {
    static func target(
        in candidates: [HoverWindowCandidate],
        at point: CGPoint,
        excludingPID excludedPID: pid_t,
        hitProcessIdentifier: pid_t?
    ) -> HoverWindowCandidate? {
        // Window bounds alone cannot tell whether a terminal is exposed:
        // floating windows and menus can cover it without being on layer zero.
        // Require the system-wide AX hit test to agree with the window owner.
        guard let hitProcessIdentifier,
              hitProcessIdentifier > 0,
              hitProcessIdentifier != excludedPID else {
            return nil
        }

        // CGWindowListCopyWindowInfo returns windows in front-to-back order.
        for candidate in candidates {
            guard candidate.alpha > 0, candidate.bounds.contains(point) else {
                continue
            }

            // Do not fall through to an obscured app window when the pointer is
            // over one of OpenTermHere's own windows or menus.
            if candidate.processIdentifier == excludedPID {
                return nil
            }

            // Skip system chrome. In particular, the Dock exposes a full-screen
            // layer-20 window even when the visible Dock occupies only an edge.
            if candidate.isEligible(at: point, excludingPID: excludedPID) {
                return candidate.processIdentifier == hitProcessIdentifier
                    ? candidate : nil
            }
        }
        return nil
    }

    static func windowUnderPointer(
        at point: CGPoint,
        excludingPID excludedPID: pid_t
    ) -> HoverWindowCandidate? {
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(
            AXUIElementCreateSystemWide(),
            Float(point.x),
            Float(point.y),
            &element
        ) == .success, let element else {
            return nil
        }
        var hitProcessIdentifier: pid_t = 0
        guard AXUIElementGetPid(element, &hitProcessIdentifier) == .success else {
            return nil
        }

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfo = CGWindowListCopyWindowInfo(
            options,
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return nil
        }

        let candidates = windowInfo.compactMap { info -> HoverWindowCandidate? in
            guard
                let processIdentifier = (info[kCGWindowOwnerPID as String] as? NSNumber)?
                    .int32Value,
                let windowNumber = (info[kCGWindowNumber as String] as? NSNumber)?
                    .intValue,
                let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue,
                let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue,
                let boundsDictionary = info[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsDictionary)
            else {
                return nil
            }

            return HoverWindowCandidate(
                processIdentifier: processIdentifier,
                windowNumber: windowNumber,
                layer: layer,
                alpha: alpha,
                bounds: bounds
            )
        }

        return target(
            in: candidates,
            at: point,
            excludingPID: excludedPID,
            hitProcessIdentifier: hitProcessIdentifier
        )
    }
}

struct HoverFocusTracker {
    private let delay: TimeInterval
    private let movementTolerance: CGFloat
    private var previousLocation: CGPoint?
    private var stationarySince: TimeInterval?

    init(delay: TimeInterval, movementTolerance: CGFloat = 1) {
        self.delay = delay
        self.movementTolerance = movementTolerance
    }

    mutating func update(
        location: CGPoint,
        at time: TimeInterval
    ) -> CGPoint? {
        guard let previousLocation else {
            self.previousLocation = location
            return nil
        }

        if distance(from: previousLocation, to: location) > movementTolerance {
            self.previousLocation = location
            stationarySince = time
            return nil
        }

        guard let stationarySince, time - stationarySince >= delay else {
            return nil
        }

        // Focus at most once for each stationary period.
        self.stationarySince = nil
        return location
    }

    private func distance(from start: CGPoint, to end: CGPoint) -> CGFloat {
        hypot(end.x - start.x, end.y - start.y)
    }
}

final class HoverWindowFocusMonitor {
    private let delay: TimeInterval
    private var tracker: HoverFocusTracker
    private var timer: Timer?

    init(delay: TimeInterval) {
        self.delay = delay
        tracker = HoverFocusTracker(delay: delay)
    }

    @discardableResult
    func start() -> Bool {
        guard timer == nil else {
            return true
        }
        guard InputPermissions.accessibilityGranted else {
            return false
        }

        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.pollPointer()
        }
        // Pause while menus or a drag loop are active so hover focus cannot
        // interrupt the user's current interaction.
        RunLoop.main.add(timer, forMode: .default)
        self.timer = timer
        return true
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        tracker = HoverFocusTracker(delay: delay)
    }

    private func pollPointer() {
        guard let location = CGEvent(source: nil)?.location else {
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        guard let focusLocation = tracker.update(location: location, at: now),
              let target = HoverWindowResolver.windowUnderPointer(
                at: focusLocation,
                excludingPID: ProcessInfo.processInfo.processIdentifier
              ),
              let application = supportedTerminalApplication(
                processIdentifier: target.processIdentifier
              ) else {
            return
        }

        activate(
            application: application,
            windowAt: focusLocation
        )
    }

    private func supportedTerminalApplication(
        processIdentifier: pid_t
    ) -> NSRunningApplication? {
        guard
            let application = NSRunningApplication(
                processIdentifier: processIdentifier
            ),
            HoverFocusTargetPolicy.isSupportedTerminal(
                bundleIdentifier: application.bundleIdentifier
            )
        else {
            return nil
        }
        return application
    }

    private func activate(
        application: NSRunningApplication,
        windowAt location: CGPoint
    ) {
        let processIdentifier = application.processIdentifier
        // Recheck before activating: an app-scoped hit test can find a covered
        // terminal, and activating first would raise it before validation.
        guard let window = accessibilityWindow(
            processIdentifier: processIdentifier,
            at: location
        ) else {
            return
        }

        if NSWorkspace.shared.frontmostApplication?.processIdentifier
            != processIdentifier {
            application.activate(options: [.activateIgnoringOtherApps])
        }

        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    }

    private func accessibilityWindow(
        processIdentifier: pid_t,
        at location: CGPoint
    ) -> AXUIElement? {
        var element: AXUIElement?
        let result = AXUIElementCopyElementAtPosition(
            AXUIElementCreateSystemWide(),
            Float(location.x),
            Float(location.y),
            &element
        )
        guard result == .success, var current = element else {
            return nil
        }
        var hitProcessIdentifier: pid_t = 0
        guard AXUIElementGetPid(current, &hitProcessIdentifier) == .success,
              hitProcessIdentifier == processIdentifier else {
            return nil
        }

        for _ in 0..<32 {
            var roleValue: CFTypeRef?
            if AXUIElementCopyAttributeValue(
                current,
                kAXRoleAttribute as CFString,
                &roleValue
            ) == .success,
               let role = roleValue as? String,
               role == "AXWindow" || role == "AXSheet" || role == "AXDialog" {
                return current
            }

            var parentValue: CFTypeRef?
            guard AXUIElementCopyAttributeValue(
                current,
                kAXParentAttribute as CFString,
                &parentValue
            ) == .success,
                let parent = parentValue,
                CFGetTypeID(parent) == AXUIElementGetTypeID() else {
                return nil
            }
            current = unsafeBitCast(parent, to: AXUIElement.self)
        }

        return nil
    }
}
