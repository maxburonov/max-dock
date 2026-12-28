import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - So'rovni tushunish (oddiy tilda)

struct QChip: Identifiable {
    let id = UUID()
    let icon: String
    let text: String
}

struct ParsedQuery {
    var chips: [QChip] = []
    var words: [String] = []
    var exts: [String] = []
    var types: [String] = []
    var foldersOnly = false
    var since: Date?
    var minSize: Int64?
    var folderName: String?
    var tag: String?

    var isEmpty: Bool { words.isEmpty && exts.isEmpty && types.isEmpty && !foldersOnly && since == nil && minSize == nil && tag == nil }

    func predicate() -> NSPredicate {
        var subs: [NSPredicate] = []
        for w in words { subs.append(NSPredicate(format: "%K CONTAINS[cd] %@", NSMetadataItemFSNameKey, w)) }
        if !exts.isEmpty {
            subs.append(NSCompoundPredicate(orPredicateWithSubpredicates: exts.map { NSPredicate(format: "%K ENDSWITH[c] %@", NSMetadataItemFSNameKey, "." + $0) }))
        }
        if !types.isEmpty {
            subs.append(NSCompoundPredicate(orPredicateWithSubpredicates: types.map { NSPredicate(format: "%K == %@", NSMetadataItemContentTypeTreeKey, $0) }))
        }
        if foldersOnly { subs.append(NSPredicate(format: "%K == %@", NSMetadataItemContentTypeKey, "public.folder")) }
        if let d = since { subs.append(NSPredicate(format: "%K >= %@", NSMetadataItemFSContentChangeDateKey, d as NSDate)) }
        if let s = minSize { subs.append(NSPredicate(format: "%K > %@", NSMetadataItemFSSizeKey, NSNumber(value: s))) }
        if let t = tag { subs.append(NSPredicate(format: "%K ==[c] %@", "kMDItemUserTags", t)) }
        if subs.isEmpty { return NSPredicate(value: false) }
        return NSCompoundPredicate(andPredicateWithSubpredicates: subs)
    }
}

enum QueryParser {
    static let knownExts: Set<String> = ["wav", "mp3", "flac", "m4a", "aiff", "aif", "ogg", "aac", "mp4", "mov", "mkv", "avi", "webm",
                                         "jpg", "jpeg", "png", "heic", "gif", "webp", "psd", "svg", "pdf", "zip", "rar", "7z", "dmg", "pkg",
                                         "app", "als", "logicx", "flp", "txt", "md", "docx", "xlsx", "pptx", "csv", "json", "mid", "midi"]

    static let typeWords: [String: String] = [
        "audio": "public.audio", "music": "public.audio", "song": "public.audio", "songs": "public.audio", "track": "public.audio", "tracks": "public.audio",
        "musiqa": "public.audio", "музыка": "public.audio", "аудио": "public.audio", "трек": "public.audio", "треки": "public.audio",
        "video": "public.movie", "videos": "public.movie", "видео": "public.movie", "kino": "public.movie",
        "image": "public.image", "images": "public.image", "photo": "public.image", "photos": "public.image", "picture": "public.image",
        "pictures": "public.image", "rasm": "public.image", "rasmlar": "public.image", "фото": "public.image", "картинки": "public.image", "изображения": "public.image",
        "document": "public.composite-content", "documents": "public.composite-content", "hujjat": "public.composite-content", "документ": "public.composite-content",
        "archive": "public.archive", "archives": "public.archive", "arxiv": "public.archive", "архив": "public.archive",
    ]

    static let folderWords: Set<String> = ["folder", "folders", "papka", "papkalar", "папка", "папки"]

    private static func take(_ pattern: String, from s: inout String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        var groups: [String] = []
        for i in 0..<m.numberOfRanges {
            let r = m.range(at: i)
            groups.append(r.location == NSNotFound ? "" : ns.substring(with: r))
        }
        s = ns.replacingCharacters(in: m.range, with: " ")
        return groups
    }

