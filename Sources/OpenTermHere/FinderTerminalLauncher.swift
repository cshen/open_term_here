import AppKit

struct FinderTerminalLauncher {
    private let scriptSource = """
    tell application "Finder"
        if (count of Finder windows) is 0 then
            set currentFolder to (path to desktop folder as alias)
        else
            try
                set currentFolder to (target of front Finder window as alias)
            on error
                set currentFolder to (path to desktop folder as alias)
            end try
        end if
        set currentPath to POSIX path of currentFolder
    end tell

    tell application id "com.googlecode.iterm2"
        activate

        if (count of windows) is 0 then
            create window with default profile
        end if

        tell current window
            set targetTab to (create tab with default profile)
        end tell

        tell current session of targetTab to write text ("cd -- " & quoted form of currentPath)
    end tell
    """

    func openCurrentFinderFolderInITerm() throws {
        guard let script = NSAppleScript(source: scriptSource) else {
            throw FinderTerminalError.couldNotCreateScript
        }

        var errorInfo: NSDictionary?
        _ = script.executeAndReturnError(&errorInfo)

        if let errorInfo {
            throw FinderTerminalError.fromAppleScriptError(errorInfo)
        }
    }
}

enum FinderTerminalError: LocalizedError {
    case couldNotCreateScript
    case appleScriptFailed(String)
    case automationPermissionDenied(String)

    static func fromAppleScriptError(_ errorInfo: NSDictionary) -> FinderTerminalError {
        let message = errorInfo[NSAppleScript.errorMessage] as? String
            ?? "The Finder or iTerm2 automation request failed."
        // errAEEventNotPermitted: the user denied this app's Automation access.
        if (errorInfo[NSAppleScript.errorNumber] as? NSNumber)?.intValue == -1743 {
            return .automationPermissionDenied(message)
        }
        return .appleScriptFailed(message)
    }

    var requiresAutomationPermission: Bool {
        if case .automationPermissionDenied = self { return true }
        return false
    }

    var errorDescription: String? {
        switch self {
        case .couldNotCreateScript:
            return "The Finder-to-iTerm2 script could not be created."
        case let .appleScriptFailed(message), let .automationPermissionDenied(message):
            return """
            \(message)

            Check that iTerm2 is installed and that OpenTermHere is allowed \
            to control Finder and iTerm2 in System Settings > Privacy & Security \
            > Automation.
            """
        }
    }
}
