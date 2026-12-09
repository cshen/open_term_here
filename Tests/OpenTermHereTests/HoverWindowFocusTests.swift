import CoreGraphics
import XCTest
@testable import OpenTermHere

final class HoverWindowFocusTests: XCTestCase {
    func testSupportedTerminalApplications() {
        for bundleIdentifier in [
            "com.apple.Terminal",
            "com.googlecode.iterm2",
            "com.mitchellh.ghostty",
            "net.kovidgoyal.kitty"
        ] {
            XCTAssertTrue(
                HoverFocusTargetPolicy.isSupportedTerminal(
                    bundleIdentifier: bundleIdentifier
                ),
                "\(bundleIdentifier) should support hover focus"
            )
        }
    }

    func testUnsupportedApplicationsDoNotSupportHoverFocus() {
        for bundleIdentifier in [
            "com.apple.Safari",
            "com.apple.finder",
            "com.microsoft.VSCode",
            nil
        ] {
            XCTAssertFalse(
                HoverFocusTargetPolicy.isSupportedTerminal(
                    bundleIdentifier: bundleIdentifier
                )
            )
        }
    }

    func testTrackerWaitsUntilPointerHasMovedAndStoppedForDelay() {
        var tracker = HoverFocusTracker(delay: 2)

        XCTAssertNil(tracker.update(location: CGPoint(x: 10, y: 10), at: 0))
        XCTAssertNil(tracker.update(location: CGPoint(x: 10, y: 10), at: 5))
        XCTAssertNil(tracker.update(location: CGPoint(x: 20, y: 20), at: 6))
        XCTAssertNil(tracker.update(location: CGPoint(x: 20, y: 20), at: 7.9))
        XCTAssertEqual(
            tracker.update(location: CGPoint(x: 20, y: 20), at: 8),
            CGPoint(x: 20, y: 20)
        )
    }

    func testTrackerRestartsDelayWhenPointerMoves() {
        var tracker = HoverFocusTracker(delay: 2)

        _ = tracker.update(location: CGPoint(x: 10, y: 10), at: 0)
        _ = tracker.update(location: CGPoint(x: 20, y: 20), at: 1)
        _ = tracker.update(location: CGPoint(x: 30, y: 30), at: 2)

        XCTAssertNil(tracker.update(location: CGPoint(x: 30, y: 30), at: 3.9))
        XCTAssertEqual(
            tracker.update(location: CGPoint(x: 30, y: 30), at: 4),
            CGPoint(x: 30, y: 30)
        )
    }

    func testTrackerOnlyTriggersOnceForStationaryPeriod() {
        var tracker = HoverFocusTracker(delay: 2)

        _ = tracker.update(location: CGPoint(x: 10, y: 10), at: 0)
        _ = tracker.update(location: CGPoint(x: 20, y: 20), at: 1)

        XCTAssertEqual(
            tracker.update(location: CGPoint(x: 20, y: 20), at: 3),
            CGPoint(x: 20, y: 20)
        )
        XCTAssertNil(tracker.update(location: CGPoint(x: 20, y: 20), at: 5))
    }

    func testResolverChoosesTopmostEligibleWindowUnderPointer() {
        let point = CGPoint(x: 50, y: 50)
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let candidates = [
            HoverWindowCandidate(
                processIdentifier: 99,
                windowNumber: 1,
                layer: 25,
                alpha: 1,
                bounds: bounds
            ),
            HoverWindowCandidate(
                processIdentifier: 2,
                windowNumber: 2,
                layer: 0,
                alpha: 1,
                bounds: bounds
            ),
            HoverWindowCandidate(
                processIdentifier: 3,
                windowNumber: 3,
                layer: 0,
                alpha: 1,
                bounds: bounds
            )
        ]

        XCTAssertEqual(
            HoverWindowResolver.target(
                in: candidates,
                at: point,
                excludingPID: 1,
                hitProcessIdentifier: 2
            )?.windowNumber,
            2
        )
    }

    func testResolverSkipsCurrentApplicationAndTransparentWindows() {
        let point = CGPoint(x: 50, y: 50)
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let candidates = [
            HoverWindowCandidate(
                processIdentifier: 1,
                windowNumber: 1,
                layer: 0,
                alpha: 0,
                bounds: bounds
            ),
            HoverWindowCandidate(
                processIdentifier: 2,
                windowNumber: 2,
                layer: 0,
                alpha: 1,
                bounds: bounds
            )
        ]

        XCTAssertNil(
            HoverWindowResolver.target(
                in: candidates,
                at: point,
                excludingPID: 2,
                hitProcessIdentifier: 2
            )
        )
    }

