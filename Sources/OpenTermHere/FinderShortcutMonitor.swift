import ApplicationServices
import AppKit
import CoreGraphics

enum FinderShortcutMatcher {
    static let finderBundleIdentifier = "com.apple.finder"
    static let relevantModifiers: CGEventFlags = [
        .maskCommand,
        .maskShift,
        .maskAlternate,
        .maskControl
    ]

    static func matches(
        bundleIdentifier: String?,
        keyCode: UInt16,
        flags: CGEventFlags,
        shortcut: ResolvedShortcut
    ) -> Bool {
        guard bundleIdentifier == finderBundleIdentifier, keyCode == shortcut.keyCode else {
            return false
        }

        return flags.intersection(relevantModifiers) == shortcut.eventFlags
    }
}

final class FinderShortcutMonitor {
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private let shortcut: ResolvedShortcut
    private let shortcutHandler: () -> Void

    init(shortcut: ResolvedShortcut, shortcutHandler: @escaping () -> Void) {
        self.shortcut = shortcut
        self.shortcutHandler = shortcutHandler
    }

    deinit {
        stop()
    }

    @discardableResult
    func start() -> Bool {
        guard InputPermissions.accessibilityGranted,
              InputPermissions.inputMonitoringGranted else {
            stop()
            return false
        }

        if let tap = eventTap, CFMachPortIsValid(tap) {
            CGEvent.tapEnable(tap: tap, enable: true)
            return CGEvent.tapIsEnabled(tap: tap)
        }

        stop()

        let eventMask = CGEventMask(1) << CGEventType.keyDown.rawValue
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: finderShortcutEventCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
        return CGEvent.tapIsEnabled(tap: tap)
    }

    func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }

        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }

        runLoopSource = nil
        eventTap = nil
    }

    func reenable() {
        guard let tap = eventTap else {
            return
        }
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func shouldConsume(_ event: CGEvent, bundleIdentifier: String?) -> Bool {
        let matches = FinderShortcutMatcher.matches(
            bundleIdentifier: bundleIdentifier,
            keyCode: UInt16(event.getIntegerValueField(.keyboardEventKeycode)),
            flags: event.flags,
            shortcut: shortcut
        )

        guard matches else {
            return false
        }

        if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            // Return from the event tap before starting application work.
            DispatchQueue.main.async(execute: shortcutHandler)
        }

        return true
    }
}

private func finderShortcutEventCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else {
        return Unmanaged.passUnretained(event)
    }

    let monitor = Unmanaged<FinderShortcutMonitor>
        .fromOpaque(userInfo)
        .takeUnretainedValue()

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        monitor.reenable()
        return Unmanaged.passUnretained(event)
    }

    if type == .keyDown, monitor.shouldConsume(
        event,
        bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    ) {
        return nil
    }

    return Unmanaged.passUnretained(event)
}