    static func parse(_ raw: String) -> ParsedQuery {
        var q = ParsedQuery()
        var s = " " + raw.lowercased() + " "
        let cal = Calendar.current
        let sod = cal.startOfDay(for: Date())

        if let g = take(#"tag:(\S+)"#, from: &s) {
            let t = g[1].prefix(1).uppercased() + g[1].dropFirst()
            q.tag = t
            q.chips.append(QChip(icon: "tag", text: T("Yorliq: \(FinderTag.title(t))", "Tag is \(FinderTag.title(t))", "Тег: \(FinderTag.title(t))")))
        }
        if let g = take(#"(?:bigger than|larger than|more than|over|>|katta|больше)\s*(\d+(?:[.,]\d+)?)\s*(kb|mb|gb|кб|мб|гб)"#, from: &s) {
            let n = Double(g[1].replacingOccurrences(of: ",", with: ".")) ?? 0
            let u = g[2].lowercased()
            let mult: Double = (u == "gb" || u == "гб") ? 1_073_741_824 : ((u == "mb" || u == "мб") ? 1_048_576 : 1024)
            q.minSize = Int64(min(n, 1_000_000) * mult)
            q.chips.append(QChip(icon: "arrow.up.right.square", text: T("Hajmi > \(g[1]) \(u.uppercased())", "Size over \(g[1]) \(u.uppercased())", "Размер > \(g[1]) \(u.uppercased())")))
        }
        if let g = take(#"(?:last|past|oxirgi|последние|за)\s+(\d+)\s*(days?|d|kun\w*|дн\w*|weeks?|hafta\w*|недел\w*|months?|oy\w*|месяц\w*|years?|yil\w*|год\w*|лет)\b"#, from: &s) {
            let n = min(Int(g[1]) ?? 1, 100_000)
            let u = g[2].lowercased()
            let per: Int
            if u.hasPrefix("w") || u.hasPrefix("h") || u.hasPrefix("н") { per = 7 }
            else if u.hasPrefix("m") || u.hasPrefix("o") || u.hasPrefix("м") { per = 30 }
            else if u.hasPrefix("y") || u.hasPrefix("г") || u.hasPrefix("л") { per = 365 }
            else { per = 1 }
            let days = n * per
            q.since = cal.date(byAdding: .day, value: -days, to: sod)
            q.chips.append(QChip(icon: "calendar", text: T("Oxirgi \(days) kun", "Last \(days) days", "Последние \(days) дн.")))
        } else if let g = take(#"(?:last|past|oxirgi|последн\w+)\s+(week|hafta\w*|неделю|month|oy|месяц|year|yil|год)"#, from: &s) {
            let u = g[1].lowercased()
            let days = (u.hasPrefix("w") || u.hasPrefix("h") || u.hasPrefix("н")) ? 7 : ((u.hasPrefix("m") || u.hasPrefix("o") || u.hasPrefix("м")) ? 30 : 365)
            q.since = cal.date(byAdding: .day, value: -days, to: sod)
            q.chips.append(QChip(icon: "calendar", text: T("Oxirgi \(days) kun", "Last \(days) days", "Последние \(days) дн.")))
        } else if take(#"(?<![\p{L}])(?:yesterday|kecha|keça|вчера)(?![\p{L}])"#, from: &s) != nil {
            q.since = cal.date(byAdding: .day, value: -1, to: sod)
            q.chips.append(QChip(icon: "calendar", text: T("Keça", "Since yesterday", "Со вчера")))
        } else if take(#"(?<![\p{L}])(?:today|bugun|сегодня)(?![\p{L}])"#, from: &s) != nil {
            q.since = sod
            q.chips.append(QChip(icon: "calendar", text: T("Bugun", "Today", "Сегодня")))
        }
        if let g = take(#"(?<![\p{L}])(?:in|в|ichida|içida)\s+(\S+)"#, from: &s) {
            q.folderName = g[1]
            q.chips.append(QChip(icon: "folder", text: T("Papka: \(g[1])", "In \(g[1])", "В папке: \(g[1])")))
        }
        for w in s.split(separator: " ").map(String.init) where !w.isEmpty {
            if knownExts.contains(w) || (w.hasPrefix(".") && knownExts.contains(String(w.dropFirst()))) {
                let e = w.hasPrefix(".") ? String(w.dropFirst()) : w
                if !q.exts.contains(e) { q.exts.append(e); q.chips.append(QChip(icon: "doc", text: T("Turi: \(e.uppercased())", "Kind is \(e.uppercased())", "Тип: \(e.uppercased())"))) }
            } else if let t = typeWords[w] {
                if !q.types.contains(t) { q.types.append(t); q.chips.append(QChip(icon: "doc", text: T("Turi: \(w)", "Kind is \(w)", "Тип: \(w)"))) }
            } else if folderWords.contains(w) {
                q.foldersOnly = true
                q.chips.append(QChip(icon: "folder", text: T("Turi: papka", "Kind is folder", "Тип: папка")))
            } else {
                q.words.append(w)
                q.chips.append(QChip(icon: "textformat", text: T("Nomida: \(w)", "Name contains \(w)", "Имя содержит \(w)")))
            }
        }
        return q
    }
}

