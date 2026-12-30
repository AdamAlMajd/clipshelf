import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Floating search window. Non-activating, so the app you were typing in stays
/// active and receives the paste.
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class PanelModel: ObservableObject {
    @Published var query = "" { didSet { selection = 0 } }
    @Published var selection = 0
    @Published var opened = 0
}

final class SearchPanelController: NSObject, NSWindowDelegate {
    private unowned let app: AppDelegate
    let model = PanelModel()
    private var panel: NSPanel!
    private var monitor: Any?
    private var confirming = false

    init(app: AppDelegate) {
        self.app = app
        super.init()
        panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 480),
                         styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
                         backing: .buffered, defer: true)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        for button: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: SearchView(
            store: app.store, model: model,
            choose: { [weak self] in self?.choose($0, plainText: $1) },
            delete: { [weak self] in self?.delete($0) },
            preferences: { [weak self] in self?.close(); self?.app.showPreferences() }))
    }

    private var results: [Clip] { app.store.results(model.query) }

    func toggle() {
        if panel.isVisible { close() } else { show() }
    }

    func show() {
        model.query = ""
        model.opened += 1
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main {
            let area = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2,
                                         y: area.midY - panel.frame.height / 2))
        }
        panel.makeKeyAndOrderFront(nil)
        if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.window === self.panel else { return event }
                return self.handle(event) ? nil : event
            }
        }
    }

    func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        if !confirming { close() }
    }

    private func handle(_ event: NSEvent) -> Bool {
        // Leave keys alone while an input method is composing.
        if (panel.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
        let results = results
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                      kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0]
        if flags.contains(.command), let index = digits.firstIndex(of: Int(event.keyCode)) {
            if index < results.count { choose(results[index], plainText: flags.contains(.option)) }
            return true
        }
        switch Int(event.keyCode) {
        case kVK_Escape:
            close()
        case kVK_DownArrow:
            model.selection = min(model.selection + 1, max(results.count - 1, 0))
        case kVK_UpArrow:
            model.selection = max(model.selection - 1, 0)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if results.indices.contains(model.selection) {
                choose(results[model.selection], plainText: flags.contains(.option))
            }
        case kVK_Delete where flags.contains(.command), kVK_ForwardDelete where flags.contains(.command):
            if results.indices.contains(model.selection) { delete(results[model.selection]) }
        default:
            return false
        }
        return true
    }

    private func choose(_ clip: Clip, plainText: Bool) {
        close()
        app.choose(clip, plainText: plainText)
    }

    private func delete(_ clip: Clip) {
        let remove = { [self] in
            app.store.delete([clip.id])
            model.selection = min(model.selection, max(results.count - 1, 0))
        }
        guard app.store.confirmDelete else { return remove() }
        confirming = true
        let alert = confirmation("Delete the selected clipping?", "This action cannot be undone.", button: "Delete")
        alert.beginSheetModal(for: panel) { [self] response in
            if response == .alertFirstButtonReturn { remove() }
            panel.makeKeyAndOrderFront(nil)
            confirming = false
        }
    }
}

extension Store {
    /// The popup lists up to "Display" clips; typing searches the whole history.
    func results(_ query: String) -> [Clip] {
        query.isEmpty ? Array(clips.prefix(max(1, display))) : matching(query)
    }
}

struct SearchView: View {
    @ObservedObject var store: Store
    @ObservedObject var model: PanelModel
    let choose: (Clip, Bool) -> Void
    let delete: (Clip) -> Void
    let preferences: () -> Void
    @FocusState private var searching: Bool

    var body: some View {
        let results = store.results(model.query)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search clippings", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($searching)
                Button(action: preferences) { Image(systemName: "gearshape") }
                    .buttonStyle(.borderless)
                    .help("Preferences (⌘,)")
                    .accessibilityLabel("Preferences")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider()
            if results.isEmpty {
                Text(store.clips.isEmpty ? "Your clippings will appear here…" : "No matching clippings")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, clip in
                                ClipRow(clip: clip, store: store, shortcut: index < 10 ? "⌘\((index + 1) % 10)" : nil,
                                        selected: index == model.selection)
                                    .id(clip.id)
                                    .onTapGesture { choose(clip, NSEvent.modifierFlags.contains(.option)) }
                                    .contextMenu {
                                        Button("Copy") { choose(clip, false) }
                                        Button("Copy as Plain Text") { choose(clip, true) }
                                        Divider()
                                        Button("Delete", role: .destructive) { delete(clip) }
                                    }
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: model.selection) { _, selection in
                        if results.indices.contains(selection) { proxy.scrollTo(results[selection].id) }
                    }
                    .onChange(of: model.opened) { _, _ in
                        if let first = results.first { proxy.scrollTo(first.id, anchor: .top) }
                    }
                }
            }
            Divider()
            Text("↩ choose   ⌥↩ plain text   ⌘⌫ delete   esc close")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(6)
        }
        .frame(minWidth: 420, minHeight: 320)
        .background(.regularMaterial)
        .ignoresSafeArea()
        .onAppear { searching = true }
        .onChange(of: model.opened) { _, _ in
            DispatchQueue.main.async { searching = true }
        }
    }
}

struct ClipRow: View {
    let clip: Clip
    let store: Store
    var shortcut: String?
    var selected = false

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let icon = AppIcons.icon(clip.source) {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "doc.on.clipboard").foregroundStyle(.secondary)
                }
            }
            .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 2) {
                if clip.kind == .image, let data = store.imageData(clip), let image = NSImage(data: data) {
                    Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 60, alignment: .leading)
                }
                Text(clip.title(300))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: clip.isRightToLeft ? .trailing : .leading)
                    .multilineTextAlignment(clip.isRightToLeft ? .trailing : .leading)
                Text([AppIcons.name(clip.source), clip.date.formatted(date: .abbreviated, time: .shortened)]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let shortcut {
                Text(shortcut).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 28)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(selected ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }
}
