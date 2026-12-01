import SwiftUI
import AppKit

// MARK: - Yuklanmalarni avtomatik tartiblash

struct SortRule: Codable, Identifiable, Equatable {
    var id = UUID()
    var exts: String          // "als, logicx"
    var dest: String          // to'liq yo'l (masalan /Volumes/T9/Loyihalar)

    var extList: [String] {
        exts.lowercased().split(whereSeparator: { $0 == "," || $0 == " " || $0 == ";" })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".*")) }.filter { !$0.isEmpty }
    }
}

enum SortCategory: String, CaseIterable, Identifiable {
    case images, audio, video, docs, archives
    var id: String { rawValue }

    var exts: Set<String> {
        switch self {
        case .images: return ["jpg", "jpeg", "png", "heic", "heif", "webp", "gif", "bmp", "tiff", "tif", "svg", "psd", "raw", "cr2", "nef", "arw"]
        case .audio: return ["wav", "mp3", "flac", "aiff", "aif", "m4a", "aac", "ogg", "opus", "wma", "mid", "midi", "alac"]
        case .video: return ["mp4", "mov", "mkv", "avi", "webm", "m4v", "wmv", "flv", "3gp"]
        case .docs: return ["pdf", "doc", "docx", "xls", "xlsx", "csv", "ppt", "pptx", "txt", "rtf", "pages", "numbers", "key", "md", "epub", "odt"]
        case .archives: return ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "dmg", "pkg", "iso"]
        }
    }

    var defaultName: String {
        switch self {
        case .images: return T("Rasmlar", "Images", "Изображения")
        case .audio: return "Audio"
        case .video: return T("Video", "Video", "Видео")
        case .docs: return T("Hujjatlar", "Documents", "Документы")
        case .archives: return T("Arxivlar", "Archives", "Архивы")
        }
    }

    var color: Color {
        switch self {
        case .images: return Theme.green
        case .audio: return Theme.coral
        case .video: return Theme.amber
        case .docs: return Theme.blue
        case .archives: return Theme.c(0x9CA3AF)
        }
    }
}

@MainActor
final class DownloadsSorter: ObservableObject {
    static let shared = DownloadsSorter()

    @Published var rules: [SortRule] = [] { didSet { saveRules() } }
    @Published var counts: [SortCategory: Int] = [:]
    @Published var lastBatch: [(from: URL, to: URL)] = []
    @Published var cleanDMG: Bool = UserDefaults.standard.object(forKey: "dl.cleanDMG") as? Bool ?? false {
        didSet { UserDefaults.standard.set(cleanDMG, forKey: "dl.cleanDMG") }
    }

    private var source: DispatchSourceFileSystemObject?
    private var fd: Int32 = -1
    private var work: DispatchWorkItem?
    private var periodic: Timer?
    private let fm = FileManager.default

    var folder: URL { Paths.home.appendingPathComponent("Downloads", isDirectory: true) }
    private var rulesURL: URL { Paths.support.appendingPathComponent("download-rules.json") }

    private init() {
        if let d = try? Data(contentsOf: rulesURL), let r = try? JSONDecoder().decode([SortRule].self, from: d) { rules = r }
    }

    private func saveRules() {
        if let d = try? JSONEncoder().encode(rules) { try? d.write(to: rulesURL, options: .atomic) }
    }

    /// Kategoriya papkasi nomi — birinchi marta tanlangan tilda saqlanadi, keyin o'zgarmaydi
    func name(_ c: SortCategory) -> String {
        let key = "dl.name.\(c.rawValue)"
        if let n = UserDefaults.standard.string(forKey: key) { return n }
        UserDefaults.standard.set(c.defaultName, forKey: key)
        return c.defaultName
    }

