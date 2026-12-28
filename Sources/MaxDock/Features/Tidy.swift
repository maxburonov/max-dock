import SwiftUI
import AppKit

// MARK: - Tartib: Yuklanmalar va Ish stolini tartiblash
//
// Asosiy qoida: fayl DARHOL ko'chmaydi. Faqat tinch yotgan (oxirgi ochilgan/o'zgargan vaqtidan `quietMinutes`
// o'tgan) va hech bir dastur ochib turmagan fayl ko'chadi. Ishlab turgan vokal/minus joyida qoladi.

struct SortRule: Codable, Identifiable, Equatable {
    var id = UUID()
    var exts: String          // "als, logicx"
    var dest: String          // to'liq yo'l

    var extList: [String] {
        exts.lowercased().split(whereSeparator: { $0 == "," || $0 == " " || $0 == ";" })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".*")) }.filter { !$0.isEmpty }
    }
}

enum SortCategory: String, CaseIterable, Identifiable {
    case images, audio, video, docs, archives, apps
    var id: String { rawValue }

    var exts: Set<String> {
        switch self {
        case .images: return ["jpg", "jpeg", "png", "heic", "heif", "webp", "gif", "bmp", "tiff", "tif", "svg", "psd", "raw", "cr2", "nef", "arw"]
        case .audio: return ["wav", "mp3", "flac", "aiff", "aif", "m4a", "aac", "ogg", "opus", "wma", "mid", "midi", "alac"]
        case .video: return ["mp4", "mov", "mkv", "avi", "webm", "m4v", "wmv", "flv", "3gp"]
        case .docs: return ["pdf", "doc", "docx", "xls", "xlsx", "csv", "ppt", "pptx", "txt", "rtf", "pages", "numbers", "key", "md", "epub", "odt"]
        case .archives: return ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "iso"]
        case .apps: return ["dmg", "pkg"]
        }
    }

    var defaultName: String {
        switch self {
        case .images: return T("Rasmlar", "Images", "Изображения")
        case .audio: return "Audio"
        case .video: return "Video"
        case .docs: return T("Hujjatlar", "Documents", "Документы")
        case .archives: return T("Arxivlar", "Archives", "Архивы")
        case .apps: return T("Örnatuvçilar", "Installers", "Установщики")
        }
    }

    var color: Color {
        switch self {
        case .images: return Theme.green
        case .audio: return Theme.coral
        case .video: return Theme.amber
        case .docs: return Theme.blue
        case .archives: return Theme.sand
        case .apps: return Theme.rose
        }
    }
}

@MainActor
final class TidyModel: ObservableObject {
    static let shared = TidyModel()

    // Sozlamalar
    @Published var rules: [SortRule] = [] { didSet { saveRules() } }
    @Published var downloadsOn: Bool = UserDefaults.standard.object(forKey: "tidy.downloads") as? Bool ?? true {
        didSet { UserDefaults.standard.set(downloadsOn, forKey: "tidy.downloads"); restartWatch() }
    }
    @Published var desktopOn: Bool = UserDefaults.standard.bool(forKey: "tidy.desktop") {
        didSet { UserDefaults.standard.set(desktopOn, forKey: "tidy.desktop") }
    }
    /// Fayl necha daqiqa tinch yotsa ko'chadi
    @Published var quietMinutes: Int = UserDefaults.standard.object(forKey: "tidy.quiet") as? Int ?? 30 {
        didSet { UserDefaults.standard.set(quietMinutes, forKey: "tidy.quiet") }
    }
    /// Ish stolidagi fayl necha daqiqa tegilmasa ko'chadi
    @Published var desktopMinutes: Int = UserDefaults.standard.object(forKey: "tidy.desktopMinutes") as? Int ?? 60 {
        didSet { UserDefaults.standard.set(desktopMinutes, forKey: "tidy.desktopMinutes") }
    }
    /// true — Ish stoli/Arxiv/YYYY-MM; false — Ish stoli/Rasmlar, Audio… (tur bo'yicha)
    @Published var desktopMonthly: Bool = UserDefaults.standard.bool(forKey: "tidy.desktopMonthly") {
        didSet { UserDefaults.standard.set(desktopMonthly, forKey: "tidy.desktopMonthly") }
    }
    /// Faqat qo'lda ("Hozir tartiblash") — avtomatik emas
    @Published var manualOnly: Bool = UserDefaults.standard.bool(forKey: "tidy.manualOnly") {
        didSet { UserDefaults.standard.set(manualOnly, forKey: "tidy.manualOnly") }
    }
    /// Tegilmaydigan kengaytmalar: "wav, als, rpp"
    @Published var skipExts: String = UserDefaults.standard.string(forKey: "tidy.skipExts") ?? "" {
        didSet { UserDefaults.standard.set(skipExts, forKey: "tidy.skipExts") }
    }
    @Published var cleanDMG: Bool = UserDefaults.standard.bool(forKey: "tidy.cleanDMG") {
        didSet { UserDefaults.standard.set(cleanDMG, forKey: "tidy.cleanDMG") }
    }

