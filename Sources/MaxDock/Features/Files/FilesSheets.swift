import SwiftUI
import AppKit

// MARK: - Varaq (sheet) yoki alohida oyna

@MainActor
enum SheetHost {
    @discardableResult
    static func present<V: View>(_ view: V, on parent: NSWindow?, size: CGSize, title: String = "") -> NSWindow {
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: parent == nil ? [.titled, .closable] : [.titled],
                         backing: .buffered, defer: false)
        w.title = title
        w.isReleasedWhenClosed = false
        w.contentViewController = NSHostingController(rootView: view.langDirection())
        if let p = parent, p.isVisible { p.beginSheet(w) }
        else { w.center(); NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil) }
        return w
    }
    static func close(_ w: NSWindow?) {
        guard let w else { return }
        if let p = w.sheetParent { p.endSheet(w) } else { w.close() }
    }
}

/// Oddiy radio qator — macOS ko'rinishida
struct RadioRow: View {
    let on: Bool
    let title: String
    let sub: String
    var badge: String? = nil
    let tap: () -> Void
    var body: some View {
        Button(action: tap) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(on ? Color.accentColor : .secondary).font(.system(size: 15))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title).font(.system(size: 13, weight: .semibold))
                        if let b = badge {
                            Text(b).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(Color.green))
                        }
                    }
                    Text(sub).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 9).fill(on ? Color.accentColor.opacity(0.12) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - "Allaqachon bor" oynasi

struct ConflictSheet: View {
    let conflicts: [URL]
    let dest: URL
    let folderCount: Int
    let fileCount: Int
    let identical: Int
    let done: (ConflictPlan?) -> Void
    @State private var plan = ConflictPlan()

    @MainActor
    static func ask(conflicts: [URL], dest: URL, window: NSWindow?, done: @escaping (ConflictPlan?) -> Void) {
        let fm = FileManager.default
        var folders = 0, files = 0, same = 0
        for c in conflicts {
            var d: ObjCBool = false
            fm.fileExists(atPath: c.path, isDirectory: &d)
            let pkg = (try? c.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
            if d.boolValue && !pkg { folders += 1 } else {
                files += 1
                let a = try? c.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                let b = try? dest.appendingPathComponent(c.lastPathComponent).resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                if a?.fileSize == b?.fileSize, abs((a?.contentModificationDate ?? .distantPast).timeIntervalSince(b?.contentModificationDate ?? .distantFuture)) < 2.5 { same += 1 }
            }
        }
        var win: NSWindow?
        let v = ConflictSheet(conflicts: conflicts, dest: dest, folderCount: folders, fileCount: files, identical: same) { plan in
            SheetHost.close(win); win = nil; done(plan)
        }
        win = SheetHost.present(v, on: window, size: CGSize(width: 520, height: folders > 0 && files > 0 ? 560 : 380))
    }

    var head: String {
        let d = FileManager.default.displayName(atPath: dest.path)
        if conflicts.count == 1 {
            let n = conflicts[0].lastPathComponent
            return folderCount == 1 ? T("“\(d)” içida “\(n)” papkasi allaqaçon bor.", "A folder named “\(n)” already exists in “\(d)”.", "В «\(d)» уже есть папка «\(n)».")
                                    : T("“\(d)” içida “\(n)” allaqaçon bor.", "An item named “\(n)” already exists in “\(d)”.", "В «\(d)» уже есть «\(n)».")
        }
        return T("“\(d)” içida \(conflicts.count) ta bir xil nomli element bor.", "\(conflicts.count) items with the same name already exist in “\(d)”.", "В «\(d)» уже есть \(conflicts.count) объектов с такими именами.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: conflicts[0].path)).resizable().frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text(head).font(.system(size: 13.5, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                    if identical > 0 {
                        Label(T("\(identical) tasi aynan bir xil — ötkazib yuboriladi", "\(identical) are identical and will be skipped", "\(identical) полностью совпадают — будут пропущены"), systemImage: "wand.and.stars")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
            }
            if folderCount > 0 {
                Text(T("Papkalar", "Folders", "Папки")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                RadioRow(on: plan.folders == .merge, title: T("Birlaştiriş", "Merge", "Объединить"),
                         sub: T("Yangi fayllar qöşiladi, eskilari yangilanadi, heç narsa öçmaydi.", "New files are added, older ones updated — nothing is deleted.", "Новые файлы добавятся, старые обновятся — ничего не удалится."),
                         badge: T("Tavsiya", "Recommended", "Рекомендуется")) { plan.folders = .merge }
                RadioRow(on: plan.folders == .replace, title: T("Almaştiriş", "Replace", "Заменить"),
                         sub: T("Eski papka avval Savatçaga ketadi — qaytarsa böladi.", "The old folder goes to the Trash first, so you can get it back.", "Старая папка сначала уйдёт в Корзину.")) { plan.folders = .replace }
                RadioRow(on: plan.folders == .keepBoth, title: T("Ikkalasini qoldiriş", "Keep Both", "Оставить обе"),
                         sub: T("Yangisiga raqam qöşiladi.", "A number is added to the new one.", "К новой добавится номер.")) { plan.folders = .keepBoth }
            }
            if fileCount > 0 || folderCount > 0 {
                Text(folderCount > 0 ? T("Fayllar (papkalar içida ham)", "Files (inside folders too)", "Файлы (и внутри папок)") : T("Fayllar", "Files", "Файлы"))
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                RadioRow(on: plan.files == .keepNewer, title: T("Yangiroğini qoldiriş", "Keep the newer one", "Оставить более новый"),
                         sub: T("Eskisi Savatçaga ketadi.", "The older one goes to the Trash.", "Старый уйдёт в Корзину.")) { plan.files = .keepNewer }
                RadioRow(on: plan.files == .replace, title: T("Almaştiriş", "Replace", "Заменить"),
                         sub: T("Har doim yangi kelgani yoziladi.", "Always use the incoming file.", "Всегда брать новый файл.")) { plan.files = .replace }
                RadioRow(on: plan.files == .keepBoth, title: T("Ikkalasini qoldiriş", "Keep Both", "Оставить оба"),
                         sub: T("Yangisiga raqam qöşiladi.", "A number is added to the new one.", "К новому добавится номер.")) { plan.files = .keepBoth }
                RadioRow(on: plan.files == .skip, title: T("Ötkazib yuboriş", "Skip", "Пропустить"),
                         sub: T("Borlariga tegmaydi.", "Existing files stay untouched.", "Существующие не трогать.")) { plan.files = .skip }
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(T("Bekor", "Cancel", "Отмена")) { done(nil) }.keyboardShortcut(.cancelAction)
                Button(T("Davom etiş", "Continue", "Продолжить")) { done(plan) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}

// MARK: - Nusxalash navbati oynasi

struct JobsView: View {
    @ObservedObject var ops = FileOps.shared
    var body: some View {
        VStack(spacing: 0) {
            if ops.jobs.isEmpty {
                Text(T("Hammasi tugadi", "All done", "Всё готово")).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 80)
            }
            ForEach(ops.jobs) { j in CopyJobRow(job: j); Divider() }
            HStack {
                Text(T("Bittadan — disk qiynalmaydi", "One at a time — easier on the disk", "По одному — бережнее к диску")).font(.system(size: 11.5)).foregroundStyle(.secondary)
                Spacer()
            }.padding(12)
        }
        .frame(width: 520)
        .onChange(of: ops.activeCount) { n in
            guard n == 0 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                if FileOps.shared.activeCount == 0 { JobsWindow.hide() }
            }
        }
    }
}

struct CopyJobRow: View {
    @ObservedObject var job: FileJob
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(nsImage: job.icon).resizable().frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 5) {
                Text(job.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                ProgressView(value: job.progress).progressViewStyle(.linear)
                Text(job.state == .waiting ? T("Navbatda", "Waiting", "В очереди") : job.state == .done ? T("Tayyor", "Done", "Готово") : job.state == .cancelled ? T("Bekor qilindi", "Cancelled", "Отменено") : (job.paused ? T("Töxtatildi", "Paused", "Пауза") : (job.detail.isEmpty ? T("Tayyorlanmoqda…", "Preparing…", "Подготовка…") : job.detail)))
                    .font(.system(size: 11.5)).monospacedDigit().foregroundStyle(.secondary)
            }
            if job.state == .running || job.state == .waiting {
                Button { job.paused.toggle() } label: { Image(systemName: job.paused ? "play.circle.fill" : "pause.circle.fill").font(.system(size: 18)) }.buttonStyle(.plain).foregroundStyle(.secondary)
                    .help(job.paused ? T("Davom ettiriş", "Resume", "Продолжить") : T("Töxtatib turiş", "Pause", "Пауза"))
                Button { FileOps.shared.cancel(job) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 18)) }.buttonStyle(.plain).foregroundStyle(.secondary)
                    .help(T("Bekor qiliş", "Cancel", "Отменить"))
            } else if job.state == .cancelled {
                Image(systemName: "xmark").foregroundStyle(.secondary)
            } else {
                Image(systemName: "checkmark").foregroundStyle(.green)
            }
        }
        .padding(12)
    }
}