    func start() {
        guard source == nil else { return }
        fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .extend], queue: .main)
        s.setEventHandler { Task { @MainActor in DownloadsSorter.shared.schedule() } }
        let f = fd
        s.setCancelHandler { close(f) }
        s.resume()
        source = s
        let t = Timer(timeInterval: 60, repeats: true) { _ in Task { @MainActor in DownloadsSorter.shared.schedule() } }
        t.tolerance = 10
        RunLoop.main.add(t, forMode: .common)
        periodic = t
        schedule()
        refreshCounts()
    }

    func stop() {
        source?.cancel()
        source = nil
        fd = -1
        periodic?.invalidate()
        periodic = nil
        work?.cancel()
    }

    private func schedule() {
        work?.cancel()
        let w = DispatchWorkItem { Task { @MainActor in DownloadsSorter.shared.sort(manual: false) } }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: w)
    }

    private static let partial: Set<String> = ["crdownload", "download", "part", "partial", "opdownload", "tmp", "td", "!ut", "aria2", "filepart"]

    private var lastSize: [String: Int] = [:]
    private var moving = false

    /// Yoqilgan vaqt — undan oldin yuklanganlarga avtomatik tegilmaydi (faqat "Hozir tartiblash" bilan)
    private var since: Date {
        let k = "dl.since"
        if let t = UserDefaults.standard.object(forKey: k) as? Double { return Date(timeIntervalSince1970: t) }
        let now = Date()
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: k)
        return now
    }

    /// Tartiblaydi. manual=true — "Hozir tartiblash" tugmasi
    func sort(manual: Bool) {
        guard !moving else { return }
        let catFolders = Set(SortCategory.allCases.map { name($0) })
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey, .addedToDirectoryDateKey]
        guard let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        else { return }
        let downloadsPath = folder.resolvingSymlinksInPath().standardizedFileURL.path
        let enabledAt = since
        var plan: [(URL, URL)] = []
        var seen = Set<String>()
        for u in items {
            let name = u.lastPathComponent
            if catFolders.contains(name) { continue }
            guard let v = try? u.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }  // papka/.app — yo'q
            let ext = u.pathExtension.lowercased()
            let size = v.fileSize ?? 0
            seen.insert(u.path)
            if size == 0 { continue }                                             // bo'sh joy egallovchi fayl
            if DownloadsSorter.partial.contains(ext) { continue }
            // Yonida yuklanish fayli bor (.crdownload, .part, .ytdl, .aria2 ...)
            let stem = u.deletingPathExtension().path
            if DownloadsSorter.partial.union(["ytdl"]).contains(where: { fm.fileExists(atPath: u.path + "." + $0) || fm.fileExists(atPath: stem + "." + $0) }) { continue }
            // yt-dlp oraliq fayllari: video.f137.mp4, video.temp.mp4
            let ln = name.lowercased()
            if ln.range(of: #"\.f\d+\.[a-z0-9]+$"#, options: .regularExpression) != nil || ln.contains(".temp.") || ln.contains(".part-") { continue }
            // Yaqinda o'zgargan — hali yozilayotgan bo'lishi mumkin
            let minAge: TimeInterval = manual ? 5 : 60
            if let d = v.contentModificationDate, Date().timeIntervalSince(d) < minAge { continue }
            if !manual {
                if let added = v.addedToDirectoryDate, added < enabledAt { continue }
                // Hajmi ikki tekshiruv orasida o'zgarmagan bo'lishi kerak
                if lastSize[u.path] != size { lastSize[u.path] = size; continue }
            }
            guard let destDir = destination(for: ext) else { continue }
            if destDir.resolvingSymlinksInPath().standardizedFileURL.path == downloadsPath { continue }
            if destDir.path.hasPrefix("/Volumes/") {
                let vol = "/Volumes/" + (destDir.path.dropFirst(9).split(separator: "/").first ?? "")
                guard fm.fileExists(atPath: vol) else { continue }   // T9 ulanmagan
            }
            plan.append((u, destDir))
        }
        lastSize = lastSize.filter { seen.contains($0.key) }
        if cleanDMG { cleanupInstallers() }
        guard !plan.isEmpty else {
            refreshCounts()
            if manual { Toast.show(T("Hammasi joyida", "Already tidy", "Всё уже на местах"), nil, icon: "checkmark", color: Theme.lime, seconds: 1.4) }
            return
        }
        // Ko'chirish fonda: boshqa diskka (T9) katta fayl ilovani qotirib qo'ymasin
        moving = true
        Task.detached(priority: .utility) {
            let fm = FileManager()
            var moved: [(URL, URL)] = []
            for (u, destDir) in plan {
                do {
                    try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
                    let to = Paths.unique(destDir.appendingPathComponent(u.lastPathComponent))
                    try fm.moveItem(at: u, to: to)
                    moved.append((u, to))
                } catch { continue }
            }
            let result = moved
            await MainActor.run { DownloadsSorter.shared.finished(result) }
        }
    }

    private func finished(_ moved: [(URL, URL)]) {
        moving = false
        refreshCounts()
        guard !moved.isEmpty else { return }
        let batch = moved.map { (from: $0.0, to: $0.1) }
        lastBatch = batch
        let first = moved[0]
        let title = moved.count == 1
            ? "\(first.1.lastPathComponent) → \(first.1.deletingLastPathComponent().lastPathComponent)"
            : T("\(moved.count) ta fayl tartiblandi", "\(moved.count) files sorted", "Разложено файлов: \(moved.count)")
        Toast.show(title, "Max Dock", icon: "arrow.down.doc.fill", color: Theme.lime,
                   actions: [
                       ToastAction(title: T("Ochish", "Open", "Открыть")) { NSWorkspace.shared.activateFileViewerSelecting(moved.map { $0.1 }) },
                       ToastAction(title: T("Qaytarish", "Undo", "Отменить")) { DownloadsSorter.shared.undo(batch) },
                   ])
    }

    func destination(for ext: String) -> URL? {
        if let r = rules.first(where: { $0.extList.contains(ext) }), !r.dest.isEmpty {
            return URL(fileURLWithPath: (r.dest as NSString).expandingTildeInPath, isDirectory: true)
        }
        guard let c = SortCategory.allCases.first(where: { $0.exts.contains(ext) }) else { return nil }
        return folder.appendingPathComponent(name(c), isDirectory: true)
    }

    func undo(_ b: [(from: URL, to: URL)]? = nil) {
        let batch = b ?? lastBatch
        var n = 0
        for m in batch.reversed() where fm.fileExists(atPath: m.to.path) && !fm.fileExists(atPath: m.from.path) {
            if (try? fm.moveItem(at: m.to, to: m.from)) != nil { n += 1 }
        }
        if b == nil || batch.map(\.to) == lastBatch.map(\.to) { lastBatch = [] }
        refreshCounts()
        if n > 0 { Toast.show(T("Qaytarildi: \(n)", "Restored: \(n)", "Возвращено: \(n)"), nil, icon: "arrow.uturn.backward", color: Theme.lime, seconds: 1.4) }
    }

    /// O'rnatib bo'lingan .dmg/.pkg — Arxivlar papkasida 7 kundan ortiq tursa Savatga
    private func cleanupInstallers() {
        let dir = folder.appendingPathComponent(name(.archives), isDirectory: true)
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.addedToDirectoryDateKey], options: [.skipsHiddenFiles])
        else { return }
        for u in items where ["dmg", "pkg"].contains(u.pathExtension.lowercased()) {
            guard let d = (try? u.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate,
                  Date().timeIntervalSince(d) > 7 * 86400 else { continue }
            try? fm.trashItem(at: u, resultingItemURL: nil)
        }
    }

    func refreshCounts() {
        var c: [SortCategory: Int] = [:]
        for cat in SortCategory.allCases {
            let dir = folder.appendingPathComponent(name(cat), isDirectory: true)
            c[cat] = (try? fm.contentsOfDirectory(atPath: dir.path))?.filter { !$0.hasPrefix(".") }.count ?? 0
        }
        counts = c
    }
}

