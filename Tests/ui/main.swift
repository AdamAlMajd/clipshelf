// Drives the real app (menu, popup, Preferences) with synthetic events.
// Uses a private pasteboard and temp storage; the real clipboard and history are never touched.
import AppKit
import Carbon.HIToolbox

var failures = 0
setvbuf(stdout, nil, _IOLBF, 0)  // keep every result line even if a later step crashes
/// Seconds since a person last touched the mouse or keyboard (the test's own events don't count).
func idle() -> Double {
    [CGEventType.keyDown, .leftMouseDown, .mouseMoved, .scrollWheel]
        .map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min()!
}
func check(_ ok: Bool, _ name: String) {
    print(ok ? "  ok   " : "  FAIL ", name)
    if !ok {
        failures += 1
        print(String(format: "         real input %.1fs ago, front app: %@", idle(), NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"))
    }
}

let nsapp = NSApplication.shared
nsapp.setActivationPolicy(.accessory)
nsapp.finishLaunching()

func pump(_ seconds: Double = 0.5) {
    let end = Date().addingTimeInterval(seconds)
    repeat {
        if let e = nsapp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default, dequeue: true) { nsapp.sendEvent(e) }
    } while Date() < end
}

/// Pumps events until the condition holds, or gives up after a few seconds.
@discardableResult
func wait(_ seconds: Double = 8, _ condition: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while !condition() && Date() < end { pump(0.1) }
    return condition()
}

let id = "clipshelf-ui-\(UUID().uuidString)"
let dir = FileManager.default.temporaryDirectory.appendingPathComponent(id)
let defaults = UserDefaults(suiteName: id)!
let board = NSPasteboard(name: .init(id))
let app = AppDelegate(pasteboard: board, directory: dir, defaults: defaults)
let store = app.store
app.applicationDidFinishLaunching(Notification(name: .init("test")))
pump(1)

func copy(_ s: String) { board.clearContents(); board.setString(s, forType: .string); pump(0.45) }
func current() -> String { board.string(forType: .string) ?? "" }

func key(_ code: Int, _ chars: String = "", _ flags: NSEvent.ModifierFlags = [], in window: NSWindow) {
    nsapp.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: UInt16(code))!)
    pump(0.25)
}

// In-process accessibility tree: lets the test press real controls by label.
func elements(_ root: Any) -> [NSObject] {
    guard let o = root as? NSObject else { return [] }
    var out = [o]
    if o.responds(to: NSSelectorFromString("accessibilityChildren")), let kids = o.value(forKey: "accessibilityChildren") as? [Any] {
        for k in kids { out += elements(k) }
    }
    return out
}
func text(_ o: NSObject, _ k: String) -> String {
    guard o.responds(to: NSSelectorFromString(k)) else { return "" }
    let v = o.value(forKey: k)
    return (v as? String) ?? (v as? NSNumber)?.stringValue ?? (v as? NSAttributedString)?.string ?? ""
}
func labels(_ o: NSObject) -> String { [text(o, "accessibilityLabel"), text(o, "accessibilityTitle"), text(o, "accessibilityValue")].joined(separator: "|") }
func role(_ o: NSObject) -> String { text(o, "accessibilityRole") }
func find(_ window: NSWindow, _ r: String, _ label: String = "") -> [NSObject] {
    elements(window.contentView!).filter { role($0) == r && (label.isEmpty || labels($0).contains(label)) }
}
func press(_ o: NSObject?) -> Bool {
    guard let o, o.responds(to: NSSelectorFromString("accessibilityPerformPress")) else { return false }
    _ = o.perform(NSSelectorFromString("accessibilityPerformPress")); pump(0.5); return true
}
func buttons(_ view: NSView) -> [NSButton] { view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons($0) } }
/// Answers the next modal alert by clicking the button with this title.
func answerModal(_ title: String) {
    let timer = Timer(timeInterval: 0.3, repeats: true) { t in
        if let w = nsapp.modalWindow, let b = buttons(w.contentView!).first(where: { $0.title == title }) { t.invalidate(); b.performClick(nil) }
    }
    RunLoop.main.add(timer, forMode: .common)
}

print("Capture + menu")
for s in ["one", "two", "three", "مرحبا بالعالم"] { copy(s) }
check(store.clips.map(\.text) == ["مرحبا بالعالم", "three", "two", "one"], "copies recorded newest first")
let menu = app.statusItem.menu!
app.menuNeedsUpdate(menu)
func item(_ t: String) -> Int { menu.items.firstIndex { $0.title.hasPrefix(t) } ?? -1 }
menu.performActionForItem(at: item("two")); pump()
check(current() == "two" && store.clips[0].text == "two", "menu click copies and moves to top")
check(store.clips.count == 4, "choosing does not duplicate")
app.menuNeedsUpdate(menu)
let cmd3 = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
    characters: "3", charactersIgnoringModifiers: "3", isARepeat: false, keyCode: UInt16(kVK_ANSI_3))!