    @Published var counts: [SortCategory: Int] = [:]
    @Published var lastBatch: [(from: URL, to: URL)] = []
    @Published var pendingCount = 0      // tartiblanishini kutayotgan fayllar

    private var source: DispatchSourceFileSystemObject?
    private var fd: Int32 = -1
    private var timer: Timer?
    private var moving = false
    private var running = false
    private let fm = FileManager.default

    var downloads: URL { Paths.home.appendingPathComponent("Downloads", isDirectory: true) }
    var desktop: URL { Paths.home.appendingPathComponent("Desktop", isDirectory: true) }
    var archive: URL { desktop.appendingPathComponent(T("Arxiv", "Archive", "Архив"), isDirectory: true) }
    private var rulesURL: URL { Paths.support.appendingPathComponent("tidy-rules.json") }

    private init() {
        if let d = try? Data(contentsOf: rulesURL), let r = try? JSONDecoder().decode([SortRule].self, from: d) { rules = r }
        // Eski versiyadan qoidalar
        else if let d = try? Data(contentsOf: Paths.support.appendingPathComponent("download-rules.json")),
                let r = try? JSONDecoder().decode([SortRule].self, from: d) { rules = r }
    }

    private func saveRules() {
        if let d = try? JSONEncoder().encode(rules) { try? d.write(to: rulesURL, options: .atomic) }
    }

    func name(_ c: SortCategory) -> String {
        let key = "dl.name.\(c.rawValue)"
        if let n = UserDefaults.standard.string(forKey: key) { return n }
        UserDefaults.standard.set(c.defaultName, forKey: key)
        return c.defaultName
    }

    // MARK: modul

    func start() {
        guard !running else { return }
        running = true
        _ = since
        restartWatch()
        // Har 5 daqiqada tekshiruv — "tinch yotish" vaqti o'tgan fayllar shu yerda ko'chadi
        let t = Timer(timeInterval: 300, repeats: true) { _ in Task { @MainActor in TidyModel.shared.tick() } }
        t.tolerance = 60
        RunLoop.main.add(t, forMode: .common)
        timer = t
        refreshCounts()
        Task { @MainActor in self.tick() }
    }

    func stop() {
        running = false
        source?.cancel(); source = nil; fd = -1
        timer?.invalidate(); timer = nil
    }

    private func restartWatch() {
        source?.cancel(); source = nil
        guard running, downloadsOn else { return }
        fd = open(downloads.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: .main)
        // Papka o'zgardi — faqat kutayotganlar sonini yangilaymiz, ko'chirmaymiz
        // Katta fayl yuklanayotganda sekundiga o'nlab hodisa keladi — papkani har safar qayta o'qimaymiz
        s.setEventHandler { Task { @MainActor in TidyModel.shared.refreshPendingSoon() } }
        let f = fd
        s.setCancelHandler { close(f) }
        s.resume()
        source = s
    }

    private func tick() {
        refreshPending()
        guard !manualOnly else { return }
        run(manual: false)
    }

    // MARK: tahlil

    private static let partial: Set<String> = ["crdownload", "download", "part", "partial", "opdownload", "tmp", "td", "!ut", "aria2", "filepart", "ytdl"]

