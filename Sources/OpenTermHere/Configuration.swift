import CoreGraphics
import Foundation

enum ShortcutModifier: String, Codable, CaseIterable {
    case command
    case control
    case option
    case shift

    var eventFlag: CGEventFlags {
        switch self {
        case .command:
            return .maskCommand
        case .control:
            return .maskControl
        case .option:
            return .maskAlternate
        case .shift:
            return .maskShift
        }
    }

    var displayName: String {
        switch self {
        case .command:
            return "Cmd"
        case .control:
            return "Ctrl"
        case .option:
            return "Option"
        case .shift:
            return "Shift"
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        switch value {
        case "command", "cmd", "⌘":
            self = .command
        case "control", "ctrl", "⌃":
            self = .control
        case "option", "opt", "alt", "⌥":
            self = .option
        case "shift", "⇧":
            self = .shift
        default:
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: """
                Unsupported shortcut modifier "\(value)". Use command, control, \
                option, or shift.
                """
            )
        }
    }
}

struct ShortcutSettings: Codable, Equatable {
    var key: String
    var modifiers: [ShortcutModifier]

    func resolved() throws -> ResolvedShortcut {
        guard let keyCode = VirtualKey.keyCode(for: key) else {
            throw ConfigurationError.unsupportedKey(key)
        }

        return ResolvedShortcut(
            keyCode: keyCode,
            modifiers: Set(modifiers)
        )
    }
}

struct HoverFocusSettings: Codable, Equatable {
    var enabled: Bool
    var delay: TimeInterval

    static let `default` = HoverFocusSettings(
        enabled: true,
        delay: 2
    )

    init(enabled: Bool, delay: TimeInterval) {
        self.enabled = enabled
        self.delay = delay
    }

    private enum CodingKeys: String, CodingKey {
        case enabled
        case delay
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled)
            ?? Self.default.enabled
        delay = try container.decodeIfPresent(TimeInterval.self, forKey: .delay)
            ?? Self.default.delay
    }

    func validated() throws -> HoverFocusSettings {
        guard delay.isFinite, (0.5...10).contains(delay) else {
            throw ConfigurationError.invalidHoverFocusDelay(delay)
        }
        return self
    }
}

struct AppConfiguration: Codable, Equatable {
    var shortcut: ShortcutSettings
    var hoverFocus: HoverFocusSettings

    static let `default` = AppConfiguration(
        shortcut: ShortcutSettings(
            key: "T",
            modifiers: [.command]
        ),
        hoverFocus: .default
    )

    private enum CodingKeys: String, CodingKey {
        case shortcut
        case hoverFocus
    }

    init(shortcut: ShortcutSettings, hoverFocus: HoverFocusSettings) {
        self.shortcut = shortcut
        self.hoverFocus = hoverFocus
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        shortcut = try container.decode(ShortcutSettings.self, forKey: .shortcut)
        hoverFocus = try container.decodeIfPresent(
            HoverFocusSettings.self,
            forKey: .hoverFocus
        ) ?? .default
    }
}

struct ResolvedShortcut: Equatable {
    let keyCode: UInt16
    let modifiers: Set<ShortcutModifier>

    static let `default` = ResolvedShortcut(
        keyCode: VirtualKey.t,
        modifiers: [.command]
    )

    var eventFlags: CGEventFlags {
        modifiers.reduce(into: CGEventFlags()) { flags, modifier in
            flags.formUnion(modifier.eventFlag)
        }
    }

    var displayName: String {
        let modifierNames = ShortcutModifier.allCases
            .filter(modifiers.contains)
            .map(\.displayName)
        let keyName = VirtualKey.displayName(for: keyCode)
        return (modifierNames + [keyName]).joined(separator: "+")
    }
}

enum ConfigurationError: LocalizedError {
    case unsupportedKey(String)
    case invalidConfiguration(String)
    case invalidHoverFocusDelay(TimeInterval)

    var errorDescription: String? {
        switch self {
        case let .unsupportedKey(key):
            return """
            Unsupported shortcut key "\(key)". Use a letter, number, punctuation \
            key, F1-F20, or a named key such as Return, Space, Delete, or LeftArrow.
            """
        case let .invalidConfiguration(message):
            return "The configuration file is invalid: \(message)"
        case let .invalidHoverFocusDelay(delay):
            return """
            The hover focus delay must be between 0.5 and 10 seconds; \
            received \(delay).
            """
        }
    }
}

enum ConfigurationLoader {
    static var defaultFileURL: URL {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)

        return applicationSupport
            .appendingPathComponent("OpenTermHere", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    static func ensureFileExists(at fileURL: URL = defaultFileURL) throws {
        let directoryURL = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )

        if !FileManager.default.fileExists(atPath: fileURL.path) {
            try defaultConfigurationData().write(to: fileURL, options: .atomic)
        }
    }

    static func loadOrCreate(at fileURL: URL = defaultFileURL) throws -> AppConfiguration {
        try ensureFileExists(at: fileURL)
        let data = try Data(contentsOf: fileURL)
        return try decodeAndValidate(data)
    }

    private static func decodeAndValidate(_ data: Data) throws -> AppConfiguration {
        let configuration: AppConfiguration
        do {
            configuration = try JSONDecoder().decode(AppConfiguration.self, from: data)
        } catch {
            throw ConfigurationError.invalidConfiguration(describe(error))
        }
        _ = try configuration.shortcut.resolved()
        _ = try configuration.hoverFocus.validated()
        return configuration
    }