/// «In MAXBRO» — papkani nomi bo'yicha topish
final class FolderPins: @unchecked Sendable {
    static let shared = FolderPins()
    private let lock = NSLock()
    private var map: [String: URL] = [:]
    /// Menyudan tanlangan aniq papka — nomi bo'yicha emas, o'zi bo'yicha qidiriladi
    func pin(_ url: URL) -> String {
        let key = url.lastPathComponent.lowercased().replacingOccurrences(of: " ", with: "_")
        lock.lock(); map[key] = url; lock.unlock()
        return key
    }
    func get(_ key: String) -> URL? { lock.lock(); defer { lock.unlock() }; return map[key] }
}

enum FolderLookup {
    nonisolated static func find(_ name: String) -> URL? {
        if let p = FolderPins.shared.get(name.lowercased()) { return p }
        let fm = FileManager.default
        let n = name.lowercased()
        var roots: [URL] = [URL(fileURLWithPath: NSHomeDirectory())]
        roots += (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: "/Volumes"), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        var level = roots
        for depth in 0..<4 {
            var next: [URL] = []
            for dir in level {
                guard let subs = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey], options: [.skipsHiddenFiles]) else { continue }
                for s in subs {
                    guard let v = try? s.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]), v.isDirectory == true, v.isPackage != true else { continue }
                    let last = s.lastPathComponent.lowercased()
                    if last == n || (depth > 0 && last.hasPrefix(n)) { return s }
                    if last == "library" || last == "node_modules" || last == "applications" { continue }
                    next.append(s)
                }
                if next.count > 4000 { break }
            }
            level = next
        }
        return nil
    }
}

// MARK: - Palitra modeli

struct PaletteEntry: Identifiable {
    let url: URL
    let isJump: Bool
    var id: String { (isJump ? "j:" : "r:") + url.path }
}

@MainActor
final class PaletteModel: ObservableObject {
    @Published var text = "" { didSet { if oldValue != text { schedule() } } }
    @Published var chips: [QChip] = []
    @Published var results: [URL] = []
    @Published var jumps: [URL] = []
    @Published var selected = 0
    @Published var searching = false
    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var work: DispatchWorkItem?
    private var gen = 0
    /// Yozish tugamagan — hali qidiruv boshlanmagan
    private(set) var runPending = false

    /// Enter bosilganda matn bo'yicha qidiruv hali ishga tushmagan bo'lsa — hoziroq ishga tushiradi
    func flushIfPending() -> Bool {
        guard runPending else { return false }
        work?.cancel()
        run()
        return true
    }

    var entries: [PaletteEntry] { jumps.map { PaletteEntry(url: $0, isJump: true) } + results.map { PaletteEntry(url: $0, isJump: false) } }
    var current: PaletteEntry? { let e = entries; return selected >= 0 && selected < e.count ? e[selected] : nil }

    func reset(_ preset: String) {
        stop()
        results = []
        jumps = []
        chips = []
        selected = 0
        text = preset
        schedule()
    }

    func move(_ d: Int) {
        let n = entries.count
        guard n > 0 else { return }
        selected = min(max(selected + d, 0), n - 1)
    }

    private func schedule() {
        work?.cancel()
        runPending = true
        if !text.trimmingCharacters(in: .whitespaces).isEmpty { searching = true }
        let w = DispatchWorkItem { [weak self] in Task { @MainActor in self?.run() } }
        work = w
        // Yozib bo'lgach butun matn bo'yicha qidiriladi (har harfda emas)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: w)
    }

    private func run() {
        runPending = false
        gen += 1
        let g = gen
        let t = text.trimmingCharacters(in: .whitespaces)
        let p = QueryParser.parse(t)
        chips = p.chips
        selected = 0
        // Tez o'tish: 1–8 harf, bo'sh joysiz
        if !t.isEmpty, !t.contains(" "), t.count <= 8, !t.contains(":") { jumps = FolderFrecency.top(matching: t, limit: 4) } else { jumps = [] }
        guard !p.isEmpty else { stop(); results = []; return }
        searching = true
        if let name = p.folderName {
            DispatchQueue.global(qos: .userInitiated).async {
                let url = FolderLookup.find(name)
                Task { @MainActor in
                    guard g == self.gen else { return }
                    if let url { self.start(p, scope: url) }
                    else { self.stop(); self.results = []; self.searching = false }
                }
            }
        } else {
            start(p, scope: nil)
        }
    }

