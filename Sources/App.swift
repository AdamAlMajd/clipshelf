import AppKit
import Carbon.HIToolbox
import SwiftUI

let appName = "Clipshelf"

enum AppIcons {
    private static var cache: [String: NSImage] = [:]

    static func url(_ bundleID: String?) -> URL? {
        bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    }

    static func icon(_ bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let image = cache[bundleID] { return image }
        guard let url = url(bundleID) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundleID] = image
        return image
    }

    static func name(_ bundleID: String?) -> String? {
        url(bundleID).map(name(of:))
    }

    /// Finder's localized name without the ".app" it adds when extensions are shown.
    static func name(of url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}

// MARK: Global shortcut

struct Shortcut: Equatable {
    var keyCode: Int
    var modifiers: Int  // Carbon mask
    var key: String

    static let standard = Shortcut(keyCode: kVK_ANSI_V, modifiers: cmdKey | shiftKey, key: "V")

    var display: String {
        var result = ""
        if modifiers & controlKey != 0 { result += "⌃" }
        if modifiers & optionKey != 0 { result += "⌥" }
        if modifiers & shiftKey != 0 { result += "⇧" }
        if modifiers & cmdKey != 0 { result += "⌘" }
        return result + key
    }

    static func load(_ defaults: UserDefaults) -> Shortcut? {
        if defaults.bool(forKey: "shortcutDisabled") { return nil }
        guard let key = defaults.string(forKey: "shortcutKey") else { return .standard }
        return Shortcut(keyCode: defaults.integer(forKey: "shortcutCode"),
                        modifiers: defaults.integer(forKey: "shortcutModifiers"), key: key)
    }

    static func save(_ shortcut: Shortcut?, _ defaults: UserDefaults) {
        defaults.set(shortcut == nil, forKey: "shortcutDisabled")
        guard let shortcut else { return }
        defaults.set(shortcut.key, forKey: "shortcutKey")
        defaults.set(shortcut.keyCode, forKey: "shortcutCode")
        defaults.set(shortcut.modifiers, forKey: "shortcutModifiers")
    }
}

final class HotKey {
    var action: () -> Void = {}
    private var reference: EventHotKeyRef?

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            Unmanaged<HotKey>.fromOpaque(context!).takeUnretainedValue().action()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    @discardableResult
    func register(_ shortcut: Shortcut?) -> Bool {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        guard let shortcut else { return true }
        let id = EventHotKeyID(signature: OSType(0x53564350), id: 1)
        return RegisterEventHotKey(UInt32(shortcut.keyCode), UInt32(shortcut.modifiers), id,
                                   GetApplicationEventTarget(), 0, &reference) == noErr
    }
}

