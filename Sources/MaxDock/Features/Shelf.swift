import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Fayl javoni (Dropover / Yoink o'rniga)
//
// Faylni sudrab borayotganda sichqonchani silkitsangiz yoki ekran chetiga olib borsangiz — javon chiqadi.
// Fayllarni shu yerga tashlab, keyin hammasini birdan kerakli joyga sudrab olib ketasiz.

@MainActor
final class ShelfModel: ObservableObject {
    static let shared = ShelfModel()

    @Published var files: [URL] = []
    /// Javondan sudrab chiqarilayotgan paytda — o'ziga qaytib tushsa qabul qilmaymiz
    var draggingOut = false
    @Published var shake: Bool { didSet { UserDefaults.standard.set(shake, forKey: "shelf.shake") } }
    @Published var edge: Bool { didSet { UserDefaults.standard.set(edge, forKey: "shelf.edge") } }
    @Published var clearAfterDrag: Bool { didSet { UserDefaults.standard.set(clearAfterDrag, forKey: "shelf.clear") } }

    private var panel: FloatingPanel?
    private var monitors: [Any] = []
    private var dragCount = 0
    private var xs: [(CGFloat, Date)] = []
    private var edgeSince: Date?
    private var shownForDrag = false

    private init() {
        let d = UserDefaults.standard
        shake = d.object(forKey: "shelf.shake") as? Bool ?? true
        edge = d.object(forKey: "shelf.edge") as? Bool ?? false
        clearAfterDrag = d.object(forKey: "shelf.clear") as? Bool ?? true
    }

    var totalSize: Int64 {
        files.reduce(0) { $0 + (Int64((try? $1.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)) }
    }

    // MARK: Kuzatuv

    func start() {
        guard monitors.isEmpty else { return }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown], handler: { _ in
            Task { @MainActor in ShelfModel.shared.mouseDown() }
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged], handler: { _ in
            Task { @MainActor in ShelfModel.shared.dragged() }
        }) { monitors.append(m) }
    }

    func stop() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        hide()
    }

    private func mouseDown() {
        dragCount = NSPasteboard(name: .drag).changeCount
        xs.removeAll(); edgeSince = nil; shownForDrag = false
    }

    private func dragged() {
        guard !shownForDrag else { return }
        let pb = NSPasteboard(name: .drag)
        guard pb.changeCount != dragCount, pb.types?.contains(.fileURL) == true else { return }
        let p = NSEvent.mouseLocation
        let now = Date()
        if shake {
            xs.append((p.x, now))
            xs = xs.filter { now.timeIntervalSince($0.1) < 0.6 }
            // Yo'nalish 3 marta keskin o'zgarsa — silkitish
            var turns = 0, dir: CGFloat = 0, last = xs.first?.0 ?? p.x, run: CGFloat = 0
            for (x, _) in xs.dropFirst() {
                let d = x - last
                if abs(d) < 1 { continue }
                let s: CGFloat = d > 0 ? 1 : -1
                if dir != 0 && s != dir && run > 25 { turns += 1; run = 0 }
                if s == dir || dir == 0 { run += abs(d) } else { run = abs(d) }
                dir = s; last = x
            }
            if turns >= 3 { shownForDrag = true; show(near: p); return }
        }
        if edge, let s = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) {
            if p.x <= s.frame.minX + 2 || p.x >= s.frame.maxX - 3 {
                if edgeSince == nil { edgeSince = now }
                if let e = edgeSince, now.timeIntervalSince(e) > 0.35 { shownForDrag = true; show(near: p) }
            } else { edgeSince = nil }
        }
    }

    // MARK: Panel

    func toggle() { panel?.isVisible == true ? hide() : show(near: NSEvent.mouseLocation) }

    func show(near p: NSPoint) {
        let pn = panel ?? FloatingPanel(rect: NSRect(x: 0, y: 0, width: 560, height: 330), key: false)
        panel = pn
        pn.level = .floating
        pn.setRoot(ShelfView().langDirection())
        let s = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
        let f = s.visibleFrame, size = pn.frame.size
        let x = min(max(f.minX + 10, p.x - size.width / 2), f.maxX - size.width - 10)
        let y = min(max(f.minY + 10, p.y + 30), f.maxY - size.height - 10)
        pn.setFrameOrigin(NSPoint(x: x, y: y))
        pn.alphaValue = 0
        pn.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; pn.animator().alphaValue = 1 }
    }

    func hide() { panel?.orderOut(nil) }

    func refit() { panel?.fit() }

    // MARK: Amallar

    func add(_ urls: [URL]) {
        for u in urls where !files.contains(u) { files.append(u) }
        refit()
    }

    func remove(_ u: URL) { files.removeAll { $0 == u }; refit() }

    func clear() { files.removeAll(); refit() }

    func airDrop() {
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: files)
    }

    func telegram() {
        let ids = ["ru.keepcoder.Telegram", "org.telegram.desktop", "com.tdesktop.Telegram"]
        guard let app = ids.lazy.compactMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }).first else {
            Toast.show(T("Telegram topilmadi", "Telegram not found", "Telegram не найден"), icon: "exclamationmark.triangle.fill", color: Theme.amber)
            return
        }
        NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    func zip() {
        let items = files
        guard !items.isEmpty else { return }
        Task.detached {
            let fm = FileManager.default
            let tmp = fm.temporaryDirectory.appendingPathComponent("MaxShelf-\(UUID().uuidString.prefix(6))", isDirectory: true)
            let folder = tmp.appendingPathComponent(T("Arxiv", "Archive", "Архив"), isDirectory: true)
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for u in items { try? fm.copyItem(at: u, to: folder.appendingPathComponent(u.lastPathComponent)) }
            let dl = fm.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            var out = dl.appendingPathComponent("\(T("Arxiv", "Archive", "Архив"))-\(Self.stamp()).zip")
            if fm.fileExists(atPath: out.path) { out = dl.appendingPathComponent("\(UUID().uuidString.prefix(4))-" + out.lastPathComponent) }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", folder.path, out.path]
            try? p.run(); p.waitUntilExit()
            try? fm.removeItem(at: tmp)
            let ok = p.terminationStatus == 0
            await MainActor.run {
                if ok {
                    ShelfModel.shared.files = [out]
                    ShelfModel.shared.refit()
                    Toast.show(T("ZIP tayyor", "ZIP ready", "ZIP готов"), out.lastPathComponent, icon: "doc.zipper", color: Theme.orange)
                } else {
                    Toast.show(T("ZIP qilib bölmadi", "Couldn't create ZIP", "Не удалось создать ZIP"), icon: "exclamationmark.triangle.fill", color: Theme.amber)
                }
            }
        }
    }

    nonisolated static func stamp() -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HH-mm"; return f.string(from: Date())
    }
}

