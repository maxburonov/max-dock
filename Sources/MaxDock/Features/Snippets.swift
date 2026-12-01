import SwiftUI
import AppKit

// MARK: - Matn shablonlari: ";tel" yozilsa — to'liq matn

struct Snippet: Codable, Identifiable, Equatable {
    var id = UUID()
    var abbr: String
    var text: String
}

@MainActor
final class SnippetStore: ObservableObject {
    static let shared = SnippetStore()

    @Published var snippets: [Snippet] = [] { didSet { save() } }

    private var monitor: Any?
    private var mouseMonitor: Any?
    private var buffer = ""
    private var lastApp: pid_t = 0
    private var busy = false

    private var url: URL { Paths.support.appendingPathComponent("snippets.json") }

    private init() {
        if let d = try? Data(contentsOf: url), let s = try? JSONDecoder().decode([Snippet].self, from: d) {
            snippets = s
        } else {
            snippets = [
                Snippet(abbr: ";tel", text: "+998 90 000 00 00"),
                Snippet(abbr: ";mail", text: "name@example.com"),
                Snippet(abbr: ";sana", text: "{date}"),
            ]
        }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(snippets) { try? d.write(to: url, options: .atomic) }
    }

    // MARK: kuzatish (Accessibility kerak)

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { e in
            let chars = e.characters
            let flags = e.modifierFlags
            let code = e.keyCode
            Task { @MainActor in SnippetStore.shared.handle(chars: chars, flags: flags, code: code) }
        }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
            Task { @MainActor in SnippetStore.shared.buffer = "" }
        }
    }

    func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        if let m = mouseMonitor { NSEvent.removeMonitor(m) }
        monitor = nil
        mouseMonitor = nil
        buffer = ""
    }

    private func handle(chars: String?, flags: NSEvent.ModifierFlags, code: UInt16) {
        guard !busy else { return }
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        if pid != lastApp { buffer = ""; lastApp = pid }
        if flags.contains(.command) || flags.contains(.control) { buffer = ""; return }
        switch code {
        case 51: buffer = String(buffer.dropLast()); return          // ⌫
        case 36, 76, 48, 53, 123, 124, 125, 126:                     // Enter, Tab, Esc, strelkalar
            buffer = ""; return
        default: break
        }
        guard let c = chars, !c.isEmpty else { return }
        let isSpace = c == " "
        if !isSpace { buffer += c }
        if buffer.count > 64 { buffer = String(buffer.suffix(64)) }

        // Aniq mos keladigan qisqartma (uzunrog'i ustun)
        let candidates = snippets.filter { !$0.abbr.isEmpty && buffer.hasSuffix($0.abbr) }
            .sorted { $0.abbr.count > $1.abbr.count }
        guard let s = candidates.first else {
            if isSpace { buffer = "" }
            return
        }
        // Agar boshqa uzunroq qisqartma shu bilan boshlansa — bo'sh joy kutamiz
        let ambiguous = snippets.contains { $0.abbr != s.abbr && $0.abbr.hasPrefix(s.abbr) }
        if ambiguous && !isSpace { return }
        expand(s, extra: isSpace ? 1 : 0)
    }

    private func expand(_ s: Snippet, extra: Int) {
        busy = true
        buffer = ""
        let text = SnippetStore.render(s.text)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 30_000_000)
            KeySim.backspace(s.abbr.count + extra)
            try? await Task.sleep(nanoseconds: 40_000_000)
            await Selection.type(text + (extra > 0 ? " " : ""))
            busy = false
        }
    }

    /// {date}, {time}, {clipboard} o'rniga qiymat qo'yadi
    static func render(_ t: String) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: Lang.current.localeID)
        df.dateFormat = "dd.MM.yyyy"
        let tf = DateFormatter()
        tf.dateFormat = "HH:mm"
        var r = t.replacingOccurrences(of: "{date}", with: df.string(from: Date()))
        r = r.replacingOccurrences(of: "{time}", with: tf.string(from: Date()))
        if r.contains("{clipboard}") {
            r = r.replacingOccurrences(of: "{clipboard}", with: NSPasteboard.general.string(forType: .string) ?? "")
        }
        return r
    }
}

struct SnippetsSettings: View {
    @ObservedObject var store = SnippetStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(T("Qisqartmani yozing — u avtomatik to'liq matnga almashadi. {date}, {time}, {clipboard} ishlatish mumkin.",
                   "Type an abbreviation and it expands automatically. You can use {date}, {time}, {clipboard}.",
                   "Наберите сокращение — оно развернётся в текст. Можно {date}, {time}, {clipboard}."))
                .font(.system(size: 12)).foregroundStyle(Theme.muted)
            ForEach($store.snippets) { $s in
                HStack(alignment: .top, spacing: 8) {
                    TextField(";abbr", text: $s.abbr).textFieldStyle(.roundedBorder).frame(width: 110)
                        .font(.system(size: 12.5, design: .monospaced))
                    TextField(T("Matn", "Text", "Текст"), text: $s.text, axis: .vertical)
                        .textFieldStyle(.roundedBorder).lineLimit(1...4)
                    Button { let id = s.id; DispatchQueue.main.async { store.snippets.removeAll { $0.id == id } } } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.plain).foregroundStyle(Theme.muted)
                }
            }
            Button(T("＋ Shablon qo'shish", "＋ Add snippet", "＋ Добавить шаблон")) {
                store.snippets.append(Snippet(abbr: ";", text: ""))
            }.buttonStyle(GhostButtonStyle())
        }
    }
}