    private var skipList: Set<String> {
        Set(skipExts.lowercased().split(whereSeparator: { $0 == "," || $0 == " " || $0 == ";" })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".*")) }.filter { !$0.isEmpty })
    }

    /// Yuklanmalar: ko'chirishga nomzodlar (manual — tinch vaqt 2 daqiqa, aks holda quietMinutes)
    /// Modul yoqilgan vaqt — undan oldin qo'shilgan fayllarga avtomatik tegilmaydi (faqat «Hozir tartiblash»)
    private var since: Date {
        if let t = UserDefaults.standard.object(forKey: "tidy.since") as? Double { return Date(timeIntervalSince1970: t) }
        let now = Date()
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: "tidy.since")
        return now
    }

    private func downloadCandidates(manual: Bool) -> [(URL, URL)] {
        let catFolders = Set(SortCategory.allCases.map { name($0) })
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey, .contentAccessDateKey, .fileSizeKey, .addedToDirectoryDateKey]
        guard let items = try? fm.contentsOfDirectory(at: downloads, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return [] }
        let quiet: TimeInterval = manual ? 120 : Double(max(1, quietMinutes)) * 60
        let skip = skipList
        var plan: [(URL, URL)] = []
        for u in items {
            if catFolders.contains(u.lastPathComponent) { continue }
            guard let v = try? u.resourceValues(forKeys: keys), v.isRegularFile == true, (v.fileSize ?? 0) > 0 else { continue }
            let ext = u.pathExtension.lowercased()
            if ext.isEmpty || TidyModel.partial.contains(ext) || skip.contains(ext) { continue }
            let stem = u.deletingPathExtension().path
            if TidyModel.partial.contains(where: { fm.fileExists(atPath: u.path + "." + $0) || fm.fileExists(atPath: stem + "." + $0) }) { continue }
            let ln = u.lastPathComponent.lowercased()
            if ln.range(of: #"\.f\d+\.[a-z0-9]+$"#, options: .regularExpression) != nil || ln.contains(".temp.") || ln.contains(".part-") { continue }
            // Tinch yotish: o'zgargan, ochilgan yoki qo'shilgan vaqtdan eng yangisi
            let last = [v.contentModificationDate, v.contentAccessDate, v.addedToDirectoryDate].compactMap { $0 }.max() ?? Date()
            if Date().timeIntervalSince(last) < quiet { continue }
            if !manual, let added = v.addedToDirectoryDate, added < since { continue }
            guard let destDir = destination(for: ext) else { continue }
            if destDir.standardizedFileURL.path == downloads.standardizedFileURL.path { continue }
            if destDir.path.hasPrefix("/Volumes/") {
                let vol = "/Volumes/" + (destDir.path.dropFirst(9).split(separator: "/").first ?? "")
                guard fm.fileExists(atPath: vol) else { continue }
            }
            plan.append((u, destDir))
        }
        return plan
    }

    /// Ish stoli: `desktopMinutes` tegilmagan fayllar → tur bo'yicha papka yoki Arxiv/YYYY-MM
    private func desktopCandidates(manual: Bool) -> [(URL, URL)] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isAliasFileKey, .contentModificationDateKey, .contentAccessDateKey, .addedToDirectoryDateKey]
        guard let items = try? fm.contentsOfDirectory(at: desktop, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return [] }
        let age: TimeInterval = manual ? 120 : Double(max(1, desktopMinutes)) * 60
        let skip = skipList
        let df = DateFormatter(); df.dateFormat = "yyyy-MM"
        var plan: [(URL, URL)] = []
        for u in items {
            guard let v = try? u.resourceValues(forKeys: keys), v.isRegularFile == true, v.isAliasFile != true else { continue }
            let ext = u.pathExtension.lowercased()
            if skip.contains(ext) || TidyModel.partial.contains(ext) { continue }
            let last = [v.contentModificationDate, v.contentAccessDate, v.addedToDirectoryDate].compactMap { $0 }.max() ?? Date()
            if Date().timeIntervalSince(last) < age { continue }
            if !manual, let added = v.addedToDirectoryDate, added < since { continue }
            if desktopMonthly {
                plan.append((u, archive.appendingPathComponent(df.string(from: last), isDirectory: true)))
            } else if let c = SortCategory.allCases.first(where: { $0.exts.contains(ext) }) {
                plan.append((u, desktop.appendingPathComponent(name(c), isDirectory: true)))
            } else {
                plan.append((u, desktop.appendingPathComponent(T("Boşqa", "Other", "Прочее"), isDirectory: true)))
            }
        }
        return plan
    }

    private var pendingWork: DispatchWorkItem?
    private func refreshPendingSoon() {
        pendingWork?.cancel()
        let w = DispatchWorkItem { Task { @MainActor in TidyModel.shared.refreshPending() } }
        pendingWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: w)
    }

    func refreshPending() {
        var n = 0
        if downloadsOn { n += downloadCandidates(manual: true).count }
        if desktopOn { n += desktopCandidates(manual: true).count }
        pendingCount = n
    }

    /// Ochiq fayllar: biror dastur ishlatib turganlar (lsof — faqat nomzodlar uchun, tez)
    nonisolated private static func openFiles(_ urls: [URL]) -> Set<String> {
        guard !urls.isEmpty else { return [] }
        let r = Shell.run("/usr/sbin/lsof", ["-Fn", "--"] + urls.map(\.path))
        var out = Set<String>()
        for line in r.out.split(separator: "\n") where line.hasPrefix("n") { out.insert(String(line.dropFirst())) }
        return out
    }

    // MARK: ko'chirish

    /// manual=true — "Hozir tartiblash"
    func run(manual: Bool) {
        guard !moving else { return }
        var plan: [(URL, URL)] = []
        if downloadsOn { plan += downloadCandidates(manual: manual) }
        if desktopOn { plan += desktopCandidates(manual: manual) }
        if cleanDMG { cleanupInstallers() }
        guard !plan.isEmpty else {
            refreshCounts()
            if manual { Toast.show(T("Hammasi joyida", "Already tidy", "Всё уже на местах"), nil, icon: "checkmark", color: Theme.green, seconds: 1.4) }
            return
        }
        moving = true
        Task.detached(priority: .utility) {
            let open = TidyModel.openFiles(plan.map(\.0))
            let fm = FileManager()
            var moved: [(URL, URL)] = []
            for (u, destDir) in plan where !open.contains(u.path) {
                do {
                    try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
                    let to = Paths.unique(destDir.appendingPathComponent(u.lastPathComponent))
                    try fm.moveItem(at: u, to: to)
                    moved.append((u, to))
                } catch { continue }
            }
            let result = moved
            await MainActor.run { TidyModel.shared.finished(result, manual: manual) }
        }
    }

    private func finished(_ moved: [(URL, URL)], manual: Bool) {
        moving = false
        refreshCounts()
        refreshPending()
        guard !moved.isEmpty else {
            if manual { Toast.show(T("Fayllar hozir işlatilmoqda", "Files are in use right now", "Файлы сейчас используются"), nil, icon: "clock", color: Theme.amber, seconds: 1.6) }
            return
        }
        let batch = moved.map { (from: $0.0, to: $0.1) }
        lastBatch = batch
        let first = moved[0]
        let title = moved.count == 1
            ? "\(first.1.lastPathComponent) → \(first.1.deletingLastPathComponent().lastPathComponent)"
            : T("\(moved.count) ta fayl tartiblandi", "\(moved.count) files tidied", "Разложено файлов: \(moved.count)")
        Toast.show(title, nil, icon: "tray.full.fill", color: Theme.green,
                   actions: [
                       ToastAction(title: T("Körsatiş", "Show", "Показать")) { RevealInFinder.show(moved.map { $0.1 }) },
                       ToastAction(title: T("Qaytariş", "Undo", "Отменить")) { TidyModel.shared.undo(batch) },
                   ])
    }

    func destination(for ext: String) -> URL? {
        if let r = rules.first(where: { $0.extList.contains(ext) }), !r.dest.isEmpty {
            return URL(fileURLWithPath: (r.dest as NSString).expandingTildeInPath, isDirectory: true)
        }
        guard let c = SortCategory.allCases.first(where: { $0.exts.contains(ext) }) else { return nil }
        return downloads.appendingPathComponent(name(c), isDirectory: true)
    }

    func undo(_ b: [(from: URL, to: URL)]? = nil) {
        let batch = b ?? lastBatch
        var n = 0
        for m in batch.reversed() where fm.fileExists(atPath: m.to.path) && !fm.fileExists(atPath: m.from.path) {
            if (try? fm.moveItem(at: m.to, to: m.from)) != nil { n += 1 }
        }
        if b == nil || batch.map(\.to) == lastBatch.map(\.to) { lastBatch = [] }
        refreshCounts()
        if n > 0 { Toast.show(T("Qaytarildi: \(n)", "Restored: \(n)", "Возвращено: \(n)"), nil, icon: "arrow.uturn.backward", color: Theme.green, seconds: 1.4) }
    }

    private func cleanupInstallers() {
        let dir = downloads.appendingPathComponent(name(.apps), isDirectory: true)
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.addedToDirectoryDateKey], options: [.skipsHiddenFiles]) else { return }
        for u in items where ["dmg", "pkg"].contains(u.pathExtension.lowercased()) {
            guard let d = (try? u.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate,
                  Date().timeIntervalSince(d) > 7 * 86400 else { continue }
            try? fm.trashItem(at: u, resultingItemURL: nil)
        }
    }

    func refreshCounts() {
        var c: [SortCategory: Int] = [:]
        for cat in SortCategory.allCases {
            let dir = downloads.appendingPathComponent(name(cat), isDirectory: true)
            c[cat] = (try? fm.contentsOfDirectory(atPath: dir.path))?.filter { !$0.hasPrefix(".") }.count ?? 0
        }
        counts = c
    }
}