    /// Update only the requested setting in the current file, preserving edits
    /// and fields that this version of the app does not understand.
    static func setHoverFocusEnabled(
        _ enabled: Bool,
        at fileURL: URL = defaultFileURL
    ) throws -> AppConfiguration {
        try ensureFileExists(at: fileURL)
        let data = try Data(contentsOf: fileURL)
        let current = try decodeAndValidate(data)
        guard var root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ConfigurationError.invalidConfiguration("Expected a JSON object.")
        }
        var hoverFocus = root["hoverFocus"] as? [String: Any] ?? [:]
        hoverFocus["enabled"] = enabled
        root["hoverFocus"] = hoverFocus

        let updatedData = try JSONSerialization.data(
            withJSONObject: root,
            options: [.prettyPrinted, .sortedKeys]
        )
        try updatedData.write(to: fileURL, options: .atomic)
        var updated = current
        updated.hoverFocus.enabled = enabled
        return updated
    }

    static func save(
        _ configuration: AppConfiguration,
        at fileURL: URL = defaultFileURL
    ) throws {
        _ = try configuration.shortcut.resolved()
        _ = try configuration.hoverFocus.validated()

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(configuration)
        try data.write(to: fileURL, options: .atomic)
    }

    private static func defaultConfigurationData() throws -> Data {
        if let templateURL = Bundle.main.url(forResource: "config", withExtension: "json"),
           let templateData = try? Data(contentsOf: templateURL) {
            return templateData
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(AppConfiguration.default)
    }

    private static func describe(_ error: Error) -> String {
        guard let decodingError = error as? DecodingError else {
            return error.localizedDescription
        }

        func codingPath(_ context: DecodingError.Context) -> String {
            let path = context.codingPath.map(\.stringValue).joined(separator: ".")
            return path.isEmpty ? "configuration" : path
        }

        switch decodingError {
        case let .dataCorrupted(context):
            return "\(codingPath(context)): \(context.debugDescription)"
        case let .keyNotFound(key, context):
            return "\(codingPath(context)): missing required \"\(key.stringValue)\" key."
        case let .typeMismatch(type, context):
            return "\(codingPath(context)): expected \(type)."
        case let .valueNotFound(type, context):
            return "\(codingPath(context)): expected \(type), found null."
        @unknown default:
            return decodingError.localizedDescription
        }
    }
}

enum VirtualKey {
    static let t: UInt16 = 17

    private static let keyCodesByName: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5,
        "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
        "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18,
        "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "equal": 24,
        "=": 24, "9": 25, "7": 26, "minus": 27, "-": 27, "8": 28,
        "0": 29, "rightbracket": 30, "]": 30, "o": 31, "u": 32,
        "leftbracket": 33, "[": 33, "i": 34, "p": 35, "return": 36,
        "enter": 36, "l": 37, "j": 38, "quote": 39, "'": 39,
        "k": 40, "semicolon": 41, ";": 41, "backslash": 42, "\\": 42,
        "comma": 43, ",": 43, "slash": 44, "/": 44, "n": 45, "m": 46,
        "period": 47, ".": 47, "tab": 48, "space": 49, "backtick": 50,
        "`": 50, "delete": 51, "backspace": 51, "escape": 53, "esc": 53,
        "f17": 64, "keypaddecimal": 65, "f18": 79, "f19": 80,
        "f5": 96, "f6": 97, "f7": 98, "f3": 99, "f8": 100,
        "f9": 101, "f11": 103, "f13": 105, "f16": 106, "f14": 107,
        "f10": 109, "f12": 111, "f15": 113, "help": 114, "home": 115,
        "pageup": 116, "forwarddelete": 117, "end": 119, "pagedown": 121,
        "leftarrow": 123, "left": 123, "rightarrow": 124, "right": 124,
        "downarrow": 125, "down": 125, "uparrow": 126, "up": 126,
        "f1": 122, "f2": 120, "f4": 118, "f20": 90
    ]

    private static let displayNamesByKeyCode: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z",
        7: "X", 8: "C", 9: "V", 11: "B", 12: "Q", 13: "W",
        14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2",
        20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9",
        26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O",
        32: "U", 33: "[", 34: "I", 35: "P", 36: "Return", 37: "L",
        38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",",
        44: "/", 45: "N", 46: "M", 47: ".", 48: "Tab", 49: "Space",
        50: "`", 51: "Delete",
        53: "Escape", 64: "F17", 65: "KeypadDecimal", 79: "F18",
        80: "F19", 90: "F20", 96: "F5", 97: "F6", 98: "F7",
        99: "F3", 100: "F8", 101: "F9", 103: "F11", 105: "F13",
        106: "F16", 107: "F14", 109: "F10", 111: "F12", 113: "F15",
        114: "Help", 115: "Home", 116: "PageUp", 117: "ForwardDelete",
        118: "F4", 119: "End", 120: "F2", 121: "PageDown", 122: "F1",
        123: "LeftArrow", 124: "RightArrow", 125: "DownArrow", 126: "UpArrow"
    ]

    static func keyCode(for key: String) -> UInt16? {
        let normalizedKey = key
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return keyCodesByName[normalizedKey]
    }

    static func displayName(for keyCode: UInt16) -> String {
        displayNamesByKeyCode[keyCode] ?? "Key \(keyCode)"
    }
}