    private func start(_ p: ParsedQuery, scope: URL?) {
        stop()
        // stop() bayroqni o'chiradi — natija kelguncha "Qidirilmoqda…" ko'rinsin, "topilmadi" emas
        searching = true
        let q = NSMetadataQuery()
        q.predicate = p.predicate()
        if let s = scope { q.searchScopes = [s] }
        else {
            var scopes: [Any] = [URL(fileURLWithPath: NSHomeDirectory())]
            for v in Volumes.shared.list where !v.isRoot { scopes.append(v.url) }
            q.searchScopes = scopes
        }
        q.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemFSContentChangeDateKey, ascending: false)]
        q.notificationBatchingInterval = 0.15
        let nc = NotificationCenter.default
        for n in [NSNotification.Name.NSMetadataQueryDidFinishGathering, NSNotification.Name.NSMetadataQueryDidUpdate] {
            observers.append(nc.addObserver(forName: n, object: q, queue: .main) { [weak self] note in
                let fin = note.name == .NSMetadataQueryDidFinishGathering
                // Eski (to'xtatilgan) so'rovning kechikkan natijasi yangisini bosmasin
                Task { @MainActor in
                    guard let self, self.query === q else { return }
                    self.collect(finished: fin)
                }
            })
        }
        query = q
        q.start()
    }

    private func collect(finished: Bool) {
        guard let q = query else { return }
        q.disableUpdates()
        var out: [URL] = []
        let n = min(q.resultCount, 800)
        let lib = NSHomeDirectory() + "/Library/"
        for i in 0..<n {
            if out.count >= 60 { break }
            guard let it = q.result(at: i) as? NSMetadataItem, let path = it.value(forAttribute: NSMetadataItemPathKey) as? String else { continue }
            if path.hasPrefix(lib) || path.contains("/.") { continue }
            out.append(URL(fileURLWithPath: path))
        }
        q.enableUpdates()
        // Jonli natijalar tartibi o'zgarsa ham foydalanuvchi tanlagan qator o'sha fayl bo'lib qolsin
        let cur = selected > 0 ? current?.url : nil
        results = Array(out.prefix(60))
        if finished { searching = false }
        if let cur, let i = entries.firstIndex(where: { $0.url == cur }) { selected = i }
        else if selected >= entries.count { selected = 0 }
    }

    func stop() {
        work?.cancel()
        gen += 1
        query?.stop()
        query = nil
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers = []
        searching = false
    }

    // MARK: Amallar

    func revealSelected(_ st: FinderState) {
        guard let e = current else { return }
        close(st)
        var isD: ObjCBool = false
        FileManager.default.fileExists(atPath: e.url.path, isDirectory: &isD)
        if e.isJump || (isD.boolValue && e.url.pathExtension.isEmpty) { st.pane.go(.folder(e.url)) }
        else { st.reveal(e.url) }
    }

    func openSelected(_ st: FinderState) {
        guard let e = current else { return }
        close(st)
        var isD: ObjCBool = false
        FileManager.default.fileExists(atPath: e.url.path, isDirectory: &isD)
        let pkg = (try? e.url.resourceValues(forKeys: [.isPackageKey]).isPackage) == true
        if isD.boolValue && !pkg && !FinderState.browseExts.contains(e.url.pathExtension.lowercased()) && e.url.pathExtension != "app" { st.pane.go(.folder(e.url)) }
        else { NSWorkspace.shared.open(e.url) }
    }

    func close(_ st: FinderState) {
        stop()
        st.palette = false
        TableRegistry.focus(st.pane)
    }
}

// MARK: - Palitra ko'rinishi

struct PaletteView: View {
    @ObservedObject var st: FinderState
    @ObservedObject var m: PaletteModel
    @FocusState private var focus: Bool

