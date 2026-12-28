import AppKit
import Combine

// MARK: - Disk turi

enum FSInfo {
    /// "apfs", "hfs", "msdos" (FAT32), "exfat", "ntfs", "smbfs", "macfuse"...
    static func type(_ u: URL) -> String {
        var s = statfs()
        var p = u
        while !FileManager.default.fileExists(atPath: p.path) && p.path != "/" { p.deleteLastPathComponent() }
        guard statfs(p.path, &s) == 0 else { return "" }
        return withUnsafePointer(to: &s.f_fstypename) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { String(cString: $0) }
        }
    }
    static func isWindowsFS(_ t: String) -> Bool { ["msdos", "exfat", "ntfs", "smbfs", "macfuse", "osxfuse", "ufsd_ntfs", "fusefs"].contains(t) || t.contains("ntfs") }
    static let fat32Limit: Int64 = 4 * 1024 * 1024 * 1024 - 1

    /// Ikki yo'l aynan bitta fayl yoki papkani ko'rsatadimi (symlink, firmlink, harf kattaligi farqi orqali ham)
    static func sameItem(_ a: URL, _ b: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.fileResourceIdentifierKey, .volumeIdentifierKey]
        // Yangi URL — keshlangan resurs qiymatlari aralashmasin
        guard let va = try? URL(fileURLWithPath: a.path).resourceValues(forKeys: keys),
              let vb = try? URL(fileURLWithPath: b.path).resourceValues(forKeys: keys),
              let ia = va.fileResourceIdentifier, let ib = vb.fileResourceIdentifier,
              let wa = va.volumeIdentifier, let wb = vb.volumeIdentifier else { return false }
        return ia.isEqual(ib) && wa.isEqual(wb)
    }

    /// Ikki papka yo'li bitta papkami
    static func sameFolder(_ a: URL, _ b: URL) -> Bool {
        a.standardizedFileURL == b.standardizedFileURL || sameItem(a, b)
    }

    /// Windows qabul qilmaydigan nomlarni tuzatish
    static func windowsSafe(_ name: String) -> String {
        var n = String(name.map { "\\/:*?\"<>|".contains($0) ? "_" : $0 })
        while n.hasSuffix(".") || n.hasSuffix(" ") { n.removeLast() }
        let base = (n as NSString).deletingPathExtension.uppercased()
        var reserved: Set<String> = ["CON", "PRN", "AUX", "NUL"]
        for i in 1...9 { reserved.insert("COM\(i)"); reserved.insert("LPT\(i)") }
        if reserved.contains(base) { n = "_" + n }
        return n.isEmpty ? "_" : n
    }
}

// MARK: - Qaytarish (undo)

struct UndoInfo {
    var moved: [(from: URL, to: URL)] = []
    var created: [URL] = []
    var trashed: [(orig: URL, trash: URL)] = []
    var isEmpty: Bool { moved.isEmpty && created.isEmpty && trashed.isEmpty }
    mutating func merge(_ o: UndoInfo) { moved += o.moved; created += o.created; trashed += o.trashed }
}

struct HistoryEntry: Identifiable {
    let id = UUID()
    let title: String
    let date = Date()
    let undo: UndoInfo
    var undone = false
}

struct OpError: Identifiable {
    let id = UUID()
    let url: URL
    let reason: String
    var fat32 = false
}

// MARK: - To'qnashuv tanlovi

enum ConflictChoice: String, CaseIterable { case merge, keepNewer, replace, keepBoth, skip }

struct ConflictPlan {
    var folders: ConflictChoice = .merge
    var files: ConflictChoice = .keepNewer
}

// MARK: - Ish (nusxalash / ko'chirish)

final class JobControl {
    private let lock = NSLock()
    private var _paused = false, _cancelled = false
    var paused: Bool { get { lock.lock(); defer { lock.unlock() }; return _paused } set { lock.lock(); _paused = newValue; lock.unlock() } }
    var cancelled: Bool { get { lock.lock(); defer { lock.unlock() }; return _cancelled } set { lock.lock(); _cancelled = newValue; lock.unlock() } }
}

