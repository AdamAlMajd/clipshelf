import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

private let paneSize = NSSize(width: 480, height: 420)
private let authorURL = URL(string: "https://www.linkedin.com/in/adamsliprofile/")!

final class PreferencesController: NSObject, NSWindowDelegate {
    private let window: NSWindow

    init(app: AppDelegate) {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        func add(_ title: String, _ symbol: String, _ view: some View) {
            let host = NSHostingController(rootView: view.frame(width: paneSize.width, height: paneSize.height))
            host.title = "Preferences"
            host.preferredContentSize = paneSize
            let item = NSTabViewItem(viewController: host)
            item.label = title
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            tabs.addTabViewItem(item)
        }
        add("General", "gearshape", GeneralPane(store: app.store, app: app))
        add("Ignored Apps", "eye.slash", IgnoredPane(store: app.store))
        add("Clips Management", "list.clipboard", ClipsPane(store: app.store))
        add("About", "info.circle", AboutPane(store: app.store))
        window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        super.init()
        window.delegate = self
        window.center()
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.makeFirstResponder(nil)  // commit a number still being typed
        return true
    }
}

struct GeneralPane: View {
    @ObservedObject var store: Store
    let app: AppDelegate
    @State private var remember: Int
    @State private var display: Int
    @State private var atLogin = false
    @State private var loginError: String?
    @State private var blocked = false
    @FocusState private var focus: Field?

    private enum Field { case remember, display }

    init(store: Store, app: AppDelegate) {
        self.store = store
        self.app = app
        _remember = State(initialValue: store.remember)
        _display = State(initialValue: store.display)
    }

    var body: some View {
        Form {
            Section("Clippings") {
                number("Remember:", $remember, .remember)
                number("Display:", $display, .display)
            }
            Section("Options") {
                Toggle("Start \(appName) at system startup", isOn: Binding(get: { atLogin }, set: setLogin))
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
                Toggle("Record clipboard history", isOn: Binding(
                    get: { store.recording }, set: { store.recording = $0; app.updateStatusIcon() }))
                Toggle("Paste into the active app after choosing a clipping", isOn: $store.autoPaste)
                if store.autoPaste {
                    Text("Needs Accessibility permission. macOS asks the first time.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                LabeledContent("Search shortcut") { ShortcutRecorder(app: app) }
            }
            if blocked {
                Section {
                    Text("macOS is blocking clipboard access. Set \(appName) to \u{201C}Allow\u{201D}.")
                    Button("Open Privacy Settings") { app.openPrivacySettings() }
                }
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.checkbox)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in refresh() }
        .onChange(of: focus) { old, _ in
            if old == .remember { commitRemember() }
            if old == .display { commitDisplay() }
        }
    }

    private func number(_ label: String, _ value: Binding<Int>, _ field: Field) -> some View {
        LabeledContent(label) {
            HStack {
                TextField(label, value: value, format: .number)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 72)
                    .focused($focus, equals: field)
                    .onSubmit { field == .remember ? commitRemember() : commitDisplay() }
                Text("clippings")
            }
        }
    }

    private func refresh() {
        if focus == nil {
            remember = store.remember
            display = store.display
        }
        atLogin = SMAppService.mainApp.status == .enabled
        blocked = app.clipboardBlocked
    }

    private func commitRemember() {
        let value = min(max(remember, 1), Store.maxRemember)
        if value < store.clips.count && value != store.remember {
            let message = "You currently have \(store.clips.count) clippings stored. Reducing the limit to \(value) will immediately and permanently remove the oldest ones."
            guard confirm("Reduce clipping limit?", message, button: "Reduce") else {
                remember = store.remember
                return
            }
        }
        store.setRemember(value)
        remember = value
    }

    private func commitDisplay() {
        store.display = min(max(display, 1), Store.maxRemember)
        display = store.display
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        atLogin = SMAppService.mainApp.status == .enabled
        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}

struct ShortcutRecorder: View {
    let app: AppDelegate
    @State private var shortcut: Shortcut?
    @State private var monitor: Any?
    @State private var taken = false

    var body: some View {
        HStack {
            if taken { Text("Already in use").font(.caption).foregroundStyle(.red) }
            Button(monitor != nil ? "Type shortcut…" : shortcut?.display ?? "Record Shortcut", action: start)
            if shortcut != nil && monitor == nil {
                Button { finish(nil) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove shortcut")
            }
        }
        .onAppear { shortcut = Shortcut.load(app.store.defaults) }
        .onDisappear { if monitor != nil { finish(shortcut) } }
    }

    private func start() {
        guard monitor == nil else { return finish(shortcut) }
        app.hotKey.register(nil)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if Int(event.keyCode) == kVK_Escape {
                finish(shortcut)
                return nil
            }
            let flags = event.modifierFlags
            var modifiers = 0
            if flags.contains(.command) { modifiers |= cmdKey }
            if flags.contains(.option) { modifiers |= optionKey }
            if flags.contains(.control) { modifiers |= controlKey }
            guard modifiers != 0 else { return nil }
            if flags.contains(.shift) { modifiers |= shiftKey }
            let key = Int(event.keyCode) == kVK_Space ? "Space" : (event.charactersIgnoringModifiers ?? "?").uppercased()
            finish(Shortcut(keyCode: Int(event.keyCode), modifiers: modifiers, key: key))
            return nil
        }
    }

    private func finish(_ new: Shortcut?) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        taken = !app.hotKey.register(new)
        if taken {
            app.hotKey.register(shortcut)
        } else {
            shortcut = new
            Shortcut.save(new, app.store.defaults)
        }
    }
}

struct IgnoredPane: View {
    private struct App: Identifiable {
        let id: String
        let name: String
        let path: String?
    }

