import AppKit
import Combine
import UniformTypeIdentifiers

// MARK: - Fayl elementi

struct FileItem: Identifiable, Hashable {
    let url: URL
    var id: URL { url }
    let name: String
    let isDir: Bool
    let isPackage: Bool
    let size: Int64?
    let modified: Date?
    let kind: String
    let isHidden: Bool
    /// Arxiv ichidagi element bo'lsa — arxiv ichidagi yo'li
    var archivePath: String? = nil
    var tags: [String] = []

    var isFolderLike: Bool { isDir && !isPackage }
    var ext: String { url.pathExtension.lowercased() }

    static let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey,
                                         .localizedTypeDescriptionKey, .isHiddenKey, .localizedNameKey, .tagNamesKey]

    init(url: URL, name: String, isDir: Bool, isPackage: Bool, size: Int64?, modified: Date?, kind: String, isHidden: Bool, archivePath: String? = nil) {
        self.url = url; self.name = name; self.isDir = isDir; self.isPackage = isPackage; self.size = size
        self.modified = modified; self.kind = kind; self.isHidden = isHidden; self.archivePath = archivePath
    }

    init?(url: URL) {
        guard let v = try? url.resourceValues(forKeys: Set(FileItem.keys)) else { return nil }
        let dir = v.isDirectory ?? false
        // Fayllarda kengaytma doim ko'rinadi (Windows odatidagidek); papkalarda — tizim nomi
        self.init(url: url, name: dir ? (v.localizedName ?? url.lastPathComponent) : url.lastPathComponent, isDir: dir, isPackage: v.isPackage ?? false,
                  size: dir ? nil : Int64(v.fileSize ?? 0), modified: v.contentModificationDate,
                  kind: v.localizedTypeDescription ?? "", isHidden: v.isHidden ?? url.lastPathComponent.hasPrefix("."))
        self.tags = v.tagNames ?? []
    }
}

enum SortKey: String { case name, date, size, kind }

enum FilesPrefs {
    static var d: UserDefaults { .standard }
    static var showHidden: Bool { get { d.bool(forKey: "files.hidden") } set { d.set(newValue, forKey: "files.hidden") } }
    static var folderSizes: Bool { get { d.object(forKey: "files.sizes") as? Bool ?? true } set { d.set(newValue, forKey: "files.sizes") } }
    static var winKeys: Bool { get { d.bool(forKey: "files.winKeys") } set { d.set(newValue, forKey: "files.winKeys") } }
    static var cleanDrives: Bool { get { d.object(forKey: "files.cleanDrives") as? Bool ?? true } set { d.set(newValue, forKey: "files.cleanDrives") } }
    /// Max Finder oynasi ochiq paytida Dock'da belgi chiqsinmi (yopilganda doim yo'qoladi)
    static var dockWhileOpen: Bool { get { d.object(forKey: "files.dockWhileOpen") as? Bool ?? false } set { d.set(newValue, forKey: "files.dockWhileOpen") } }
    static var dual: Bool { get { d.object(forKey: "files.dual") as? Bool ?? true } set { d.set(newValue, forKey: "files.dual") } }
    static var preview: Bool { get { d.object(forKey: "files.preview") as? Bool ?? true } set { d.set(newValue, forKey: "files.preview") } }
}

// MARK: - Papka hajmlari (fonda, keshlanadi)

@MainActor
final class FolderSizes: ObservableObject {
    static let shared = FolderSizes()
    @Published private(set) var version = 0
    private var cache: [URL: Int64] = [:]
    private var pending: [URL: Operation] = [:]
    private var owned: [UUID: Set<URL>] = [:]
    private var interest: [URL: Set<UUID>] = [:]
    private var bumpScheduled = false
    private let queue: OperationQueue = {
        let q = OperationQueue(); q.maxConcurrentOperationCount = 1; q.qualityOfService = .utility; return q
    }()

    func size(_ u: URL) -> Int64? { cache[u.standardizedFileURL] }