@MainActor
final class FileJob: ObservableObject, Identifiable {
    enum State { case waiting, running, done, cancelled }
    let id = UUID()
    let move: Bool
    let sources: [URL]
    let dest: URL
    let plan: ConflictPlan
    let control = JobControl()
    lazy var icon: NSImage = NSWorkspace.shared.icon(forFile: sources.first?.path ?? "/")
    @Published var state: State = .waiting
    @Published var progress: Double = 0
    @Published var detail = ""
    @Published var errors: [OpError] = []
    @Published var paused = false { didSet { control.paused = paused } }
    var identicalSkipped = 0
    var renamedForWindows = 0
    var done = 0

    init(move: Bool, sources: [URL], dest: URL, plan: ConflictPlan) {
        self.move = move; self.sources = sources; self.dest = dest; self.plan = plan
    }

    var doneTitle: String {
        let n = sources.count == 1 ? "“\(sources[0].lastPathComponent)”" : ItemsText(sources.count)
        let d = "“\(DisplayNames.name(dest.path))”"
        return move ? T("\(n) → \(d) ga köçirildi", "Moved \(n) to \(d)", "\(n) перемещено в \(d)")
                    : T("\(n) → \(d) ga nusxalandi", "Copied \(n) to \(d)", "\(n) скопировано в \(d)")
    }

    var title: String {
        let n = sources.count == 1 ? "“\(sources[0].lastPathComponent)”" : ItemsText(sources.count)
        let d = "“\(DisplayNames.name(dest.path))”"
        return move ? T("\(n) → \(d) ga köçirilmoqda", "Moving \(n) to \(d)", "Перемещение \(n) в \(d)")
                    : T("\(n) → \(d) ga nusxalanmoqda", "Copying \(n) to \(d)", "Копирование \(n) в \(d)")
    }
}

@MainActor
final class FileOps: ObservableObject {
    static let shared = FileOps()
    @Published var jobs: [FileJob] = []
    @Published var history: [HistoryEntry] = []
    /// Navbatdagi yoki ishlayotgan ishlar soni — indikator shundan olinadi
    @Published private(set) var activeCount = 0
    private let queue = DispatchQueue(label: "maxfinder.ops", qos: .userInitiated)
    private let undoQueue = DispatchQueue(label: "maxfinder.undo", qos: .userInitiated)
    private var running = false

    private func recount() {
        let n = jobs.filter { $0.state == .running || $0.state == .waiting }.count
        if n != activeCount { activeCount = n }
    }

