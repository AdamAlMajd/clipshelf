// Core behaviour on a private pasteboard and temp folder; never touches the real clipboard.
import AppKit

var failures = 0
func check(_ condition: Bool, _ name: String) {
    print(condition ? "  ok   " : "  FAIL ", name)
    if !condition { failures += 1 }
}

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("clipshelf-test-\(UUID().uuidString)")
let suite = "clipshelf-test-\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suite)!
let board = NSPasteboard(name: NSPasteboard.Name(suite))
var store = Store(directory: folder, defaults: defaults)

func copy(_ string: String, source: String? = "com.apple.TextEdit") {
    board.clearContents()
    board.setString(string, forType: .string)
    store.capture(board, source: source)
}

let samples = [
    "مرحبا بالعالم — العربية مع تشكيل: السَّلَامُ عَلَيْكُمْ", "שלום עולם", "こんにちは 世界", "中文测试", "한국어",
    "हिन्दी", "ไทย", "👨‍👩‍👧‍👦 🇸🇦 👍🏽", "Mixed عربي and English 123", "  indented\n\tmultiline\r\ncode  ",
]
for sample in samples {
    copy(sample)
    let clip = store.clips[0]
    store.restore(clip, to: board)
    check(clip.text == sample && board.string(forType: .string) == sample, "round trip: \(clip.title(30))")
}
check(Clip(kind: .text, text: String(repeating: "👨‍👩‍👧‍👦", count: 20), digest: "").title(8).count == 9, "truncation by grapheme")
check(store.matching("العربية").count == 1, "Arabic search")
check(store.matching("السلام").count == 1, "Arabic search ignores harakat")
check(store.clips.first { $0.text.hasPrefix("مرحبا") }!.isRightToLeft, "Arabic detected right-to-left")
check(!store.clips.first { $0.text == "中文测试" }!.isRightToLeft, "Chinese left-to-right")

let count = store.clips.count
copy(samples[0])
check(store.clips.count == count && store.clips[0].text == samples[0], "duplicate moves to top")
copy("   \n ")
check(store.clips.count == count, "whitespace ignored")

board.clearContents()
board.setString("hunter2", forType: .string)
board.setString("", forType: .init("org.nspasteboard.ConcealedType"))
store.capture(board, source: nil)
check(store.clips.count == count, "password-manager copy ignored")
store.ignored = ["com.example.secret"]
copy("from ignored app", source: "com.example.secret")
check(store.clips.count == count, "ignored app not recorded")
store.recording = false
copy("while paused")
check(store.clips.count == count, "recording off")
store.recording = true

// Rich text keeps formatting; plain-text paste drops it.
let rtf = Data("{\\rtf1\\ansi \\b bold}".utf8)
board.clearContents()
board.setData(rtf, forType: .rtf)
board.setString("bold", forType: .string)
store.capture(board, source: nil)
let rich = store.clips[0]
board.clearContents()
store.restore(rich, to: board)
check(rich.hasBlob && board.data(forType: .rtf) == rtf, "rich text restored")
store.restore(rich, to: board, plainText: true)
check(board.data(forType: .rtf) == nil && board.string(forType: .string) == "bold", "plain-text paste")

let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4,
                              hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let png = bitmap.representation(using: .png, properties: [:])!
board.clearContents()
board.setData(png, forType: .png)
store.capture(board, source: nil)
let image = store.clips[0]
board.clearContents()
store.restore(image, to: board)
check(image.kind == .image && image.text == "Image 40×20" && board.data(forType: .png) == png, "image restored")

let files = ["a ملف.txt", "b.txt"].map { folder.appendingPathComponent($0) }
files.forEach { try! Data("x".utf8).write(to: $0) }
board.clearContents()
board.writeObjects(files as [NSURL])
store.capture(board, source: nil)
let filesClip = store.clips[0]
board.clearContents()
store.restore(filesClip, to: board)
let back = board.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
check(filesClip.kind == .files && back.map(\.lastPathComponent) == files.map(\.lastPathComponent), "multiple files restored")
check(filesClip.title().hasPrefix("a ملف.txt"), "file names shown")

let saved = store.clips
store = Store(directory: folder, defaults: defaults)
check(store.clips == saved, "history survives restart")
let permissions = try! FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("history.json").path)[.posixPermissions] as! Int
check(permissions == 0o600, "history readable by owner only")

let blobCount = { try! FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("blobs").path).count }
check(blobCount() == 3, "one blob per rich clip")
store.delete([image.id])
check(!store.clips.contains { $0.id == image.id } && blobCount() == 2, "delete removes blob")
store.setRemember(3)
check(store.clips.count == 3, "limit trims oldest")
copy("newest")
check(store.clips.count == 3 && store.clips[0].text == "newest", "limit holds on capture")
store.clear()
check(store.clips.isEmpty && blobCount() == 0, "clear")

try! Data("not json".utf8).write(to: folder.appendingPathComponent("history.json"))
store = Store(directory: folder, defaults: defaults)
let names = try! FileManager.default.contentsOfDirectory(atPath: folder.path)
check(store.clips.isEmpty && names.contains { $0.hasPrefix("history.unreadable-") }, "corrupt history backed up, not overwritten")

store.setRemember(9999)
let start = Date()
for i in 0..<1000 { copy("clip \(i)") }
print("  1000 captures: \(String(format: "%.1f", Date().timeIntervalSince(start)))s")
check(store.clips.count == 1000 && Date().timeIntervalSince(start) < 60, "large history stays usable")

board.releaseGlobally()
defaults.removePersistentDomain(forName: suite)
try? FileManager.default.removeItem(at: folder)
print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