// MARK: - Ko'rinish

struct ShelfView: View {
    @ObservedObject var m = ShelfModel.shared
    @State var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Badge(icon: "tray.full.fill", color: Theme.orange, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(T("Fayl javoni", "File shelf", "Полка файлов")).font(.system(size: 17, weight: .bold))
                    Text(m.files.isEmpty ? T("Fayllarni şu yerga taşlang", "Drop files here", "Перетащите файлы сюда")
                         : T("\(m.files.count) ta fayl · \(SystemMonitor.bytes(m.totalSize))", "\(m.files.count) files · \(SystemMonitor.bytes(m.totalSize))",
                             "\(m.files.count) файлов · \(SystemMonitor.bytes(m.totalSize))"))
                        .font(.system(size: 12.5)).foregroundStyle(Theme.muted)
                }
                Spacer()
                if let k = HK.shelf.key { Kbd(text: k.display) }
                Button { m.hide() } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).frame(width: 26, height: 26)
                        .background(Circle().fill(Theme.cardHi))
                }.buttonStyle(.plain).foregroundStyle(.white)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(targeted ? Theme.cardHi : Theme.card)
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(targeted ? 0.7 : 0.25), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
                if m.files.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "arrow.down.doc").font(.system(size: 28))
                        Text(T("Fayl yoki papkani şu yerga taşlang", "Drop files or folders here", "Перетащите файлы или папки"))
                            .font(.system(size: 13))
                    }.foregroundStyle(.white)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(m.files, id: \.self) { u in
                                VStack(spacing: 6) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 64, height: 64)
                                    Text(u.lastPathComponent).font(.system(size: 11.5, weight: .medium)).lineLimit(2)
                                        .multilineTextAlignment(.center).frame(width: 96)
                                }
                                .contextMenu {
                                    Button(T("Finderʼda körsatiş", "Show in Finder", "Показать в Finder")) { NSWorkspace.shared.activateFileViewerSelecting([u]) }
                                    Button(T("Javondan oliş", "Remove from shelf", "Убрать с полки")) { m.remove(u) }
                                }
                            }
                        }.padding(.horizontal, 16)
                    }
                }
            }
            .frame(height: 150)
            .onDrop(of: [UTType.fileURL], isTargeted: $targeted) { providers in
                if m.draggingOut { return false }
                for p in providers {
                    _ = p.loadObject(ofClass: URL.self) { url, _ in
                        if let url { Task { @MainActor in ShelfModel.shared.add([url]) } }
                    }
                }
                return true
            }

            if !m.files.isEmpty {
                // Hammasini birdan sudrab olib ketish uchun tutqich
                HStack(spacing: 10) {
                    Image(systemName: "hand.draw.fill").font(.system(size: 15))
                    Text(T("Hammasini birdan olib ketiş uçun şu yerdan sudrang", "Drag from here to move them all at once",
                           "Тяните отсюда, чтобы перенести всё сразу"))
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .bold))
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.cardHi))
                .overlay(DragOutArea(urls: m.files) { moved in if moved && m.clearAfterDrag { m.clear() } })
                HStack(spacing: 8) {
                    Button { m.airDrop() } label: { Label("AirDrop", systemImage: "airplayaudio") }
                    Button { m.telegram() } label: { Label("Telegram", systemImage: "paperplane.fill") }
                    Button { m.zip() } label: { Label(T("ZIP qiliş", "Make ZIP", "Сжать в ZIP"), systemImage: "doc.zipper") }
                    Button { ConverterWindow.show(files: m.files) } label: { Label(T("Konvertor", "Converter", "Конвертер"), systemImage: "arrow.triangle.2.circlepath") }
                    Button { m.clear() } label: { Label(T("Tozalaş", "Clear", "Очистить"), systemImage: "trash") }
                }.buttonStyle(GhostButtonStyle())
            }
        }
        .padding(20)
        .frame(width: 600)
        .glass(26)
    }
}

