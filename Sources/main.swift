import AppKit
import ServiceManagement

// `Clipshelf --start-at-login` turns the login item on from Terminal, then exits.
if CommandLine.arguments.contains("--start-at-login") {
    do { try SMAppService.mainApp.register() } catch { print(error.localizedDescription); exit(1) }
    print(SMAppService.mainApp.status == .enabled ? "Start at login: on" : "Allow it in System Settings > General > Login Items")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