struct DownloadsSettings: View {
    @ObservedObject var s = DownloadsSorter.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(SortCategory.allCases) { c in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 5).fill(c.color).frame(width: 26, height: 22)
                    Text(s.name(c)).font(.system(size: 13))
                    Spacer()
                    Text(c.exts.sorted().prefix(5).joined(separator: " ")).font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                    Text("\(s.counts[c] ?? 0)").font(.system(size: 11)).padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                }
                .card(9)
            }
            Text(T("O'Z QOIDALARINGIZ", "YOUR RULES", "ВАШИ ПРАВИЛА")).font(.system(size: 11)).foregroundStyle(Theme.muted).padding(.top, 6)
            ForEach($s.rules) { $r in
                HStack(spacing: 8) {
                    TextField("als, logicx", text: $r.exts).textFieldStyle(.roundedBorder).frame(width: 140)
                    Image(systemName: "arrow.right").foregroundStyle(Theme.muted)
                    Text(r.dest.isEmpty ? T("Papka tanlang", "Choose folder", "Выберите папку") : (r.dest as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                    Button(T("Tanlash", "Choose", "Выбрать")) {
                        let p = NSOpenPanel()
                        p.canChooseDirectories = true
                        p.canChooseFiles = false
                        p.canCreateDirectories = true
                        NSApp.activate(ignoringOtherApps: true)
                        if p.runModal() == .OK, let u = p.url { r.dest = u.path }
                    }.buttonStyle(GhostButtonStyle())
                    Button { let id = r.id; DispatchQueue.main.async { s.rules.removeAll { $0.id == id } } } label: {
                        Image(systemName: "minus.circle")
                    }.buttonStyle(.plain).foregroundStyle(Theme.muted)
                }
            }
            Button(T("＋ Qoida qo'shish (masalan «als, logicx → T9/Loyihalar»)", "＋ Add rule (e.g. “als, logicx → T9/Projects”)",
                     "＋ Добавить правило")) {
                s.rules.append(SortRule(exts: "", dest: ""))
            }.buttonStyle(GhostButtonStyle())
            Toggle(T("O'rnatilgan .dmg/.pkg'larni 7 kundan keyin Savatga", "Move installed .dmg/.pkg to Trash after 7 days",
                     "Отправлять .dmg/.pkg в Корзину через 7 дней"), isOn: $s.cleanDMG).toggleStyle(.switch).padding(.top, 6)
            Text(T("Yuklab olinayotgan (.crdownload, .download, .part) fayllarga tegilmaydi.",
                   "Files still downloading (.crdownload, .download, .part) are never touched.",
                   "Незагруженные файлы (.crdownload, .download, .part) не трогаются."))
                .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
            HStack {
                Button(T("Hozir tartiblash", "Sort now", "Разложить сейчас")) { s.sort(manual: true) }
                    .buttonStyle(AccentButtonStyle(color: Theme.lime))
                Button(T("↶ Oxirgisini qaytarish", "↶ Undo last", "↶ Отменить")) { s.undo(nil) }
                    .buttonStyle(GhostButtonStyle()).disabled(s.lastBatch.isEmpty)
            }.padding(.top, 4)
        }
        .onAppear { s.refreshCounts() }
    }
}