// MARK: - Sozlamalar

struct TidySettings: View {
    @ObservedObject var s = TidyModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup {
                SettingRow(title: T("Yuklanmalar papkasi", "Downloads folder", "Папка «Загрузки»"),
                           sub: T("Rasm, audio, video, hujjat, arxiv — öz papkasiga", "Images, audio, video, documents, archives into their folders",
                                  "Картинки, аудио, видео, документы, архивы — по папкам")) {
                    Toggle("", isOn: $s.downloadsOn).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
                SettingRow(title: T("Fayl tinç yotgan vaqt", "Wait until the file is idle for", "Ждать, пока файл не используется"),
                           sub: T("Oxirgi oçilgan yoki özgargan vaqtdan şunça ötsa — köçadi. Dasturda oçiq fayl heç qaçon köçmaydi.",
                                  "Moves only after this long since it was last opened or changed. A file open in an app is never moved.",
                                  "Переносится только спустя это время после открытия/изменения. Открытый в программе файл не трогается.")) {
                    Picker("", selection: $s.quietMinutes) {
                        Text(T("10 daq", "10 min", "10 мин")).tag(10)
                        Text(T("30 daq", "30 min", "30 мин")).tag(30)
                        Text(T("1 soat", "1 h", "1 ч")).tag(60)
                        Text(T("3 soat", "3 h", "3 ч")).tag(180)
                        Text(T("1 kun", "1 day", "1 день")).tag(1440)
                    }.labelsHidden().frame(width: 110)
                }
                SettingRow(title: T("Iş stoli", "Desktop", "Рабочий стол"),
                           sub: T("Tegilmagan fayllar Iş stoli/Rasmlar, Audio, Hujjatlar… papkasiga. Papka va aliaslarga tegilmaydi.",
                                  "Untouched files go to Desktop/Images, Audio, Documents… Folders and aliases stay.",
                                  "Нетронутые файлы уходят в Рабочий стол/Картинки, Аудио, Документы… Папки и псевдонимы остаются.")) {
                    Toggle("", isOn: $s.desktopOn).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
                SettingRow(title: T("Iş stolida tinç yotgan vaqt", "Desktop idle time", "Время простоя на Рабочем столе")) {
                    Picker("", selection: $s.desktopMinutes) {
                        Text(T("30 daq", "30 min", "30 мин")).tag(30)
                        Text(T("1 soat", "1 h", "1 ч")).tag(60)
                        Text(T("3 soat", "3 h", "3 ч")).tag(180)
                        Text(T("1 kun", "1 day", "1 день")).tag(1440)
                        Text(T("3 kun", "3 days", "3 дня")).tag(4320)
                    }.labelsHidden().frame(width: 110)
                }
                SettingRow(title: T("Oylik arxiv rejimi", "Monthly archive mode", "Режим месячного архива"),
                           sub: T("Tur böyiça emas — Iş stoli/Arxiv/2026-12 ga", "Instead of by type — Desktop/Archive/2026-12",
                                  "Не по типу, а в Рабочий стол/Архив/2026-12")) {
                    Toggle("", isOn: $s.desktopMonthly).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
                SettingRow(title: T("Faqat qölda", "Manual only", "Только вручную"),
                           sub: T("Avtomatik köçirmaydi — menyudagi «Hozir tartiblaş» bilan", "Never moves on its own — only via “Tidy now” in the menu",
                                  "Не переносит сам — только через «Разложить сейчас» в меню"), last: true) {
                    Toggle("", isOn: $s.manualOnly).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
            }

            SectionTitle(text: T("TEGILMAYDIGAN KENGAYTMALAR", "NEVER TOUCH THESE EXTENSIONS", "НЕ ТРОГАТЬ РАСШИРЕНИЯ"))
            SettingsGroup {
                SettingRow(title: T("Masalan: wav, als, rpp, logicx", "e.g. wav, als, rpp, logicx", "Напр.: wav, als, rpp, logicx"), last: true) {
                    TextField("", text: $s.skipExts).textFieldStyle(.roundedBorder).frame(width: 240)
                }
            }

            SectionTitle(text: T("PAPKALAR", "FOLDERS", "ПАПКИ"))
            VStack(spacing: 6) {
                ForEach(SortCategory.allCases) { c in
                    HStack(spacing: 10) {
                        Badge(icon: "folder.fill", color: c.color, size: 24)
                        Text(s.name(c)).font(.system(size: 13))
                        Spacer()
                        Text(c.exts.sorted().prefix(5).joined(separator: " ")).font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                        Text("\(s.counts[c] ?? 0)").font(.system(size: 11)).padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Capsule().fill(Theme.cardHi))
                    }.card(9)
                }
            }

            SectionTitle(text: T("ÖZ QOIDALARINGIZ", "YOUR RULES", "ВАШИ ПРАВИЛА"))
            VStack(spacing: 6) {
                ForEach($s.rules) { $r in
                    HStack(spacing: 8) {
                        TextField("als, logicx", text: $r.exts).textFieldStyle(.roundedBorder).frame(width: 140)
                        Image(systemName: "arrow.right").foregroundStyle(Theme.muted)
                        Text(r.dest.isEmpty ? T("Papka tanlang", "Choose folder", "Выберите папку") : (r.dest as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                        Button(T("Tanlaş", "Choose", "Выбрать")) {
                            let p = NSOpenPanel()
                            p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
                            NSApp.activate(ignoringOtherApps: true)
                            if p.runModal() == .OK, let u = p.url { r.dest = u.path }
                        }.buttonStyle(GhostButtonStyle())
                        Button { let id = r.id; DispatchQueue.main.async { s.rules.removeAll { $0.id == id } } } label: {
                            Image(systemName: "minus.circle")
                        }.buttonStyle(.plain).foregroundStyle(Theme.muted)
                    }
                }
                HStack {
                    Button(T("＋ Qoida (masalan «als, logicx → T9/Loyihalar»)", "＋ Rule (e.g. “als, logicx → T9/Projects”)", "＋ Правило")) {
                        s.rules.append(SortRule(exts: "", dest: ""))
                    }.buttonStyle(GhostButtonStyle())
                    Spacer()
                }
            }

            SettingsGroup {
                SettingRow(title: T("Örnatilgan .dmg/.pkg 7 kundan keyin Savatçaga", "Installed .dmg/.pkg to Trash after 7 days",
                                    ".dmg/.pkg в Корзину через 7 дней"), last: true) {
                    Toggle("", isOn: $s.cleanDMG).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
            }

            HStack {
                Button(T("Hozir tartiblaş", "Tidy now", "Разложить сейчас")) { s.run(manual: true) }.buttonStyle(AccentButtonStyle())
                Button(T("↶ Oxirgisini qaytariş", "↶ Undo last", "↶ Отменить")) { s.undo(nil) }
                    .buttonStyle(GhostButtonStyle()).disabled(s.lastBatch.isEmpty)
                Spacer()
                if s.pendingCount > 0 {
                    Text(T("Kutmoqda: \(s.pendingCount)", "Waiting: \(s.pendingCount)", "Ожидают: \(s.pendingCount)"))
                        .font(.system(size: 12)).foregroundStyle(Theme.muted)
                }
            }
        }
        .onAppear { s.refreshCounts(); s.refreshPending() }
    }
}
