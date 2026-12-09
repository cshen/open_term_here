import AppKit
import XCTest
@testable import OpenTermHere

final class PermissionTests: XCTestCase {
    func testStartupWithMissingKeyboardPermissionsPresentsGuidanceOnce() {
        var state = PermissionPromptState()
        let missing: Set<RequiredPermission> = [.accessibility, .inputMonitoring]

        XCTAssertTrue(state.shouldPresent(missing: missing))
        for _ in 0..<10 {
            XCTAssertFalse(state.shouldPresent(missing: missing))
        }
        // Granting only one permission must not reopen a dismissed window.
        XCTAssertFalse(state.shouldPresent(missing: [.inputMonitoring]))
        XCTAssertFalse(state.shouldPresent(missing: []))
    }

    func testAlreadyGrantedPermissionsDoNotShowStartupGuidance() {
        var state = PermissionPromptState()
        XCTAssertFalse(state.shouldPresent(missing: []))
    }

    func testRevokedPermissionPresentsGuidanceAgain() {
        var state = PermissionPromptState()
        XCTAssertTrue(state.shouldPresent(missing: [.inputMonitoring]))
        XCTAssertFalse(state.shouldPresent(missing: []))
        XCTAssertTrue(state.shouldPresent(missing: [.inputMonitoring]))
        XCTAssertFalse(state.shouldPresent(missing: [.inputMonitoring]))
    }

    func testNewAutomationFailurePresentsGuidanceWhileAnotherPermissionIsMissing() {
        var state = PermissionPromptState()
        XCTAssertTrue(state.shouldPresent(missing: [.inputMonitoring]))
        XCTAssertTrue(state.shouldPresent(missing: [.inputMonitoring, .automation]))
        XCTAssertFalse(state.shouldPresent(missing: [.inputMonitoring, .automation]))
    }

    func testAutomationDenialIsRecognizedAndPreservesSystemMessage() {
        let error = FinderTerminalError.fromAppleScriptError([
            NSAppleScript.errorNumber: NSNumber(value: -1743),
            NSAppleScript.errorMessage: "Not authorized to send Apple events to Finder."
        ])

        XCTAssertTrue(error.requiresAutomationPermission)
        XCTAssertTrue(error.localizedDescription.contains("Not authorized"))
    }

    func testOtherAppleScriptFailuresDoNotAskForAutomationPermission() {
        for code in [-600, -1708, -2741] {
            let error = FinderTerminalError.fromAppleScriptError([
                NSAppleScript.errorNumber: NSNumber(value: code),
                NSAppleScript.errorMessage: "The command failed."
            ])
            XCTAssertFalse(error.requiresAutomationPermission)
        }
        XCTAssertFalse(FinderTerminalError.fromAppleScriptError([:]).requiresAutomationPermission)
        XCTAssertFalse(FinderTerminalError.couldNotCreateScript.requiresAutomationPermission)
    }
}