    /// Juda katta/sekin joylar (Kutubxona, iCloud, disklar ildizi) hisoblanmaydi
    nonisolated static func skip(_ u: URL) -> Bool {
        let p = u.standardizedFileURL.path
        if p == "/Volumes" || p == "/System" || p == "/private" || p == "/Library" { return true }
        if p == NSHomeDirectory() + "/Library" || p.contains("/CloudStorage") || p.contains("/Mobile Documents") { return true }
        // Disk ildizi (masalan /Volumes/T9)
        if p.hasPrefix("/Volumes/") && p.split(separator: "/").count == 2 { return true }
        return false
    }

    /// Panel ko'rsatayotgan papkalar. Hech bir panel kerak qilmagan hisob bekor qilinadi.
    func request(_ urls: [URL], owner: UUID) {
        guard FilesPrefs.folderSizes else { return }
        let want = Set(urls.map(\.standardizedFileURL))
        for u in owned[owner] ?? [] where !want.contains(u) { drop(u, owner) }
        owned[owner] = want
        for u in want {
            interest[u, default: []].insert(owner)
            if cache[u] == nil && pending[u] == nil { enqueue(u) }
        }
    }

    /// Panel yoki tab yopilganda
    func release(owner: UUID) {
        for u in owned[owner] ?? [] { drop(u, owner) }
        owned[owner] = nil
    }

    private func drop(_ u: URL, _ owner: UUID) {
        interest[u]?.remove(owner)
        if interest[u]?.isEmpty ?? true {
            interest[u] = nil
            if let op = pending[u] { op.cancel(); pending[u] = nil }
        }
    }

    private func enqueue(_ u: URL) {
        guard !FolderSizes.skip(u), pending[u] == nil else { return }
        let op = BlockOperation()
        op.addExecutionBlock { [weak op] in
            let s = FolderSizes.compute(u) { op?.isCancelled ?? true }
            // Kuchli havola: aks holda navbat op'ni bo'shatgach "bekor qilingan" deb natija tashlab yuborilardi
            let held = op
            DispatchQueue.main.async {
                let me = FolderSizes.shared
                let cancelled = held?.isCancelled ?? true
                if me.pending[u] === held { me.pending[u] = nil }
                guard let s, !cancelled else { return }
                me.cache[u] = s
                me.bump()
            }
        }
        pending[u] = op
        queue.addOperation(op)
    }

    /// Ko'p papka birdan tugasa jadval har safar qayta chizilmasin
    private func bump() {
        guard !bumpScheduled else { return }
        bumpScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            self.bumpScheduled = false
            self.version &+= 1
        }
    }

    /// O'zgargan joy va uning ota papkalari qayta hisoblanadi
    func invalidate(_ u: URL) {
        var p = u.standardizedFileURL
        while p.path != "/" {
            cache[p] = nil
            // Eski hisob yangi o'zgarishdan oldingi natijani yozib qo'ymasin
            if let op = pending[p] {
                op.cancel(); pending[p] = nil
                if !(interest[p]?.isEmpty ?? true) { enqueue(p) }
            }
            p.deleteLastPathComponent()
        }
    }

    nonisolated static func compute(_ u: URL, cancelled: () -> Bool) -> Int64? {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey]
        guard let en = FileManager.default.enumerator(at: u, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        var n = 0
        for case let f as URL in en {
            n += 1
            if n % 128 == 0 && cancelled() { return nil }
            guard let v = try? f.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
            total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        return total
    }
}

// MARK: - Joylashuv

/// displayName va ulangan disklar har safar diskdan so'ralmasin (sekin diskda oyna qotadi)
enum DisplayNames {
    private static let lock = NSLock()
    private static var names: [String: (String, Date)] = [:]
    private static var vols: (Set<String>, Date) = ([], .distantPast)

    static func name(_ path: String) -> String {
        lock.lock()
        if let (n, t) = names[path], Date().timeIntervalSince(t) < 15 { lock.unlock(); return n }
        lock.unlock()
        let n = FileManager.default.displayName(atPath: path)
        lock.lock(); names[path] = (n, Date()); if names.count > 500 { names.removeAll() }; lock.unlock()
        return n
    }