    func testResolverDoesNotFallThroughOwnMenuToWindowBehindIt() {
        let point = CGPoint(x: 50, y: 50)
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let candidates = [
            HoverWindowCandidate(
                processIdentifier: 1,
                windowNumber: 1,
                layer: 101,
                alpha: 1,
                bounds: bounds
            ),
            HoverWindowCandidate(
                processIdentifier: 2,
                windowNumber: 2,
                layer: 0,
                alpha: 1,
                bounds: bounds
            )
        ]

        XCTAssertNil(
            HoverWindowResolver.target(
                in: candidates,
                at: point,
                excludingPID: 1,
                hitProcessIdentifier: 1
            )
        )
    }

    func testResolverSkipsFullScreenSystemLayerAboveAppWindow() {
        let point = CGPoint(x: 50, y: 50)
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let candidates = [
            HoverWindowCandidate(
                processIdentifier: 99,
                windowNumber: 1,
                layer: 20,
                alpha: 1,
                bounds: bounds
            ),
            HoverWindowCandidate(
                processIdentifier: 2,
                windowNumber: 2,
                layer: 0,
                alpha: 1,
                bounds: bounds
            )
        ]

        XCTAssertEqual(
            HoverWindowResolver.target(
                in: candidates,
                at: point,
                excludingPID: 1,
                hitProcessIdentifier: 2
            )?.windowNumber,
            2
        )
    }

    func testResolverDoesNotFocusTerminalCoveredByNormalAppWindow() {
        let point = CGPoint(x: 50, y: 50)
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let candidates = [
            HoverWindowCandidate(
                processIdentifier: 10, windowNumber: 1,
                layer: 0, alpha: 1, bounds: bounds
            ),
            HoverWindowCandidate(
                processIdentifier: 20, windowNumber: 2,
                layer: 0, alpha: 1, bounds: bounds
            )
        ]

        let target = HoverWindowResolver.target(
            in: candidates, at: point, excludingPID: 1,
            hitProcessIdentifier: 10
        )
        XCTAssertEqual(target?.processIdentifier, 10)
        XCTAssertNotEqual(target?.processIdentifier, 20)
    }

    func testResolverDoesNotFocusTerminalCoveredByFloatingWindowOrMenu() {
        let point = CGPoint(x: 50, y: 50)
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        for layer in [3, 8, 20, 25, 101] {
            let candidates = [
                HoverWindowCandidate(
                    processIdentifier: 10, windowNumber: 1,
                    layer: layer, alpha: 1, bounds: bounds
                ),
                HoverWindowCandidate(
                    processIdentifier: 20, windowNumber: 2,
                    layer: 0, alpha: 1, bounds: bounds
                )
            ]

            XCTAssertNil(
                HoverWindowResolver.target(
                    in: candidates, at: point, excludingPID: 1,
                    hitProcessIdentifier: 10
                ),
                "A covering window on layer \(layer) must block the terminal"
            )
        }
    }

    func testResolverDoesNotFallThroughWhenHitOwnerDiffersFromWindowList() {
        let point = CGPoint(x: 50, y: 50)
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let candidates = [
            HoverWindowCandidate(
                processIdentifier: 10, windowNumber: 1,
                layer: 0, alpha: 1, bounds: bounds
            ),
            HoverWindowCandidate(
                processIdentifier: 20, windowNumber: 2,
                layer: 0, alpha: 1, bounds: bounds
            )
        ]

        XCTAssertNil(HoverWindowResolver.target(
            in: candidates, at: point, excludingPID: 1,
            hitProcessIdentifier: 20
        ))
    }

    func testResolverFailsClosedWhenAccessibilityHitTestFails() {
        let point = CGPoint(x: 50, y: 50)
        let candidates = [
            HoverWindowCandidate(
                processIdentifier: 20, windowNumber: 2,
                layer: 0, alpha: 1,
                bounds: CGRect(x: 0, y: 0, width: 100, height: 100)
            )
        ]

        for hitProcessIdentifier in [nil, 0, -1] as [pid_t?] {
            XCTAssertNil(HoverWindowResolver.target(
                in: candidates, at: point, excludingPID: 1,
                hitProcessIdentifier: hitProcessIdentifier
            ))
        }
    }

    func testResolverCanFocusExposedPartOfPartiallyCoveredTerminal() {
        let point = CGPoint(x: 75, y: 50)
        let candidates = [
            HoverWindowCandidate(
                processIdentifier: 10, windowNumber: 1,
                layer: 3, alpha: 1,
                bounds: CGRect(x: 0, y: 0, width: 50, height: 100)
            ),
            HoverWindowCandidate(
                processIdentifier: 20, windowNumber: 2,
                layer: 0, alpha: 1,
                bounds: CGRect(x: 0, y: 0, width: 100, height: 100)
            )
        ]

        XCTAssertEqual(HoverWindowResolver.target(
            in: candidates, at: point, excludingPID: 1,
            hitProcessIdentifier: 20
        )?.windowNumber, 2)
    }
}