    @ObservedObject var store: Store
    @State private var apps: [App] = []
    @State private var query = ""

    var body: some View {
        VStack(spacing: 8) {
            Text("Anything copied from a ticked application is not recorded.")
                .font(.callout).foregroundStyle(.secondary)
            TextField("Search applications", text: $query).textFieldStyle(.roundedBorder)
            List(apps.filter { query.isEmpty || $0.name.localizedStandardContains(query) }) { app in
                Toggle(isOn: Binding(
                    get: { store.ignored.contains(app.id) },
                    set: { if $0 { store.ignored.insert(app.id) } else { store.ignored.remove(app.id) } })) {
                    HStack {
                        if let path = app.path {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 20, height: 20)
                        }
                        Text(app.name)
                    }
                }
                .toggleStyle(.checkbox)
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
        }
        .padding()
        .onAppear(perform: scan)
    }

    private func scan() {
        let manager = FileManager.default
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications",
                       "/System/Applications/Utilities", "/System/Library/CoreServices",
                       NSHomeDirectory() + "/Applications"]
        var urls = folders.flatMap { folder -> [URL] in
            let entries = (try? manager.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)) ?? []
            // One level down catches suite folders such as /Applications/Adobe …/.
            return entries.flatMap { entry -> [URL] in
                if entry.pathExtension == "app" { return [entry] }
                let nested = (try? manager.contentsOfDirectory(at: entry, includingPropertiesForKeys: nil)) ?? []
                return nested.filter { $0.pathExtension == "app" }
            }
        }
        urls += NSWorkspace.shared.runningApplications.compactMap(\.bundleURL).filter { $0.pathExtension == "app" }
        var found: [String: App] = [:]
        for url in urls {
            guard let id = Bundle(url: url)?.bundleIdentifier, found[id] == nil else { continue }
            found[id] = App(id: id, name: AppIcons.name(of: url), path: url.path)
        }
        for id in store.ignored where found[id] == nil { found[id] = App(id: id, name: id, path: nil) }
        apps = found.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

struct ClipsPane: View {
    @ObservedObject var store: Store
    @State private var selection = Set<UUID>()
    @State private var query = ""

    var body: some View {
        VStack(spacing: 8) {
            TextField("Search clippings", text: $query).textFieldStyle(.roundedBorder)
            List(store.matching(query), selection: $selection) { clip in
                ClipRow(clip: clip, store: store).help(String(clip.text.prefix(1000)))
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            .onDeleteCommand(perform: delete)
            HStack {
                Toggle("Confirm before deleting", isOn: $store.confirmDelete).toggleStyle(.checkbox)
                Spacer()
                Button("Delete All History…") {
                    if confirm("Delete all recorded clippings?", "This action cannot be undone.", button: "Delete All") {
                        store.clear()
                        selection = []
                    }
                }
                .disabled(store.clips.isEmpty)
                Button("Delete", action: delete).disabled(selection.isEmpty)
            }
        }
        .padding()
        .onChange(of: query) { _, _ in selection = [] }  // never delete rows hidden by the search
    }

    private func delete() {
        let ids = selection.intersection(store.clips.map(\.id))
        guard !ids.isEmpty else { return }
        if store.confirmDelete {
            let title = ids.count == 1 ? "Delete the selected clipping?" : "Delete \(ids.count) selected clippings?"
            guard confirm(title, "This action cannot be undone.", button: "Delete") else { return }
        }
        store.delete(ids)
        selection = []
    }
}

struct AboutPane: View {
    let store: Store

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 128, height: 128)
            Text(appName).font(.title.bold())
            Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
                .foregroundStyle(.secondary)
            Text("Your history stays on this Mac. No network access.").foregroundStyle(.secondary)
            Button("Show Data in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([store.directory])
            }
            Divider().frame(width: 220)
            HStack(spacing: 4) {
                Text("Made with ❤️ by")
                Link("Adam AlMajd", destination: authorURL)
            }
            Text("Part of Lil Insaan Initiative").foregroundStyle(.secondary)
        }
    }
}