let third = store.clips[2].text
check(menu.performKeyEquivalent(with: cmd3), "⌘3 handled by menu"); pump()
check(current() == third, "⌘3 copies third clip")
app.menuNeedsUpdate(menu)
menu.performActionForItem(at: item("Record Clipboard History")); copy("while off")
check(!store.recording && !store.clips.contains { $0.text == "while off" }, "menu pauses recording")
app.menuNeedsUpdate(menu)
menu.performActionForItem(at: item("Record Clipboard History")); copy("back on")
check(store.recording && store.clips[0].text == "back on", "menu resumes recording")

print("Search popup")
func popup() -> NSWindow? { nsapp.windows.first { $0 is NSPanel && $0.isVisible && $0.styleMask.contains(.nonactivatingPanel) } }
check(app.hotKey.register(.standard), "⇧⌘V registered with macOS")
var hot: EventRef?
CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &hot)
SendEventToEventTarget(hot, GetApplicationEventTarget()); pump(1)
check(popup() != nil, "shortcut event opens popup")
if let p = popup() {
    check(p.isKeyWindow && p.firstResponder is NSTextView, "search field has focus")
    for c in "thr" { key(0, String(c), in: p) }
    check((p.firstResponder as? NSTextView)?.string == "thr", "typing filters")
    key(kVK_Return, "\r", in: p)
    check(popup() == nil && current() == "three", "↩ copies match and closes")
}
app.menuNeedsUpdate(menu); menu.performActionForItem(at: item("Search Clippings")); pump(1)
if let p = popup() {
    let second = store.clips[1].text
    key(kVK_DownArrow, "\u{F701}", [.numericPad, .function], in: p)
    key(kVK_Return, "\r", in: p)
    check(current() == second, "↓ then ↩ copies second")
} else { check(false, "menu item opens popup") }
app.menuNeedsUpdate(menu); menu.performActionForItem(at: item("Search Clippings")); pump(1)
if let p = popup() {
    let fourth = store.clips[3].text
    key(kVK_ANSI_4, "4", .command, in: p)
    check(current() == fourth, "⌘4 copies fourth")
}
app.menuNeedsUpdate(menu); menu.performActionForItem(at: item("Search Clippings")); pump(1)
if let p = popup() {
    for c in "العالم" { key(0, String(c), in: p) }
    key(kVK_Return, "\r", in: p)
    check(current() == "مرحبا بالعالم", "Arabic typed search finds clip")
}
app.menuNeedsUpdate(menu); menu.performActionForItem(at: item("Search Clippings")); pump(1)
if let p = popup() {
    store.confirmDelete = false
    var n = store.clips.count
    key(kVK_Delete, "\u{7F}", .command, in: p)
    check(store.clips.count == n - 1, "⌘⌫ deletes")
    store.confirmDelete = true; n = store.clips.count
    key(kVK_Delete, "\u{7F}", .command, in: p); pump(1)
    let sheet = p.attachedSheet
    check(sheet != nil && store.clips.count == n, "⌘⌫ asks first when confirm is on")
    if let sheet { buttons(sheet.contentView!).first { $0.title == "Delete" }?.performClick(nil); pump(1) }
    check(store.clips.count == n - 1 && popup() != nil, "confirm deletes, popup stays")
    key(kVK_Escape, "\u{1B}", in: popup() ?? p)
    check(popup() == nil, "esc closes")
}