    static func volumePaths() -> Set<String> {
        lock.lock()
        if Date().timeIntervalSince(vols.1) < 10 { let v = vols.0; lock.unlock(); return v }
        lock.unlock()
        let v = Set((FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: []) ?? []).map { $0.path })
        lock.lock(); vols = (v, Date()); lock.unlock()
        return v
    }
}

enum Location: Equatable {
    case folder(URL)
    /// Arxiv ichida: arxiv fayli va ichki yo'l ("" — ildiz)
    case archive(URL, String)

    var title: String {
        switch self {
        case .folder(let u): return DisplayNames.name(u.path)
        case .archive(let a, let p): return p.isEmpty ? a.lastPathComponent : (p as NSString).lastPathComponent
        }
    }
    var folderURL: URL? { if case .folder(let u) = self { return u }; return nil }
    /// Yo'l bo'laklari: (nom, joylashuv)
    var crumbs: [(String, Location)] {
        switch self {
        case .folder(let u):
            var out: [(String, Location)] = []
            var cur = u.standardizedFileURL
            let vols = DisplayNames.volumePaths()
            while true {
                out.insert((DisplayNames.name(cur.path), .folder(cur)), at: 0)
                if cur.path == "/" || vols.contains(cur.path) || cur.path == NSHomeDirectory() { break }
                cur.deleteLastPathComponent()
            }
            return out
        case .archive(let a, let p):
            var out = Location.folder(a.deletingLastPathComponent()).crumbs
            out.append((a.lastPathComponent, .archive(a, "")))
            var acc = ""
            for part in p.split(separator: "/") {
                acc = acc.isEmpty ? String(part) : acc + "/" + part
                out.append((String(part), .archive(a, acc)))
            }
            return out
        }
    }
}

// MARK: - Panel (bitta papka ko'rinishi)

@MainActor
final class PaneModel: ObservableObject, Identifiable {
    let id = UUID()
    @Published private(set) var location: Location
    @Published private(set) var items: [FileItem] = [] { didSet { shownCache = nil } }
    @Published var selection: Set<URL> = []
    /// Yangi yaratilgan element — ro'yxatda paydo bo'lishi bilan nomi yoziladi
    var renameRequest: URL?
    @Published var sortKey: SortKey = .name { didSet { shownCache = nil } }
    @Published var ascending = true { didSet { shownCache = nil } }
    @Published private(set) var loading = false
    @Published var error: String?
    /// Ism bo'yicha tez filtr
    @Published var filter = "" { didSet { shownCache = nil; if !selection.isEmpty { let vis = Set(shown.map(\.url)); let keep = selection.intersection(vis); if keep != selection { selection = keep } } } }
    private var back: [Location] = []
    private var fwd: [Location] = []
    private var watcher: DispatchSourceFileSystemObject?
    private var watchedPath: String?
    private var watchGen = 0
    private var gen = 0
    /// Hozir `items` qaysi joylashuvga tegishli
    private var loadedLoc: Location?

    init(_ loc: Location) { location = loc; reload() }

    var canBack: Bool { !back.isEmpty }
    var canForward: Bool { !fwd.isEmpty }

    private var shownCache: [FileItem]?
    private var shownVer = -1

    /// Saralangan ro'yxat bir marta hisoblanadi (har chaqiruvda emas)
    var shown: [FileItem] {
        let ver = sortKey == .size ? FolderSizes.shared.version : 0
        if let c = shownCache, ver == shownVer { return c }
        let f = filter.trimmingCharacters(in: .whitespaces).lowercased()
        let base = f.isEmpty ? items : items.filter { $0.name.lowercased().contains(f) }
        let r = base.sorted(by: comparator)
        shownCache = r; shownVer = ver
        return r
    }