    /// Tugagan ishlarni biroz vaqtdan keyin ro'yxatdan olib tashlaydi
    private func scheduleCleanup() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self else { return }
            self.jobs.removeAll { $0.state == .done || $0.state == .cancelled }
            self.recount()
        }
    }

    func cancel(_ job: FileJob) {
        job.control.cancelled = true
        job.paused = false
        if job.state == .waiting { job.state = .cancelled; scheduleCleanup() }
        recount()
    }

    // MARK: Nusxalash / ko'chirish

    /// Yuqori darajadagi to'qnashuvlarni so'rab, keyin navbatga qo'yadi
    /// `started` — ish haqiqatan navbatga qo'yilganda chaqiriladi (bekor qilinsa yoki ko'chiradigan narsa bo'lmasa — yo'q)
    func transfer(_ srcs: [URL], to dest: URL, move: Bool, window: NSWindow?, started: (() -> Void)? = nil) {
        func canon(_ u: URL) -> String { u.resolvingSymlinksInPath().standardizedFileURL.path.lowercased() }
        let destC = canon(dest)
        var list = srcs.filter { let s = canon($0); return s != destC && !destC.hasPrefix(s + "/") }
        if move { list = list.filter { !FSInfo.sameFolder($0.deletingLastPathComponent(), dest) } }
        guard !list.isEmpty else { return }
        let srcs = list
        let enqueue: (ConflictPlan) -> Void = { plan in
            let job = FileJob(move: move, sources: srcs, dest: dest, plan: plan)
            self.jobs.append(job)
            self.recount()
            JobsWindow.showIfBusy()
            self.pump()
            started?()
        }
        // To'qnashuvlarni fonda tekshiramiz (sekin diskda oyna qotmasin)
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            // Bir joyga nusxa — "nom 2"
            let sameFolder = srcs.filter { FSInfo.sameFolder($0.deletingLastPathComponent(), dest) }
            // Ishchi Windows disklarida nomni tuzatadi — to'qnashuvni ham o'sha nom bilan tekshiramiz
            let winFS = FSInfo.isWindowsFS(FSInfo.type(dest))
            let conflicts = srcs.filter {
                let n = winFS ? FSInfo.windowsSafe($0.lastPathComponent) : $0.lastPathComponent
                return !sameFolder.contains($0) && fm.fileExists(atPath: dest.appendingPathComponent(n).path)
            }
            DispatchQueue.main.async {
                if conflicts.isEmpty { enqueue(ConflictPlan()); return }
                ConflictSheet.ask(conflicts: conflicts, dest: dest, window: window) { plan in
                    if let plan { enqueue(plan) }
                }
            }
        }
    }

    private func pump() {
        guard !running, let job = jobs.first(where: { $0.state == .waiting }) else { return }
        running = true
        job.state = .running
        let srcs = job.sources, dest = job.dest, move = job.move, plan = job.plan, ctl = job.control
        queue.async {
            let w = Worker(dest: dest, move: move, plan: plan, ctl: ctl)
            w.onProgress = { p, d in DispatchQueue.main.async { job.progress = p; job.detail = d } }
            w.run(srcs)
            DispatchQueue.main.async {
                job.errors = w.errors
                job.identicalSkipped = w.identical
                job.renamedForWindows = w.renamed
                job.done = w.doneCount
                job.paused = false
                job.state = ctl.cancelled ? .cancelled : .done
                job.progress = 1
                // Avval holatni to'liq yangilaymiz, keyin oynalar/toastlar
                self.running = false
                self.recount()
                self.scheduleCleanup()
                FolderSizes.shared.invalidate(dest)
                for s in srcs { FolderSizes.shared.invalidate(s.deletingLastPathComponent()) }
                if !w.undo.isEmpty { self.record(job.doneTitle, w.undo) }
                self.pump()
                if !w.errors.isEmpty || w.renamed > 0 { ReportWindow.show(job) }
                else if w.identical > 0 { Toast.show(T("Tayyor", "Done", "Готово"), T("\(w.identical) ta bir xil fayl ötkazib yuborildi", "\(w.identical) identical files skipped", "\(w.identical) одинаковых файлов пропущено"), icon: "checkmark", color: Theme.green) }
            }
        }
    }

    // MARK: Oddiy amallar (darhol, tarixga yoziladi)

    func record(_ title: String, _ u: UndoInfo) {
        history.insert(HistoryEntry(title: title, undo: u), at: 0)
        if history.count > 100 { history.removeLast() }
    }

    func trash(_ urls: [URL]) {
        var u = UndoInfo()
        var failed: [URL] = []
        var denied: [(URL, String)] = []
        for url in urls {
            var res: NSURL?
            do { try FileManager.default.trashItem(at: url, resultingItemURL: &res); if let r = res as URL? { u.trashed.append((url, r)) } }
            catch {
                // Allaqachon yo'q — xato emas
                guard (try? url.checkResourceIsReachable()) == true else { continue }
                let code = (error as NSError).code
                if code == NSFileWriteNoPermissionError || code == NSFileReadNoPermissionError || code == NSFileWriteVolumeReadOnlyError {
                    denied.append((url, Worker.reason(error)))
                } else { failed.append(url) }
            }
        }
        if !u.isEmpty {
            record(urls.count == 1 ? T("“\(urls[0].lastPathComponent)” Savatçaga", "Moved “\(urls[0].lastPathComponent)” to Trash", "«\(urls[0].lastPathComponent)» в Корзину")
                                   : T("\(u.trashed.count) ta element Savatçaga", "Moved \(u.trashed.count) items to Trash", "\(u.trashed.count) объектов в Корзину"), u)
        }
        if !failed.isEmpty {
            // Savatchasi yo'q disk (tarmoq) — darhol o'chirishni so'raymiz
            let a = NSAlert()
            a.messageText = T("Bu diskda Savatça yöq", "This drive has no Trash", "На этом диске нет Корзины")
            a.informativeText = T("\(failed.count) ta element darhol öçirilsinmi? Buni qaytarib bölmaydi.", "Delete \(failed.count) items immediately? This can’t be undone.", "Удалить \(failed.count) объектов сразу? Это нельзя отменить.")
            a.addButton(withTitle: T("Öçiriş", "Delete", "Удалить")); a.addButton(withTitle: T("Bekor", "Cancel", "Отмена"))
            a.buttons.first?.hasDestructiveAction = true
            if a.runModal() == .alertFirstButtonReturn {
                for f in failed {
                    do { try FileManager.default.removeItem(at: f) } catch { denied.append((f, Worker.reason(error))) }
                }
            }
        }
        if let first = denied.first {
            // Ruxsat yo'q / qulflangan — "darhol o'chirish" taklif qilinmaydi, haqiqiy sabab ko'rsatiladi
            let a = NSAlert()
            a.alertStyle = .warning
            a.messageText = T("Öçirib bölmadi: \(denied.count)", "Couldn’t delete: \(denied.count)", "Не удалось удалить: \(denied.count)")
            a.informativeText = "“\(first.0.lastPathComponent)” — \(first.1)"
            a.addButton(withTitle: "OK")
            a.runModal()
        }
    }

    @discardableResult
    func rename(_ pairs: [(URL, URL)], title: String? = nil) -> [String] {
        var u = UndoInfo(); var errs: [String] = []
        for (a, b) in pairs where a != b {
            do {
                if a.path.lowercased() == b.path.lowercased() {
                    // Faqat harf kattaligi o'zgargan — vaqtinchalik nom orqali.
                    // Harfni farqlaydigan diskda bunday nomli BOSHQA fayl bo'lishi mumkin.
                    if FileManager.default.fileExists(atPath: b.path), !FSInfo.sameItem(a, b) { throw CocoaError(.fileWriteFileExists) }
                    let tmp = a.deletingLastPathComponent().appendingPathComponent(".mf-\(UUID().uuidString)")
                    try FileManager.default.moveItem(at: a, to: tmp)
                    do { try FileManager.default.moveItem(at: tmp, to: b) }
                    catch { try? FileManager.default.moveItem(at: tmp, to: a); throw error }
                } else { try FileManager.default.moveItem(at: a, to: b) }
                u.moved.append((a, b))
            } catch { errs.append("\(a.lastPathComponent): \(error.localizedDescription)") }
        }
        if !u.isEmpty { record(title ?? T("Nomi özgartirildi: \(u.moved.count)", "Renamed \(u.moved.count) items", "Переименовано: \(u.moved.count)"), u) }
        return errs
    }

    func created(_ urls: [URL], title: String) {
        var u = UndoInfo(); u.created = urls
        record(title, u)
    }

    func undo(_ id: UUID) {
        guard let i = history.firstIndex(where: { $0.id == id }), !history[i].undone else { return }
        let u = history[i].undo
        history[i].undone = true
        undoQueue.async {
            let fm = FileManager.default
            var failedN = 0
            for m in u.moved.reversed() { do { try fm.moveItem(at: m.to, to: m.from) } catch { failedN += 1 } }
            for c in u.created { do { try fm.trashItem(at: c, resultingItemURL: nil) } catch { failedN += 1 } }
            for t in u.trashed.reversed() { do { try fm.moveItem(at: t.trash, to: t.orig) } catch { failedN += 1 } }
            let bad = failedN
            DispatchQueue.main.async {
                let title = self.history.first { $0.id == id }?.title
                if bad > 0 {
                    Toast.show(T("Töliq qaytarib bölmadi", "Couldn’t fully undo", "Не удалось отменить полностью"),
                               T("\(bad) ta elementni joyiga qaytarib bölmadi", "\(bad) item(s) couldn’t be restored", "Не восстановлено объектов: \(bad)"),
                               icon: "exclamationmark.triangle.fill", color: Theme.amber)
                } else {
                    Toast.show(T("Qaytarildi", "Undone", "Отменено"), title, icon: "arrow.uturn.backward", color: Theme.blue)
                }
            }
        }
    }

    func undoLast() {
        if let h = history.first(where: { !$0.undone }) { undo(h.id) } else { NSSound.beep() }
    }

    nonisolated static func uniqueURL(_ u: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: u.path) else { return u }
        let dir = u.deletingLastPathComponent(), ext = u.pathExtension
        let base = u.deletingPathExtension().lastPathComponent
        var i = 2
        while true {
            let c = dir.appendingPathComponent(ext.isEmpty ? "\(base) \(i)" : "\(base) \(i).\(ext)")
            if !fm.fileExists(atPath: c.path) { return c }
            i += 1
        }
    }
}