    init(st: FinderState) {
        self.st = st
        self.m = st.paletteModel
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.10).onTapGesture { m.close(st) }
            VStack(spacing: 0) {
                searchRow
                if !m.chips.isEmpty { chipRow }
                Divider()
                list
                if let e = m.current { Divider(); actions(e) }
                Divider()
                footer
            }
            .frame(width: 660)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .windowBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.18), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 22, y: 8)
            .padding(.top, 84)
        }
    }

    private var searchRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 16)).foregroundColor(.secondary)
            TextField(T("Nima qidiramiz? masalan: wav oxirgi 30 kun içida MAXBRO", "Search anything — e.g. wav last 30 days in MAXBRO", "Что ищем? например: wav последние 30 дней в MAXBRO"), text: $m.text)
                .textFieldStyle(.plain).font(.system(size: 17))
                .focused($focus)
                .onAppear { DispatchQueue.main.async { focus = true } }
            if m.searching { ProgressView().controlSize(.small).scaleEffect(0.7) }
            Text("esc").font(.system(size: 11, weight: .medium)).foregroundColor(.secondary)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
        }
        .padding(.horizontal, 16).frame(height: 54)
    }

    private var chipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(m.chips) { c in
                    HStack(spacing: 4) {
                        Image(systemName: c.icon).font(.system(size: 10))
                        Text(c.text).font(.system(size: 12))
                    }
                    .padding(.horizontal, 8).frame(height: 22)
                    .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                    .foregroundColor(.accentColor)
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 30)
    }

    private var list: some View {
        let entries = m.entries
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in
                        row(e, selected: i == m.selected)
                            .id(e.id)
                            .onTapGesture { m.selected = i; m.revealSelected(st) }
                    }
                    if entries.isEmpty {
                        Text(m.text.isEmpty ? T("Yozing — Spotlight indeksi bilan qidiriladi", "Type to search with the Spotlight index", "Начните вводить — поиск по индексу Spotlight")
                                            : (m.searching ? T("Qidirilmoqda…", "Searching…", "Поиск…") : T("Heç narsa topilmadi", "No results", "Ничего не найдено")))
                            .font(.system(size: 13)).foregroundColor(.secondary).padding(.vertical, 28)
                    }
                }
            }
            .frame(height: 300)
            .onChange(of: m.selected) { i in
                let e = m.entries
                if i >= 0, i < e.count { proxy.scrollTo(e[i].id) }
            }
        }
    }

    private func row(_ e: PaletteEntry, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: e.url.path)).resizable().frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(e.url.lastPathComponent).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(e.url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.system(size: 11)).foregroundColor(.secondary).lineLimit(1).truncationMode(.head)
            }
            Spacer()
            if e.isJump { Text(T("Ötiş", "Go to", "Перейти")).font(.system(size: 11)).foregroundColor(.secondary) }
            else if selected { Text("↩").font(.system(size: 12)).foregroundColor(.secondary) }
        }
        .padding(.horizontal, 16).frame(height: 40)
        .background(selected ? Color.accentColor.opacity(0.18) : Color.clear)
        .contentShape(Rectangle())
    }

    private func actions(_ e: PaletteEntry) -> some View {
        let isAudio = FinderPreview.isAudio(e.url)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                action("folder", T("Papkada körsatiş", "Show in enclosing folder", "Показать в папке"), "↩") { m.revealSelected(st) }
                action("arrow.up.forward.app", T("Oçiş", "Open", "Открыть"), "⌘↩") { m.openSelected(st) }
                action("link", T("Yölni nusxalaş", "Copy path", "Скопировать путь"), "") {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(e.url.path, forType: .string)
                    Toast.show(T("Yöl nusxalandi", "Path copied", "Путь скопирован"), nil, icon: "doc.on.doc", color: Theme.blue, seconds: 1.4)
                }
                if isAudio {
                    action("waveform", T("MP3 ga ögiriş", "Convert to MP3", "Конвертировать в MP3"), "") {
                        m.close(st)
                        ConverterModel.shared.format = .mp3
                        ConverterWindow.show(files: [e.url])
                    }
                }
                action("doc.zipper", T("Siqiş", "Compress", "Сжать"), "") { m.close(st); st.compress([e.url]) }
                action("terminal", T("Terminal şu yerda", "Open Terminal here", "Терминал здесь"), "") {
                    let dir = e.url.hasDirectoryPath ? e.url : e.url.deletingLastPathComponent()
                    m.close(st)
                    NSWorkspace.shared.open([dir], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"), configuration: NSWorkspace.OpenConfiguration())
                }
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 38)
    }

    private func action(_ icon: String, _ title: String, _ key: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11))
                Text(title).font(.system(size: 12))
                if !key.isEmpty { Text(key).font(.system(size: 10)).foregroundColor(.secondary) }
            }
            .padding(.horizontal, 9).frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Text("↑↓").font(.system(size: 11)).foregroundColor(.secondary)
            Text(T("tanlaş", "select", "выбор")).font(.system(size: 11)).foregroundColor(.secondary)
            Text("↩").font(.system(size: 11)).foregroundColor(.secondary)
            Text(T("papkada körsatiş", "reveal", "показать")).font(.system(size: 11)).foregroundColor(.secondary)
            Spacer()
            Text(T("Spotlight indeksi", "Spotlight index", "Индекс Spotlight")).font(.system(size: 11)).foregroundColor(.secondary)
        }
        .padding(.horizontal, 16).frame(height: 28)
    }
}