print("Preferences")
store.confirmDelete = false
app.menuNeedsUpdate(menu); menu.performActionForItem(at: item("Preferences")); pump(1.5)
let prefs = nsapp.windows.first { $0.contentViewController is NSTabViewController }!
let tabs = prefs.contentViewController as! NSTabViewController
check(prefs.isVisible && tabs.tabViewItems.map(\.label) == ["General", "Ignored Apps", "Clips Management", "About"], "window with four tabs")
func fields() -> [NSTextField] {
    func walk(_ v: NSView) -> [NSTextField] { v.subviews.flatMap { ($0 as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? walk($0) } }
    return walk(prefs.contentView!)
}
check(fields().map(\.stringValue) == ["9,999", "9,999"], "Remember and Display show saved values: \(fields().map(\.stringValue))")
func typeNumber(_ i: Int, _ s: String) {
    // A dismissed alert leaves a background test process without a key window.
    nsapp.activate(ignoringOtherApps: true); prefs.makeKeyAndOrderFront(nil); pump()
    guard wait(8, { fields().count > i }) else { return check(false, "number field on screen") }
    prefs.makeFirstResponder(fields()[i]); pump(0.3)
    (prefs.firstResponder as? NSTextView)?.selectAll(nil)
    for c in s { key(0, String(c), in: prefs) }
    key(kVK_Return, "\r", in: prefs)
}
typeNumber(1, "2")
check(store.display == 2, "Display field saves")
app.menuNeedsUpdate(menu)
check(menu.items.filter { item in store.clips.contains { $0.title() == item.title } }.count == 2, "menu obeys Display")
store.display = 9999
let before = store.clips.count
answerModal("Cancel"); typeNumber(0, "1"); pump(1)
check(store.clips.count == before && store.remember == 9999, "lowering Remember can be cancelled")
prefs.makeFirstResponder(nil); pump()
answerModal("Reduce"); typeNumber(0, "2"); pump(1)
check(store.clips.count == 2 && store.remember == 2, "confirmed lower Remember trims")
prefs.makeFirstResponder(nil); store.setRemember(9999); pump()

func box(_ label: String) -> NSObject? { find(prefs, "AXCheckBox", label).first }
check(press(box("Record clipboard history")) && !store.recording, "Record checkbox off")
check(press(box("Record clipboard history")) && store.recording, "Record checkbox on")
check(press(box("Paste into the active app")) && store.autoPaste, "Paste checkbox on")
check(press(box("Paste into the active app")) && !store.autoPaste, "Paste checkbox off")
check(nsapp.activationPolicy() == .accessory && box("Show in Dock") == nil, "never in the Dock")

check(press(find(prefs, "AXButton", "⇧⌘V").first), "shortcut button")
key(kVK_ANSI_H, "h", [.command, .option], in: prefs)
check(Shortcut.load(defaults)?.display == "⌥⌘H", "new shortcut recorded and saved")
check(press(find(prefs, "AXButton", "Remove shortcut").first) && Shortcut.load(defaults) == nil, "shortcut removed")

func openTab(_ i: Int) { nsapp.activate(ignoringOtherApps: true); prefs.makeKeyAndOrderFront(nil); tabs.selectedTabViewItemIndex = i; pump(0.5) }
openTab(1)
func appBoxes() -> [NSObject] {
    func t(_ v: NSView) -> NSTableView? { (v as? NSTableView) ?? v.subviews.lazy.compactMap(t).first }
    guard let tv = t(prefs.contentView!) else { return [] }
    return (0..<min(tv.numberOfRows, 8)).compactMap { tv.view(atColumn: 0, row: $0, makeIfNecessary: true) }
        .flatMap { elements($0).filter { role($0) == "AXCheckBox" } }
}
wait { appBoxes().count > 3 }
let apps = appBoxes()
check(apps.count > 3, "installed apps listed (\(apps.count) visible)")
check(press(apps.first) && store.ignored.count == 1, "ticking an app ignores it")
check(press(appBoxes().first) && store.ignored.isEmpty, "unticking restores it")

openTab(2)
func table(_ v: NSView) -> NSTableView? { (v as? NSTableView) ?? v.subviews.lazy.compactMap(table).first }
wait { (table(prefs.contentView!)?.numberOfRows ?? 0) > 0 }
if let t = table(prefs.contentView!) {
    let n = store.clips.count, victim = store.clips[0].id
    t.selectRowIndexes([0], byExtendingSelection: false); pump()
    check(press(find(prefs, "AXButton", "Delete").first { labels($0).split(separator: "|").first == "Delete" }) && store.clips.count == n - 1 && !store.clips.contains { $0.id == victim }, "select row + Delete")
} else { check(false, "clip list present") }
check(press(box("Confirm before deleting")) && store.confirmDelete, "confirm checkbox")
answerModal("Delete All")
check(press(find(prefs, "AXButton", "Delete All History").first), "Delete All button"); pump(1)
check(store.clips.isEmpty, "Delete All empties history")
openTab(3)
wait { !find(prefs, "AXLink").isEmpty }
check(find(prefs, "AXLink", "Adam AlMajd").count == 1, "name links to LinkedIn")
check(find(prefs, "AXButton", "Show Data in Finder").count == 1, "About tab")
prefs.performClose(nil); pump()
check(!prefs.isVisible, "window closes")
_ = app.applicationShouldHandleReopen(nsapp, hasVisibleWindows: false); pump()
check(!prefs.isVisible && nsapp.windows.contains { $0 is NSPanel && $0.isVisible }, "opening the app again shows the clippings")
nsapp.windows.first { $0 is NSPanel && $0.isVisible }?.orderOut(nil)

print("Menu clear")
copy("x"); app.menuNeedsUpdate(menu); answerModal("Clear")
menu.performActionForItem(at: item("Clear Clippings")); pump(1)
check(store.clips.isEmpty, "Clear Clippings empties history")

board.releaseGlobally(); defaults.removePersistentDomain(forName: id); try? FileManager.default.removeItem(at: dir)
print(failures == 0 ? "ALL UI PASSED" : "\(failures) UI FAILED")
exit(failures == 0 ? 0 : 1)
