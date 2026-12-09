import CoreGraphics
import XCTest
@testable import OpenTermHere

final class FinderShortcutMatcherTests: XCTestCase {
    func testMatchesCommandTInFinder() {
        XCTAssertTrue(
            FinderShortcutMatcher.matches(
                bundleIdentifier: "com.apple.finder",
                keyCode: VirtualKey.t,
                flags: [.maskCommand],
                shortcut: .default
            )
        )
    }

    func testDoesNotMatchCommandTInAnotherApplication() {
        XCTAssertFalse(
            FinderShortcutMatcher.matches(
                bundleIdentifier: "com.apple.Terminal",
                keyCode: VirtualKey.t,
                flags: [.maskCommand],
                shortcut: .default
            )
        )
    }

    func testDoesNotMatchOtherFinderShortcutVariants() {
        XCTAssertFalse(
            FinderShortcutMatcher.matches(
                bundleIdentifier: "com.apple.finder",
                keyCode: VirtualKey.t,
                flags: [.maskCommand, .maskShift],
                shortcut: .default
            )
        )
    }

    func testDoesNotMatchOtherKeysInFinder() {
        XCTAssertFalse(
            FinderShortcutMatcher.matches(
                bundleIdentifier: "com.apple.finder",
                keyCode: 0,
                flags: [.maskCommand],
                shortcut: .default
            )
        )
    }

    func testMatchesConfiguredShortcut() throws {
        let keyCode = try XCTUnwrap(VirtualKey.keyCode(for: "K"))
        let shortcut = ResolvedShortcut(
            keyCode: keyCode,
            modifiers: [.control, .shift]
        )

        XCTAssertTrue(
            FinderShortcutMatcher.matches(
                bundleIdentifier: "com.apple.finder",
                keyCode: keyCode,
                flags: [.maskControl, .maskShift],
                shortcut: shortcut
            )
        )
    }

    func testDoesNotMatchDefaultShortcutWhenConfigurationChanges() {
        let shortcut = ResolvedShortcut(
            keyCode: VirtualKey.t,
            modifiers: [.option, .command]
        )

        XCTAssertFalse(
            FinderShortcutMatcher.matches(
                bundleIdentifier: "com.apple.finder",
                keyCode: VirtualKey.t,
                flags: [.maskCommand],
                shortcut: shortcut
            )
        )
    }

    func testCommandTConsumesRepeatsButLaunchesOnlyOnceAfterCallbackReturns() throws {
        var launchCount = 0
        let monitor = FinderShortcutMonitor(shortcut: .default) {
            launchCount += 1
        }
        let event = try keyEvent(keyCode: VirtualKey.t, flags: [.maskCommand])

        XCTAssertTrue(monitor.shouldConsume(event, bundleIdentifier: "com.apple.finder"))
        event.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        XCTAssertTrue(monitor.shouldConsume(event, bundleIdentifier: "com.apple.finder"))
        XCTAssertEqual(launchCount, 0, "Application work must run after the event tap returns.")

        let dispatched = expectation(description: "Shortcut handler dispatched")
        DispatchQueue.main.async {
            XCTAssertEqual(launchCount, 1)
            dispatched.fulfill()
        }
        wait(for: [dispatched], timeout: 2)
    }

    func testOtherApplicationsAndShortcutVariantsDoNotLaunchTerminal() throws {
        var launchCount = 0
        let monitor = FinderShortcutMonitor(shortcut: .default) {
            launchCount += 1
        }
        let event = try keyEvent(keyCode: VirtualKey.t, flags: [.maskCommand])

        for bundleIdentifier in ["com.apple.Terminal", "com.googlecode.iterm2", nil] {
            XCTAssertFalse(monitor.shouldConsume(event, bundleIdentifier: bundleIdentifier))
        }
        event.flags = [.maskCommand, .maskShift]
        XCTAssertFalse(monitor.shouldConsume(event, bundleIdentifier: "com.apple.finder"))

        let dispatched = expectation(description: "Shortcut dispatch queue drained")
        DispatchQueue.main.async {
            XCTAssertEqual(launchCount, 0)
            dispatched.fulfill()
        }
        wait(for: [dispatched], timeout: 2)
    }

    func testCapsLockDoesNotPreventCommandTFromOpeningTerminal() throws {
        let launched = expectation(description: "Command-T with Caps Lock")
        let monitor = FinderShortcutMonitor(shortcut: .default) {
            launched.fulfill()
        }
        let event = try keyEvent(
            keyCode: VirtualKey.t,
            flags: [.maskCommand, .maskAlphaShift]
        )

        XCTAssertTrue(monitor.shouldConsume(event, bundleIdentifier: "com.apple.finder"))
        wait(for: [launched], timeout: 2)
    }

    private func keyEvent(keyCode: UInt16, flags: CGEventFlags) throws -> CGEvent {
        let event = try XCTUnwrap(
            CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true)
        )
        event.flags = flags
        return event
    }
}
