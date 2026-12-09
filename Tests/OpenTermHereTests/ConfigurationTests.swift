import XCTest
@testable import OpenTermHere

final class ConfigurationTests: XCTestCase {
    func testResolvesDefaultConfiguration() throws {
        let shortcut = try AppConfiguration.default.shortcut.resolved()

        XCTAssertEqual(shortcut.keyCode, VirtualKey.t)
        XCTAssertEqual(shortcut.modifiers, [.command])
        XCTAssertEqual(shortcut.displayName, "Cmd+T")
        XCTAssertEqual(AppConfiguration.default.hoverFocus, .default)
    }

    func testResolvesNamedKeysAndModifierAliases() throws {
        let data = Data(
            """
            {
              "shortcut": {
                "key": "leftArrow",
                "modifiers": ["cmd", "opt"]
              }
            }
            """.utf8
        )

        let configuration = try JSONDecoder().decode(AppConfiguration.self, from: data)
        let shortcut = try configuration.shortcut.resolved()

        XCTAssertEqual(shortcut.keyCode, 123)
        XCTAssertEqual(shortcut.modifiers, [.command, .option])
        XCTAssertEqual(shortcut.displayName, "Cmd+Option+LeftArrow")
    }

    func testRejectsUnsupportedKey() {
        let settings = ShortcutSettings(key: "NotAKey", modifiers: [.command])

        XCTAssertThrowsError(try settings.resolved()) { error in
            guard let configurationError = error as? ConfigurationError,
                  case .unsupportedKey("NotAKey") = configurationError else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testDecodesLegacyConfigurationWithDefaultHoverFocus() throws {
        let data = Data(
            """
            {
              "shortcut": {
                "key": "K",
                "modifiers": ["control"]
              }
            }
            """.utf8
        )

        let configuration = try JSONDecoder().decode(AppConfiguration.self, from: data)

        XCTAssertEqual(configuration.hoverFocus, .default)
    }

    func testDecodesHoverFocusSettings() throws {
        let data = Data(
            """
            {
              "shortcut": {
                "key": "T",
                "modifiers": ["command"]
              },
              "hoverFocus": {
                "enabled": false,
                "delay": 3.5
              }
            }
            """.utf8
        )

        let configuration = try JSONDecoder().decode(AppConfiguration.self, from: data)

        XCTAssertFalse(configuration.hoverFocus.enabled)
        XCTAssertEqual(configuration.hoverFocus.delay, 3.5)
    }

    func testTogglePreservesExternalEditsAndUnknownFields() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("config.json")
        let original = """
        {"shortcut":{"key":"K","modifiers":["ctrl"]},
         "hoverFocus":{"enabled":true,"delay":3.5,"futureOption":"keep"},
         "futureSection":{"value":42}}
        """
        try Data(original.utf8).write(to: file)

        let updated = try ConfigurationLoader.setHoverFocusEnabled(false, at: file)
        XCTAssertEqual(updated.shortcut.key, "K")
        XCTAssertEqual(updated.hoverFocus, HoverFocusSettings(enabled: false, delay: 3.5))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let hover = try XCTUnwrap(root["hoverFocus"] as? [String: Any])
        XCTAssertEqual(hover["futureOption"] as? String, "keep")
        XCTAssertEqual((root["futureSection"] as? [String: Int])?["value"], 42)
    }

    func testToggleDoesNotOverwriteInvalidConfiguration() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("config.json")
        let original = Data("{invalid json".utf8)
        try original.write(to: file)

        XCTAssertThrowsError(try ConfigurationLoader.setHoverFocusEnabled(false, at: file))
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    func testRejectsInvalidHoverFocusDelay() {
        let settings = HoverFocusSettings(enabled: true, delay: 0)

        XCTAssertThrowsError(try settings.validated()) { error in
            guard let configurationError = error as? ConfigurationError,
                  case .invalidHoverFocusDelay(0) = configurationError else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }
}