// MARK: - Fon ishchisi (xatoda to'xtamaydi)

private final class Worker {
    let dest: URL, move: Bool, plan: ConflictPlan, ctl: JobControl
    let fm = FileManager.default
    let destFS: String
    var errors: [OpError] = []
    var undo = UndoInfo()
    var identical = 0, renamed = 0, doneCount = 0
    var total: Int64 = 1, copied: Int64 = 0
    var onProgress: ((Double, String) -> Void)?
    private var lastReport = Date.distantPast
    private var speed: Double = 0
    private var speedT = Date(), speedB: Int64 = 0

    init(dest: URL, move: Bool, plan: ConflictPlan, ctl: JobControl) {
        self.dest = dest; self.move = move; self.plan = plan; self.ctl = ctl
        destFS = FSInfo.type(dest)
    }

    func run(_ srcs: [URL]) {
        total = max(1, srcs.reduce(0) { $0 + Worker.bytes($1, cancelled: { [ctl] in ctl.cancelled }) })
        speedT = Date(); speedB = 0
        for s in srcs {
            guard !ctl.cancelled else { break }
            let sameFolder = FSInfo.sameFolder(s.deletingLastPathComponent(), dest)
            var target = dest.appendingPathComponent(name(s.lastPathComponent))
            if sameFolder { target = FileOps.uniqueURL(target) }
            process(s, target, top: true)
        }
        report(force: true)
    }

