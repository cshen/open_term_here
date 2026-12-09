import AppKit

let application = NSApplication.shared

if CommandLine.arguments.contains("--diagnose") {
    do {
        try Diagnostics.report()
    } catch {
        fputs("\(error.localizedDescription)\n", stderr)
        exit(EXIT_FAILURE)
    }
    exit(EXIT_SUCCESS)
}

let appDelegate = AppDelegate()

application.delegate = appDelegate
application.setActivationPolicy(.accessory)
application.run()