    private func comparator(_ a: FileItem, _ b: FileItem) -> Bool {
        if a.isFolderLike != b.isFolderLike { return a.isFolderLike }
        func sz(_ i: FileItem) -> Int64 { i.isDir ? (FolderSizes.shared.size(i.url) ?? -1) : (i.size ?? 0) }
        // Kamayish tartibi — argumentlarni almashtirib (teng kalitlarda "!r" tartibni buzardi)
        let (x, y) = ascending ? (a, b) : (b, a)
        switch sortKey {
        case .name: break
        case .date:
            let dx = x.modified ?? .distantPast, dy = y.modified ?? .distantPast
            if dx != dy { return dx < dy }
        case .size:
            let sx = sz(x), sy = sz(y)
            if sx != sy { return sx < sy }
        case .kind:
            let c = x.kind.localizedStandardCompare(y.kind)
            if c != .orderedSame { return c == .orderedAscending }
        }
        let c = x.name.localizedStandardCompare(y.name)
        if c != .orderedSame { return c == .orderedAscending }
        return x.url.path < y.url.path
    }

    var selectedItems: [FileItem] { shown.filter { selection.contains($0.url) } }

    func go(_ loc: Location, record: Bool = true) {
        guard loc != location else { reload(); return }
        if record { back.append(location); fwd.removeAll() }
        location = loc
        selection = []
        filter = ""
        if case .folder(let u) = loc { FolderFrecency.visit(u) }
        reload()
    }

    func goBack() { guard let l = back.popLast() else { return }; fwd.append(location); location = l; selection = []; filter = ""; reload() }
    func goForward() { guard let l = fwd.popLast() else { return }; back.append(location); location = l; selection = []; filter = ""; reload() }

    func goUp() {
        switch location {
        case .folder(let u):
            guard u.path != "/" else { return }
            let parent = u.deletingLastPathComponent()
            go(.folder(parent)); selection = [u]
        case .archive(let a, let p):
            if p.isEmpty { go(.folder(a.deletingLastPathComponent())); selection = [a] }
            else { go(.archive(a, (p as NSString).deletingLastPathComponent)) }
        }
    }

    func reload(silent: Bool = false) {
        gen += 1
        let g = gen
        let loc = location
        let hidden = FilesPrefs.showHidden
        if !silent { loading = true; error = nil }
        // Sekin diskda eski papka qatorlari yangi yo'l ostida turib qolmasin
        if loadedLoc != loc {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, g == self.gen, self.loadedLoc != loc else { return }
                if !self.items.isEmpty { self.items = [] }
                if !self.loading { self.loading = true }
            }
        }
        watch()
        DispatchQueue.global(qos: .userInitiated).async {
            var out: [FileItem] = []
            var err: String?
            switch loc {
            case .folder(let u):
                do {
                    let urls = try FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: FileItem.keys,
                                                                           options: hidden ? [] : [.skipsHiddenFiles])
                    out = urls.compactMap { FileItem(url: $0) }
                } catch {
                    let code = (error as NSError).code
                    err = code == NSFileReadNoPermissionError
                        ? T("Bu papkaga ruxsat yöq", "You don’t have permission to open this folder", "Нет доступа к этой папке")
                        : error.localizedDescription
                }
            case .archive(let a, let p):
                if let idx = ArchiveIndex.load(a) { out = idx.children(of: p) } else { err = T("Arxivni öqib bölmadi", "Couldn’t read the archive", "Не удалось прочитать архив") }
            }
            DispatchQueue.main.async {
                guard g == self.gen else { return }
                self.loadedLoc = loc
                if self.items != out { self.items = out }
                if self.error != err { self.error = err }
                if self.loading { self.loading = false }
                let alive = Set(out.map(\.url))
                let keep = self.selection.filter { alive.contains($0) }
                if keep != self.selection { self.selection = keep }
                FolderSizes.shared.request(out.filter { $0.isDir && $0.archivePath == nil }.map(\.url), owner: self.id)
            }
        }
    }

    /// Papka o'zgarsa — avtomatik yangilanadi
    private func watch() {
        guard case .folder(let u) = location else { watcher?.cancel(); watcher = nil; watchedPath = nil; return }
        if watchedPath == u.path && watcher != nil { return }
        watcher?.cancel(); watcher = nil
        watchedPath = u.path
        watchGen &+= 1
        let g = watchGen
        // open() sekin/uyquda diskda qotadi — asosiy oqimda chaqirmaymiz
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let fd = open(u.path, O_EVTONLY)
            guard fd >= 0 else { return }
            DispatchQueue.main.async {
                guard let self, g == self.watchGen else { close(fd); return }
                let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete, .revoke], queue: .main)
                var pending = false
                src.setEventHandler { [weak self] in
                    guard !pending else { return }
                    pending = true
                    let gone = src.data.contains(.delete) || src.data.contains(.rename) || src.data.contains(.revoke)
                    // Nusxalash paytida papka tez-tez o'zgaradi — kamroq yangilaymiz
                    let delay = FileOps.shared.activeCount > 0 ? 1.5 : 0.25
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        pending = false
                        guard let self else { return }
                        FolderSizes.shared.invalidate(u)
                        if gone, self.watchGen == g {
                            // papka o'chirildi/nomi o'zgardi — eski inode'ga bog'lanib qolmaymiz
                            self.watcher?.cancel(); self.watcher = nil; self.watchedPath = nil
                            if FileManager.default.fileExists(atPath: u.path) { self.watch() }
                            else if case .folder(let cur) = self.location, cur == u { self.goUp() }
                        }
                        self.reload(silent: true)
                    }
                }
                src.setCancelHandler { close(fd) }
                src.resume()
                self.watcher = src
            }
        }
    }

    deinit {
        watcher?.cancel()
        let me = id
        Task { @MainActor in FolderSizes.shared.release(owner: me) }
    }
}