@MainActor
enum JobsWindow {
    private static var win: NSWindow?
    static func showIfBusy() {
        // 0.8 soniyadan uzoq davom etsa ko'rsatamiz
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            guard FileOps.shared.jobs.contains(where: { $0.state == .running || $0.state == .waiting }) else { return }
            show()
        }
    }
    static func show() {
        if win == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 160), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            let hc = NSHostingController(rootView: JobsView().langDirection())
            hc.sizingOptions = .preferredContentSize
            w.contentViewController = hc
            w.center()
            win = w
        }
        // Til o'zgargan bo'lishi mumkin — sarlavha har safar yangilanadi
        win?.title = T("Fayl amallari", "File Operations", "Операции с файлами")
        win?.orderFront(nil)
    }
    static func hide() { win?.orderOut(nil) }
}

// MARK: - Natija (o'tkazib yuborilganlar)

struct ReportView: View {
    let job: FileJob
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: job.errors.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(job.errors.isEmpty ? .green : .orange).font(.system(size: 22))
                VStack(alignment: .leading, spacing: 2) {
                    Text(T("\(job.done) ta element tayyor.", "\(job.done) items done.", "Готово: \(job.done).")).font(.system(size: 13.5, weight: .bold))
                    if !job.errors.isEmpty {
                        Text(T("\(job.errors.count) tasi ötkazib yuborildi — nusxalaş töxtamadi.", "\(job.errors.count) skipped — copying didn’t stop.", "\(job.errors.count) пропущено — копирование не прервалось."))
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    if job.renamedForWindows > 0 {
                        Text(T("\(job.renamedForWindows) ta nom Windows uçun tuzatildi (: ? * kabi belgilar).", "\(job.renamedForWindows) names were fixed for Windows (characters like : ? *).", "\(job.renamedForWindows) имён исправлено для Windows (символы : ? *)."))
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
            }
            if !job.errors.isEmpty {
                List(job.errors) { e in
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: e.url.path)).resizable().frame(width: 20, height: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.url.lastPathComponent).font(.system(size: 12.5, weight: .semibold))
                            Text(e.reason).font(.system(size: 11.5)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(T("Körsatiş", "Show", "Показать")) { FinderWindow.reveal(e.url) }
                    }
                }
                .frame(minHeight: 160)
            }
            HStack {
                if job.errors.contains(where: \.fat32) {
                    Button(T("Diskni exFAT qiliş…", "Reformat as exFAT…", "Форматировать в exFAT…")) { Volumes.openDiskUtility() }
                }
                Spacer()
                Button("OK", action: close).keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 540)
    }
}