    static func bytes(_ u: URL, cancelled: () -> Bool = { false }) -> Int64 {
        let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        if v?.isDirectory == true {
            var t: Int64 = 0
            if let en = FileManager.default.enumerator(at: u, includingPropertiesForKeys: [.fileSizeKey], options: [], errorHandler: { _, _ in true }) {
                for case let f as URL in en {
                    if cancelled() { break }
                    t += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                }
            }
            return t
        }
        return Int64(v?.fileSize ?? 0)
    }

    private func name(_ n: String) -> String {
        guard FSInfo.isWindowsFS(destFS) else { return n }
        let s = FSInfo.windowsSafe(n)
        if s != n { renamed += 1 }
        return s
    }

    private func waitIfPaused() {
        var waited = false
        while ctl.paused && !ctl.cancelled { waited = true; Thread.sleep(forTimeInterval: 0.2) }
        if waited { speedT = Date(); speedB = copied; speed = 0 }
    }

    static func duration(_ sec: Double) -> String {
        let s = Int(sec.rounded())
        if s < 60 { return T("\(max(1, s)) soniya", "\(max(1, s)) sec", "\(max(1, s)) сек") }
        if s < 3600 { return T("\(s / 60) daqiqa", "\(s / 60) min", "\(s / 60) мин") }
        return T("\(s / 3600) soat \((s % 3600) / 60) daqiqa", "\(s / 3600) h \((s % 3600) / 60) min", "\(s / 3600) ч \((s % 3600) / 60) мин")
    }

    private func report(force: Bool = false) {
        let now = Date()
        guard force || now.timeIntervalSince(lastReport) > 0.15 else { return }
        lastReport = now
        // Tezlik — oxirgi soniyalar bo'yicha silliqlanadi
        let dt = now.timeIntervalSince(speedT)
        if dt >= 0.7 {
            let inst = Double(copied - speedB) / dt
            speed = speed == 0 ? inst : speed * 0.6 + inst * 0.4
            speedT = now; speedB = copied
        }
        let p = min(1, Double(copied) / Double(total))
        var d = "\(Fmt.size(copied)) / \(Fmt.size(total))"
        if !force, speed > 64 * 1024 {
            d += " · \(Fmt.size(Int64(speed)))" + T("/s", "/s", "/с")
            let left = Double(max(0, total - copied)) / speed
            if left.isFinite, p < 0.995 { d += " · " + T("~\(Worker.duration(left)) qoldi", "~\(Worker.duration(left)) left", "осталось ~\(Worker.duration(left))") }
        }
        onProgress?(p, d)
    }