// MARK: - Tab (ikki panel)

@MainActor
final class TabModel: ObservableObject, Identifiable {
    let id = UUID()
    let left: PaneModel
    let right: PaneModel
    @Published var activeRight = false
    private var bag: [AnyCancellable] = []

    init(left: Location, right: Location) {
        self.left = PaneModel(left)
        self.right = PaneModel(right)
        for p in [self.left, self.right] {
            p.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        }
    }

    var active: PaneModel { activeRight && FilesPrefs.dual ? right : left }
    var other: PaneModel { activeRight ? left : right }
}

// MARK: - Ko'p kiriladigan papkalar (tez o'tish)

enum FolderFrecency {
    private static let key = "files.frecency"
    static func visit(_ u: URL) {
        var d = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
        let now = Date().timeIntervalSince1970
        d[u.path] = (d[u.path] ?? 0) * 0.98 + 1 + now / 1e12
        if d.count > 400 { for k in d.sorted(by: { $0.value < $1.value }).prefix(100).map(\.key) { d[k] = nil } }
        UserDefaults.standard.set(d, forKey: key)
    }
    static func top(matching q: String, limit: Int = 6) -> [URL] {
        let d = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
        let q = q.lowercased()
        return d.filter { k, _ in
            let name = (k as NSString).lastPathComponent.lowercased()
            return q.isEmpty || name.hasPrefix(q) || name.contains(q)
        }
        .sorted { $0.value > $1.value }.prefix(limit)
        .map { URL(fileURLWithPath: $0.key) }
        .filter { FileManager.default.fileExists(atPath: $0.path) }
    }
}

// MARK: - Formatlash

enum Fmt {
    /// Ilova tilida, "Zero KB" o'rniga raqam bilan; istalgan oqimdan chaqirsa bo'ladi
    static func size(_ b: Int64?) -> String {
        guard let b else { return "—" }
        return b.formatted(.byteCount(style: .file, allowedUnits: .all, spellsOutZero: false, includesActualByteCount: false).locale(Lang.current.locale))
    }
    static let date: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short; f.doesRelativeDateFormatting = true; return f
    }()
    static func date(_ d: Date?) -> String {
        guard let d else { return "—" }
        date.locale = Lang.current.locale
        return date.string(from: d)
    }
}