/// Bir nechta faylni birga sudrab chiqarish (AppKit drag session)
struct DragOutArea: NSViewRepresentable {
    let urls: [URL]
    let ended: (Bool) -> Void
    func makeNSView(context: Context) -> DragSourceView { let v = DragSourceView(); v.urls = urls; v.ended = ended; return v }
    func updateNSView(_ v: DragSourceView, context: Context) { v.urls = urls; v.ended = ended }
}

final class DragSourceView: NSView, NSDraggingSource {
    var urls: [URL] = []
    var ended: (Bool) -> Void = { _ in }
    private var downAt: NSPoint?

    override func hitTest(_ point: NSPoint) -> NSView? { urls.isEmpty ? nil : super.hitTest(point) }
    override func mouseDown(with e: NSEvent) { downAt = e.locationInWindow }
    override func rightMouseDown(with e: NSEvent) { nextResponder?.rightMouseDown(with: e) }

    override func mouseDragged(with e: NSEvent) {
        guard let d = downAt, hypot(e.locationInWindow.x - d.x, e.locationInWindow.y - d.y) > 4, !urls.isEmpty else { return }
        downAt = nil
        ShelfModel.shared.draggingOut = true
        let p = convert(e.locationInWindow, from: nil)
        let items: [NSDraggingItem] = urls.enumerated().map { i, u in
            let it = NSDraggingItem(pasteboardWriter: u as NSURL)
            let img = NSWorkspace.shared.icon(forFile: u.path)
            it.setDraggingFrame(NSRect(x: p.x - 32 + CGFloat(i * 6), y: p.y - 32 - CGFloat(i * 6), width: 64, height: 64), contents: img)
            return it
        }
        beginDraggingSession(with: items, event: e, source: self)
    }

    func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .generic] : .copy
    }

    func draggingSession(_ s: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) {
        ShelfModel.shared.draggingOut = false
        ended(operation != [])
    }
}

struct ShelfSettings: View {
    @ObservedObject var m = ShelfModel.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsGroup {
                SettingRow(title: T("Faylni sudrab silkitganda çiqsin", "Show when you shake a dragged file", "Показывать, если встряхнуть файл при перетаскивании")) {
                    Toggle("", isOn: $m.shake).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
                SettingRow(title: T("Ekran çetiga olib borganda çiqsin", "Show at the screen edge", "Показывать у края экрана")) {
                    Toggle("", isOn: $m.edge).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
                SettingRow(title: T("Olib ketilgandan keyin javonni tozalaş", "Clear the shelf after dragging out", "Очищать полку после переноса"), last: true) {
                    Toggle("", isOn: $m.clearAfterDrag).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
            }
            Button(T("Javonni oçiş", "Open the shelf", "Открыть полку")) { m.toggle() }.buttonStyle(AccentButtonStyle())
        }
    }
}