// MARK: App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let inlineLimit = 30
    private static let pageSize = 50

    let store: Store
    let hotKey = HotKey()
    private let pasteboard: NSPasteboard
    private var changeCount: Int
    private var frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    private(set) var statusItem: NSStatusItem!
    private var timer: Timer?
    private var reportedSaveError = false
    private lazy var panel = SearchPanelController(app: self)
    private lazy var preferences = PreferencesController(app: self)
    /// Clips behind each lazily built "More Clippings" submenu.
    private var pages: [NSMenu: ArraySlice<Clip>] = [:]

    init(pasteboard: NSPasteboard = .general, directory: URL? = nil, defaults: UserDefaults = .standard) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.pasteboard = pasteboard
        changeCount = pasteboard.changeCount
        store = Store(directory: directory ?? support.appendingPathComponent("Clipshelf"), defaults: defaults)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = mainMenu()
        // A new icon starts at the far left, where a notch or a full menu bar hides it. Ask once for a place near the
        // clock; after that macOS remembers where the user drags it.
        // The name is new on purpose: macOS keeps the hidden spot it gave the first builds under the name "Clipshelf".
        let itemName = "Clippings"
        let position = "NSStatusItem Preferred Position \(itemName)"
        if store.defaults.object(forKey: position) == nil { store.defaults.set(200, forKey: position) }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = itemName
        statusItem.button?.image = NSImage(systemSymbolName: "list.clipboard.fill", accessibilityDescription: appName)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateStatusIcon()

        store.onSaveError = { [weak self] error in self?.reportSaveError(error) }
        hotKey.action = { [weak self] in self?.panel.toggle() }
        hotKey.register(Shortcut.load(store.defaults))

        timer = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer!, forMode: .common)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appActivated),
                                                          name: NSWorkspace.didActivateApplicationNotification, object: nil)

        if !store.defaults.bool(forKey: "launched") {
            store.defaults.set(true, forKey: "launched")
            showPreferences()
        }
    }

    /// Clipshelf lives only in the menu bar (LSUIElement in Info.plist). Opening the app again shows the clippings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        panel.show()
        return true
    }

    @objc private func appActivated() {
        // A copy made just before switching apps belongs to the app being left.
        poll()
        frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    private func poll() {
        guard pasteboard.changeCount != changeCount else { return }
        changeCount = pasteboard.changeCount
        store.capture(pasteboard, source: frontApp ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    }

    func choose(_ clip: Clip, plainText: Bool) {
        store.restore(clip, to: pasteboard, plainText: plainText)
        changeCount = pasteboard.changeCount
        if store.autoPaste { pasteIntoFrontApp() }
    }

    private func pasteIntoFrontApp() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else { return }
        if NSApp.isActive { NSApp.hide(nil) }  // the clippings were opened from Finder: give the focus back to the app being used
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            let source = CGEventSource(stateID: .combinedSessionState)
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
                event?.flags = .maskCommand
                event?.post(tap: .cghidEventTap)
            }
        }
    }

    private func reportSaveError(_ error: Error) {
        guard !reportedSaveError else { return }
        reportedSaveError = true
        DispatchQueue.main.async {
            let alert = NSAlert(error: error)
            alert.messageText = "\(appName) couldn't save your history"
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    func updateStatusIcon() {
        statusItem?.button?.appearsDisabled = !store.recording
    }

    /// macOS asks before letting an app read the clipboard; "Ask" or "Deny" breaks history.
    var clipboardBlocked: Bool {
        if #available(macOS 15.4, *) {
            return pasteboard.accessBehavior == .ask || pasteboard.accessBehavior == .alwaysDeny
        }
        return false
    }

    @objc func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard")!)
    }

    // MARK: Status menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        if let page = pages[menu] {
            if menu.items.isEmpty { page.forEach { menu.addItem(item(for: $0)) } }
            return
        }
        guard menu === statusItem.menu else { return }
        poll()
        menu.removeAllItems()
        pages = [:]

        if clipboardBlocked {
            menu.addItem(command("⚠️ Allow Clipboard Access…", #selector(openPrivacySettings)))
            menu.addItem(.separator())
        }
        let shortcut = Shortcut.load(store.defaults).map { "   \($0.display)" } ?? ""
        menu.addItem(command("Search Clippings…\(shortcut)", #selector(showPanel)))
        menu.addItem(.separator())

        let shown = store.clips.prefix(max(1, store.display))
        if shown.isEmpty {
            let empty = NSMenuItem(title: "Your clippings will appear here…", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for (index, clip) in shown.prefix(Self.inlineLimit).enumerated() {
            let entry = item(for: clip)
            if index < 10 { entry.keyEquivalent = String((index + 1) % 10) }
            menu.addItem(entry)
        }
        if shown.count > Self.inlineLimit {
            let more = NSMenu()
            var start = Self.inlineLimit
            while start < shown.count {
                let end = min(start + Self.pageSize, shown.count)
                let submenu = NSMenu()
                submenu.delegate = self
                pages[submenu] = shown[start..<end]
                let entry = NSMenuItem(title: "\(start + 1) – \(end)", action: nil, keyEquivalent: "")
                entry.submenu = submenu
                more.addItem(entry)
                start = end
            }
            let entry = NSMenuItem(title: "More Clippings", action: nil, keyEquivalent: "")
            entry.submenu = more
            menu.addItem(entry)
        }

        menu.addItem(.separator())
        let record = command("Record Clipboard History", #selector(toggleRecording))
        record.state = store.recording ? .on : .off
        menu.addItem(record)
        menu.addItem(command("Clear Clippings…", #selector(clearClippings)))
        menu.addItem(command("Preferences…", #selector(showPreferences), ","))
        menu.addItem(.separator())
        menu.addItem(command("Quit \(appName)", #selector(NSApplication.terminate(_:)), "q", target: NSApp))
    }

    private func command(_ title: String, _ action: Selector, _ key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target ?? self
        return item
    }

    private func item(for clip: Clip) -> NSMenuItem {
        let item = command(clip.title(), #selector(menuClip(_:)))
        item.representedObject = clip.id
        item.toolTip = String(clip.text.prefix(1000))
        let image: NSImage?
        switch clip.kind {
        case .text: image = nil
        case .files: image = NSWorkspace.shared.icon(forFile: String(clip.text.prefix { $0 != "\n" }))
        case .image: image = store.imageData(clip).flatMap(NSImage.init(data:))
        }
        if let image, image.size.height > 0 {
            let thumbnail = image.copy() as! NSImage
            let height: CGFloat = clip.kind == .image ? 36 : 16
            thumbnail.size = NSSize(width: min(height * image.size.width / image.size.height, 120), height: height)
            item.image = thumbnail
        }
        return item
    }

    @objc private func menuClip(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let clip = store.clips.first(where: { $0.id == id }) else { return }
        choose(clip, plainText: NSEvent.modifierFlags.contains(.option))
    }

    @objc private func showPanel() { panel.show() }

    @objc func showPreferences() { preferences.show() }

    @objc private func toggleRecording() {
        store.recording.toggle()
        changeCount = pasteboard.changeCount
        updateStatusIcon()
    }

    @objc private func clearClippings() {
        NSApp.activate(ignoringOtherApps: true)
        if confirm("Delete all recorded clippings?", "This action cannot be undone.", button: "Clear") {
            store.clear()
        }
    }

    // LSUIElement apps still need a menu for ⌘C, ⌘V, ⌘A, ⌘W inside their text fields.
    private func mainMenu() -> NSMenu {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            let holder = NSMenuItem()
            holder.submenu = menu
            main.addItem(holder)
        }
        submenu(appName, [("Preferences…", #selector(showPreferences), ","),
                          ("Quit \(appName)", #selector(NSApplication.terminate(_:)), "q")])
        submenu("Edit", [("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"),
                         ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                         ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
        submenu("Window", [("Close", #selector(NSWindow.performClose(_:)), "w")])
        return main
    }
}

func confirm(_ title: String, _ message: String, button: String) -> Bool {
    confirmation(title, message, button: button).runModal() == .alertFirstButtonReturn
}

func confirmation(_ title: String, _ message: String, button: String) -> NSAlert {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    alert.addButton(withTitle: button).hasDestructiveAction = true
    alert.addButton(withTitle: "Cancel")
    return alert
}