@MainActor
enum ReportWindow {
    static func show(_ job: FileJob) {
        var w: NSWindow?
        w = SheetHost.present(ReportView(job: job) { SheetHost.close(w); w = nil }, on: nil, size: CGSize(width: 540, height: job.errors.isEmpty ? 170 : 380),
                              title: T("Natija", "Copy Finished", "Итог"))
    }
}

// MARK: - Amallar tarixi

struct HistoryView: View {
    @ObservedObject var ops = FileOps.shared
    var body: some View {
        VStack(spacing: 0) {
            if ops.history.isEmpty {
                Text(T("Hali amal yöq", "No actions yet", "Пока нет действий")).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(ops.history) { h in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.title).font(.system(size: 13)).strikethrough(h.undone)
                            Text(Fmt.date(h.date)).font(.system(size: 11.5)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { ops.undo(h.id) } label: { Label(T("Qaytariş", "Undo", "Отменить"), systemImage: "arrow.uturn.backward") }
                            .disabled(h.undone)
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        .frame(minWidth: 480, minHeight: 360)
    }
}

@MainActor
enum HistoryWindow {
    private static var win: NSWindow?
    static func show() {
        if win == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 420), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: HistoryView().langDirection())
            w.center(); win = w
        }
        win?.title = T("Amallar tarixi", "Action History", "История действий")
        win?.makeKeyAndOrderFront(nil)
    }
}