    private func sameVolume(_ a: URL, _ b: URL) -> Bool {
        let va = try? a.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        let vb = try? b.deletingLastPathComponent().resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        return va != nil && va == vb
    }

    private func fail(_ u: URL, _ reason: String, fat32: Bool = false) { errors.append(OpError(url: u, reason: reason, fat32: fat32)) }

    private func trashExisting(_ u: URL) -> Bool {
        var res: NSURL?
        do { try fm.trashItem(at: u, resultingItemURL: &res); if let r = res as URL? { undo.trashed.append((u, r)) }; return true }
        catch {
            // Savatchasi yo'q disk (tarmoq va h.k.) — hech qachon o'chirib yubormaymiz
            fail(u, T("Savatçaga solib bölmadi — mavjud fayl tegilmadi", "Couldn’t move the existing item to the Trash — left untouched", "Не удалось переместить существующий объект в Корзину — он не тронут"))
            return false
        }
    }

    private func process(_ src: URL, _ target: URL, top: Bool) {
        waitIfPaused()
        guard !ctl.cancelled else { return }
        var isDir: ObjCBool = false
        let isLink = (try? src.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
        if isLink {
            guard (try? fm.destinationOfSymbolicLink(atPath: src.path)) != nil else { fail(src, T("Topilmadi", "Not found", "Не найден")); return }
        } else {
            guard fm.fileExists(atPath: src.path, isDirectory: &isDir) else { fail(src, T("Topilmadi", "Not found", "Не найден")); return }
        }
        let srcIsPackage = (try? src.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
        var tDir: ObjCBool = false
        let exists = fm.fileExists(atPath: target.path, isDirectory: &tDir)
        // Manba va manzil aynan bitta narsa (boshqa yo'l orqali) — hech narsaga tegmaymiz,
        // aks holda "bir xil fayl" deb yagona nusxa o'chib ketardi.
        if exists && FSInfo.sameItem(src, target) { return }

        if isDir.boolValue && !srcIsPackage {
            var t = target
            if exists {
                if tDir.boolValue {
                    switch plan.folders {
                    case .merge, .keepNewer: mergeInto(src, t); return
                    case .replace: guard trashExisting(t) else { return }
                    case .keepBoth: t = FileOps.uniqueURL(t)
                    case .skip: return
                    }
                } else { t = FileOps.uniqueURL(t) }
            }
            // To'qnashuvsiz ko'chirish bir diskda — tez
            if move && sameVolume(src, t) {
                do { try fm.moveItem(at: src, to: t); undo.moved.append((src, t)); copied += Worker.bytes(t); doneCount += 1; report() }
                catch { fail(src, error.localizedDescription) }
                return
            }
            do { try fm.createDirectory(at: t, withIntermediateDirectories: false) } catch { fail(src, error.localizedDescription); return }
            undo.created.append(t)
            mergeInto(src, t, fresh: true)
            // Manba papka faqat haqiqatan bo'shab qolgandagina o'chiriladi (o'tkazib yuborilgan fayl yo'qolmasin)
            if move && !ctl.cancelled && errors.allSatisfy({ !$0.url.path.hasPrefix(src.path) }),
               (try? fm.contentsOfDirectory(atPath: src.path))?.isEmpty == true {
                if (try? fm.removeItem(at: src)) != nil {
                    undo.created.removeAll { $0 == t }
                    undo.moved.append((src, t))
                }
            }
            return
        }
        // Fayl nomi mavjud papka nomi bilan to'qnashsa — papkaga tegmaymiz
        if exists && tDir.boolValue && !(isDir.boolValue && srcIsPackage) {
            copyFile(src, FileOps.uniqueURL(target), exists: false)
            return
        }
        copyFile(src, target, exists: exists)
    }

    /// Papka ichidagilarni birma-bir (xato bo'lsa ham davom)
    private func mergeInto(_ src: URL, _ t: URL, fresh: Bool = false) {
        let kids: [URL]
        do { kids = try fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil, options: []) }
        catch { fail(src, Worker.reason(error)); return }
        for k in kids {
            guard !ctl.cancelled else { return }
            let kt = t.appendingPathComponent(name(k.lastPathComponent))
            if k.resolvingSymlinksInPath().path.lowercased() == t.resolvingSymlinksInPath().path.lowercased() { continue }
            var d: ObjCBool = false
            if !fresh, fm.fileExists(atPath: kt.path, isDirectory: &d), d.boolValue,
               (try? k.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                mergeInto(k, kt)
                if move, !ctl.cancelled, (try? fm.contentsOfDirectory(atPath: k.path))?.isEmpty == true { try? fm.removeItem(at: k) }
                continue
            }
            process(k, kt, top: false)
        }
        if move && !fresh, (try? fm.contentsOfDirectory(atPath: src.path))?.isEmpty == true { try? fm.removeItem(at: src) }
    }

    private func copyFile(_ src: URL, _ target: URL, exists: Bool) {
        let v = try? src.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = Int64(v?.fileSize ?? 0)
        if destFS == "msdos" && size > FSInfo.fat32Limit {
            fail(src, T("4 GB dan katta — disk FAT32, bunday faylni siğdirmaydi", "Over 4 GB — the drive is FAT32 and can’t hold it", "Больше 4 ГБ — диск FAT32 не вмещает такой файл"), fat32: true)
            copied += size; return
        }
        var t = target
        if exists {
            let tv = try? t.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            var same = Int64(tv?.fileSize ?? -1) == size && abs((tv?.contentModificationDate ?? .distantPast).timeIntervalSince(v?.contentModificationDate ?? .distantFuture)) < 2.5
            if same && move { same = fm.contentsEqual(atPath: src.path, andPath: t.path) }
            switch plan.files {
            case .keepNewer, .merge:
                if same { identical += 1; copied += size; if move { try? fm.removeItem(at: src) }; return }
                if (v?.contentModificationDate ?? .distantPast) <= (tv?.contentModificationDate ?? .distantPast) { copied += size; return }
                guard trashExisting(t) else { return }
            case .replace:
                if same { identical += 1; copied += size; if move { try? fm.removeItem(at: src) }; return }
                guard trashExisting(t) else { return }
            case .keepBoth:
                if same { identical += 1; copied += size; return }
                t = FileOps.uniqueURL(t)
            case .skip: copied += size; return
            }
        }
        do {
            if move && sameVolume(src, t) {
                try fm.moveItem(at: src, to: t); undo.moved.append((src, t))
            } else {
                try fm.copyItem(at: src, to: t)
                if move {
                    do { try fm.removeItem(at: src); undo.moved.append((src, t)) }
                    catch {
                        undo.created.append(t)
                        fail(src, T("Nusxalandi, lekin asl faylni öçirib bölmadi", "Copied, but couldn’t remove the original", "Скопировано, но оригинал удалить не удалось"))
                    }
                } else { undo.created.append(t) }
            }
            doneCount += 1
        } catch {
            fail(src, Worker.reason(error))
        }
        copied += size
        report()
    }

    static func reason(_ e: Error) -> String {
        let ns = e as NSError
        switch ns.code {
        case NSFileWriteOutOfSpaceError: return T("Diskda joy qolmadi", "Not enough space on the drive", "Недостаточно места на диске")
        case NSFileWriteNoPermissionError, NSFileReadNoPermissionError: return T("Ruxsat yöq", "No permission", "Нет доступа")
        case NSFileWriteVolumeReadOnlyError: return T("Disk faqat öqiş uçun (masalan, NTFS)", "The drive is read-only (e.g. NTFS)", "Диск только для чтения (например, NTFS)")
        case NSFileWriteInvalidFileNameError: return T("Nomda bu disk qabul qilmaydigan belgilar bor", "The name has characters this drive doesn’t accept", "В имени есть недопустимые символы")
        case NSFileReadNoSuchFileError: return T("Topilmadi", "Not found", "Не найден")
        default: return ns.localizedDescription
        }
    }
}
