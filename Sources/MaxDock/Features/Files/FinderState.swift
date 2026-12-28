import SwiftUI
import AppKit
import Combine
import QuickLookUI

enum FSShell {
    @discardableResult
    nonisolated static func run(_ exe: String, _ args: [String], cwd: URL? = nil) -> (status: Int32, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        if let cwd { p.currentDirectoryURL = cwd }
        let o = Pipe()
        p.standardOutput = o
        p.standardError = o
        do { try p.run() } catch { return (-1, "\(error)") }
        let d = o.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: d, as: UTF8.self))
    }
}

enum NewFileKind {
    case txt, md, docx, xlsx, pptx
    case template(URL)
}

// MARK: - Max Finder holati va amallari

@MainActor
final class FinderState: ObservableObject {
    static let shared = FinderState()

    @Published var tabs: [TabModel] = []
    @Published var index = 0
    @Published var palette = false { didSet { if !palette { paletteModel.stop() } } }
    @Published var pathEditing: UUID?
    @Published var dualOn: Bool = FilesPrefs.dual { didSet { FilesPrefs.dual = dualOn } }
    @Published var previewOn: Bool = FilesPrefs.preview { didSet { FilesPrefs.preview = previewOn } }
    @Published var hiddenOn: Bool = FilesPrefs.showHidden
    weak var window: NSWindow?

    private var clipCut = false
    private var clipCount = -1
    private var bag: [AnyCancellable] = []
    let paletteModel = PaletteModel()

    /// Ikki marta bosilganda arxiv sifatida ochiladigan kengaytmalar
    static let browseExts: Set<String> = ArchiveIndex.exts.subtracting(["iso", "jar", "apk", "xar", "cab"])

    init() {
        let d = UserDefaults.standard
        let fm = FileManager.default
        let home = URL(fileURLWithPath: NSHomeDirectory())
        if let arr = d.array(forKey: "files.tabs") as? [[String]] {
            for p in arr where p.count == 2 {
                var l = URL(fileURLWithPath: p[0]), r = URL(fileURLWithPath: p[1])
                if !fm.fileExists(atPath: l.path) { l = home }
                if !fm.fileExists(atPath: r.path) { r = home }
                tabs.append(TabModel(left: .folder(l), right: .folder(r)))
            }
        }
        if tabs.isEmpty {
            tabs = [TabModel(left: .folder(home), right: .folder(home.appendingPathComponent("Downloads")))]
        }
        index = min(max(d.integer(forKey: "files.tab"), 0), tabs.count - 1)
        for t in tabs { watch(t) }
    }

    private func watch(_ t: TabModel) {
        t.objectWillChange
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.saveTabs() }
            .store(in: &bag)
    }

    var tab: TabModel { tabs[min(max(index, 0), tabs.count - 1)] }
    var pane: PaneModel { tab.active }
    var folder: URL? { pane.location.folderURL }

    func saveTabs() {
        func path(_ l: Location) -> String {
            switch l {
            case .folder(let u): return u.path
            case .archive(let a, _): return a.deletingLastPathComponent().path
            }
        }
        UserDefaults.standard.set(tabs.map { [path($0.left.location), path($0.right.location)] }, forKey: "files.tabs")
        UserDefaults.standard.set(index, forKey: "files.tab")
    }

    // MARK: Tablar

    func newTab(at loc: Location? = nil) {
        let here = loc ?? pane.location
        let other = tab.other.location
        let t = TabModel(left: here, right: other)
        tabs.append(t)
        watch(t)
        index = tabs.count - 1
        saveTabs()
    }

    func closeTab(_ i: Int) {
        guard tabs.indices.contains(i) else { return }
        if tabs.count == 1 { window?.close(); return }
        tabs.remove(at: i)
        if i < index { index -= 1 }
        index = max(0, min(index, tabs.count - 1))
        saveTabs()
    }

    func select(_ i: Int) { if tabs.indices.contains(i) { index = i } }

    func nextTab(_ step: Int) { index = (index + step + tabs.count) % tabs.count }

    // MARK: Ochish

    func open(_ item: FileItem, in pane: PaneModel) {
        if let inner = item.archivePath, case .archive(let a, _) = pane.location {
            if item.isDir { pane.go(.archive(a, inner)) } else { openFromArchive(a, inner) }
            return
        }
        let u = item.url
        if item.isFolderLike { pane.go(.folder(u)); return }
        if item.isPackage { NSWorkspace.shared.open(u); return }
        if !item.isDir && FinderState.browseExts.contains(item.ext) { pane.go(.archive(u, "")); return }
        let r = u.resolvingSymlinksInPath()
        var isD: ObjCBool = false
        if FileManager.default.fileExists(atPath: r.path, isDirectory: &isD), isD.boolValue { pane.go(.folder(r)); return }
        NSWorkspace.shared.open(u)
    }

    func openSelected() {
        let items = pane.selectedItems
        if items.count == 1 { open(items[0], in: pane) }
        else { for i in items where !i.isDir || i.isPackage { open(i, in: pane) } }
    }

    private func openFromArchive(_ a: URL, _ inner: String) {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("maxfinder-" + UUID().uuidString)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = ArchiveIndex.load(a)?.extract([inner], to: tmp) ?? false
            let f = tmp.appendingPathComponent((inner as NSString).lastPathComponent)
            Task { @MainActor in
                if ok { NSWorkspace.shared.open(f) }
                else { Toast.show(T("Arxivdan çiqarib bölmadi", "Couldn’t extract from the archive", "Не удалось извлечь из архива"), nil, icon: "exclamationmark.triangle.fill", color: Theme.amber) }
            }
        }
    }

    /// Manzilni ochish (kiritilgan yo'l, tashqi dasturdan va hokazo)
    func goTyped(_ text: String, in pane: PaneModel) {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("\"") && t.hasSuffix("\"") && t.count > 1 { t = String(t.dropFirst().dropLast()) }
        if t.hasPrefix("\\\\") { t = "smb://" + t.dropFirst(2).replacingOccurrences(of: "\\", with: "/") }
        if t.contains("://"), let u = URL(string: t) {
            NSWorkspace.shared.open(u)
            Toast.show(T("Tarmoq papkasi ulanmoqda…", "Connecting to the network folder…", "Подключение к сетевой папке…"), t, icon: "network", color: Theme.blue)
            return
        }
        let u = URL(fileURLWithPath: (t as NSString).expandingTildeInPath).standardizedFileURL
        var isD: ObjCBool = false
        if FileManager.default.fileExists(atPath: u.path, isDirectory: &isD) {
            if isD.boolValue { pane.go(.folder(u)) }
            else { reveal(u, in: pane) }
        } else {
            NSSound.beep()
            Toast.show(T("Bunday yöl topilmadi", "Path not found", "Путь не найден"), t, icon: "questionmark.folder", color: Theme.amber)
        }
    }

    func reveal(_ url: URL, in pane: PaneModel? = nil) {
        let p = pane ?? self.pane
        p.go(.folder(url.deletingLastPathComponent()))
        p.selection = [url]
    }

    func openFolder(_ url: URL) { pane.go(.folder(url)) }

    func openInOtherPane(_ url: URL) {
        guard dualOn else { newTab(at: .folder(url)); return }
        tab.other.go(.folder(url))
    }

    // MARK: Nusxa / qirqish / joylash

    private func localSelection() -> [URL] {
        pane.selectedItems.filter { $0.archivePath == nil }.map(\.url)
    }

    func copy() { putOnPasteboard(cut: false) }
    func cut() { putOnPasteboard(cut: true) }

    private func putOnPasteboard(cut: Bool) {
        let urls = localSelection()
        guard !urls.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
        clipCut = cut
        clipCount = pb.changeCount
    }

    func paste(forceMove: Bool = false) {
        guard let dest = folder else { NSSound.beep(); return }
        let pb = NSPasteboard.general
        guard let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { NSSound.beep(); return }
        let move = forceMove || (clipCut && pb.changeCount == clipCount)
        let count = pb.changeCount
        FileOps.shared.transfer(urls, to: dest, move: move, window: window) { [weak self] in
            // Ko'chirish haqiqatan boshlandi — fayllar eski joyida qolmaydi, ikkinchi ⌘V "topilmadi" xatosini bermasin.
            // Bekor qilinsa yoki shu papkaning o'zida bosilsa — qirqilganlar buferda qoladi.
            guard move, NSPasteboard.general.changeCount == count else { return }
            self?.clipCut = false
            NSPasteboard.general.clearContents()
        }
    }

    func dropped(_ urls: [URL], to dest: URL, copy: Bool) {
        FileOps.shared.transfer(urls, to: dest, move: !copy, window: window)
    }

    /// F5 / F6 — ikkinchi panelga nusxalash yoki ko'chirish (arxivdan — chiqarish)
    func toOther(move: Bool) {
        guard dualOn, let dest = tab.other.location.folderURL else { NSSound.beep(); return }
        if case .archive(let a, _) = pane.location {
            let inner = pane.selectedItems.compactMap(\.archivePath)
            guard !inner.isEmpty else { NSSound.beep(); return }
            extract(a, inner, to: dest)
            return
        }
        let urls = localSelection()
        guard !urls.isEmpty else { return }
        FileOps.shared.transfer(urls, to: dest, move: move, window: window)
    }

    func duplicate() {
        guard let dir = folder else { return }
        let urls = localSelection()
        guard !urls.isEmpty else { return }
        FileOps.shared.transfer(urls, to: dir, move: false, window: window)
    }

    func trashSelected() {
        guard pane.location.folderURL != nil else { NSSound.beep(); return }
        let urls = localSelection()
        guard !urls.isEmpty else { return }
        FileOps.shared.trash(urls)
        FolderSizes.shared.invalidate(urls[0].deletingLastPathComponent())
    }

    func selectAll() { pane.selection = Set(pane.shown.map(\.url)) }

    // MARK: Yaratish

    func newFolder(withSelection: Bool = false) {
        guard let dir = folder else { NSSound.beep(); return }
        let sel = withSelection ? localSelection() : []
        let name = withSelection ? T("Yangi papka (elementlar bilan)", "New Folder With Items", "Новая папка с объектами")
                                 : T("Yangi papka", "untitled folder", "Новая папка")
        let made = FileOps.uniqueURL(dir.appendingPathComponent(name))
        do { try FileManager.default.createDirectory(at: made, withIntermediateDirectories: false) }
        catch {
            Toast.show(T("Papka yaratilmadi", "Couldn’t create the folder", "Не удалось создать папку"), error.localizedDescription, icon: "exclamationmark.triangle.fill", color: Theme.amber)
            return
        }
        // Ro'yxatdagi papka URL'lari "/" bilan tugaydi — tanlov va nom yozish aynan shu URL bilan mos tushsin
        let url = URL(fileURLWithPath: made.path, isDirectory: true)
        var u = UndoInfo()
        u.created = [url]
        for s in sel {
            let t = FileOps.uniqueURL(url.appendingPathComponent(s.lastPathComponent))
            if (try? FileManager.default.moveItem(at: s, to: t)) != nil { u.moved.append((s, t)) }
        }
        FileOps.shared.record(T("Papka yaratildi", "Created a folder", "Создана папка"), u)
        pane.renameRequest = url
        pane.reload()
        pane.selection = [url]
        afterCreate(url)
    }

    func newFile(_ kind: NewFileKind) {
        guard let dir = folder else { NSSound.beep(); return }
        let fm = FileManager.default
        var target: URL
        func tpl(_ ext: String) -> URL? { Bundle.main.url(forResource: "blank", withExtension: ext, subdirectory: "Templates") }
        switch kind {
        case .txt:
            target = FileOps.uniqueURL(dir.appendingPathComponent(T("Yangi matn.txt", "New Text.txt", "Новый текст.txt")))
            fm.createFile(atPath: target.path, contents: Data())
        case .md:
            target = FileOps.uniqueURL(dir.appendingPathComponent(T("Yangi yozuv.md", "New Note.md", "Новая заметка.md")))
            fm.createFile(atPath: target.path, contents: Data())
        case .docx, .xlsx, .pptx:
            let ext: String, nm: String
            switch kind {
            case .docx: ext = "docx"; nm = T("Yangi hujjat", "New Document", "Новый документ")
            case .xlsx: ext = "xlsx"; nm = T("Yangi jadval", "New Spreadsheet", "Новая таблица")
            default: ext = "pptx"; nm = T("Yangi taqdimot", "New Presentation", "Новая презентация")
            }
            target = FileOps.uniqueURL(dir.appendingPathComponent(nm + "." + ext))
            guard let src = tpl(ext), (try? fm.copyItem(at: src, to: target)) != nil else {
                Toast.show(T("Şablon topilmadi", "Template not found", "Шаблон не найден"), nil, icon: "exclamationmark.triangle.fill", color: Theme.amber)
                return
            }
        case .template(let src):
            target = FileOps.uniqueURL(dir.appendingPathComponent(src.lastPathComponent))
            guard (try? fm.copyItem(at: src, to: target)) != nil else { NSSound.beep(); return }
        }
        FileOps.shared.created([target], title: T("Fayl yaratildi", "Created a file", "Создан файл"))
        pane.renameRequest = target
        pane.reload()
        pane.selection = [target]
        afterCreate(target)
    }

    /// Yangi element ro'yxatda paydo bo'lishi bilan nom yozish holati ochiladi (jadval o'zi qiladi).
    /// Agar 1,5 soniyada ochilmasa — zaxira yo'l.
    private func afterCreate(_ url: URL) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.pane.renameRequest == url else { return }
            self.pane.renameRequest = nil
            self.renameSelected()
        }
    }

    static var userTemplates: [URL] {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Max Dock/Templates")
        return ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func openTemplatesFolder() {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Max Dock/Templates")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        FinderWindow.show(path: d)
    }

    // MARK: Nom

    func renameSelected() {
        guard pane.location.folderURL != nil, let first = pane.selectedItems.first else { return }
        TableRegistry.coordinator(for: pane)?.beginRename(first.url)
    }

    func applyRename(_ item: FileItem, _ newName: String, in pane: PaneModel) {
        var name = newName.replacingOccurrences(of: "/", with: ":")
        if item.isPackage, !item.url.pathExtension.isEmpty, (name as NSString).pathExtension.isEmpty { name += "." + item.url.pathExtension }
        let dest = item.url.deletingLastPathComponent().appendingPathComponent(FSInfo.isWindowsFS(Volumes.shared.volume(of: item.url)?.fsType ?? "") ? FSInfo.windowsSafe(name) : name)
        if dest != item.url, FileManager.default.fileExists(atPath: dest.path), dest.path.lowercased() != item.url.path.lowercased() {
            NSSound.beep()
            Toast.show(T("Bu nom band", "That name is taken", "Это имя занято"), name, icon: "exclamationmark.triangle.fill", color: Theme.amber)
            return
        }
        let errs = FileOps.shared.rename([(item.url, dest)])
        if let e = errs.first { Toast.show(T("Nom özgartirilmadi", "Couldn’t rename", "Не удалось переименовать"), e, icon: "exclamationmark.triangle.fill", color: Theme.amber) }
        FolderSizes.shared.invalidate(item.url)
        pane.reload()
        pane.selection = [errs.isEmpty ? URL(fileURLWithPath: dest.path, isDirectory: item.isDir) : item.url]
    }

    func batchRename() {
        let sel = pane.selection
        let urls = pane.shown.filter { sel.contains($0.url) && $0.archivePath == nil }.map(\.url)
        guard urls.count >= 1 else { NSSound.beep(); return }
        RenameWindow.show(urls, on: window) { [weak self] in self?.pane.reload() }
    }

    // MARK: Boshqa amallar

    func copyPath() {
        let urls = pane.selectedItems.map { $0.url.path }
        let text = urls.isEmpty ? (folder?.path ?? "") : urls.joined(separator: "\n")
        guard !text.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        Toast.show(T("Yöl nusxalandi", "Path copied", "Путь скопирован"), nil, icon: "doc.on.doc", color: Theme.blue, seconds: 1.6)
    }

    func openTerminal() {
        var dir = folder
        if let one = pane.selectedItems.first, pane.selectedItems.count == 1, one.isFolderLike { dir = one.url }
        guard let d = dir else { return }
        let cfg = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([d], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"), configuration: cfg)
    }

    func toggleHidden() {
        FilesPrefs.showHidden.toggle()
        hiddenOn = FilesPrefs.showHidden
        for t in tabs { t.left.reload(); t.right.reload() }
    }

    func allowToOpen() {
        let urls = localSelection()
        guard !urls.isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            for u in urls { FSShell.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", u.path]) }
            Task { @MainActor in
                Toast.show(T("Oçişga ruxsat berildi", "Allowed to open", "Открытие разрешено"),
                           urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count)", icon: "checkmark.shield.fill", color: Theme.green)
            }
        }
    }

    func compress(_ given: [URL]? = nil) {
        let urls = given ?? localSelection()
        guard let first = urls.first else { return }
        let dir = first.deletingLastPathComponent()
        let zip = FileOps.uniqueURL(dir.appendingPathComponent(urls.count == 1 ? first.lastPathComponent + ".zip" : "Archive.zip"))
        Toast.show(T("Siqilmoqda…", "Compressing…", "Сжатие…"), zip.lastPathComponent, icon: "doc.zipper", color: Theme.blue, seconds: 2)
        DispatchQueue.global(qos: .userInitiated).async {
            let names = urls.map { $0.lastPathComponent }
            let r = FSShell.run("/usr/bin/zip", ["-r", "-y", "-q", "-X", zip.path] + names.map { "./" + $0 } + ["-x", "*.DS_Store"], cwd: dir)
            Task { @MainActor in
                if r.status == 0 {
                    FileOps.shared.created([zip], title: T("ZIP yaratildi", "Created a ZIP", "Создан ZIP"))
                    Toast.show(T("ZIP tayyor", "ZIP ready", "ZIP готов"), zip.lastPathComponent, icon: "checkmark", color: Theme.green)
                } else {
                    Toast.show(T("Siqib bölmadi", "Couldn’t compress", "Не удалось сжать"), r.out, icon: "exclamationmark.triangle.fill", color: Theme.amber)
                }
            }
        }
    }

    func extract(_ archive: URL, _ inner: [String], to dest: URL) {
        Toast.show(T("Çiqarilmoqda…", "Extracting…", "Извлечение…"), archive.lastPathComponent, icon: "arrow.down.doc", color: Theme.blue, seconds: 2)
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = ArchiveIndex.load(archive)?.extract(inner, to: dest) ?? false
            Task { @MainActor in
                if ok { Toast.show(T("Çiqarildi", "Extracted", "Извлечено"), dest.lastPathComponent, icon: "checkmark", color: Theme.green) }
                else { Toast.show(T("Çiqarib bölmadi", "Couldn’t extract", "Не удалось извлечь"), nil, icon: "exclamationmark.triangle.fill", color: Theme.amber) }
                FolderSizes.shared.invalidate(dest)
            }
        }
    }

    /// «Hammasini çiqariş» — arxiv yoniga yangi papkaga
    func extractAll() {
        guard case .archive(let a, _) = pane.location else { return }
        let base = a.deletingPathExtension().lastPathComponent
        let dest = FileOps.uniqueURL(a.deletingLastPathComponent().appendingPathComponent(base))
        try? FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        extract(a, [], to: dest)
    }

    func extractHere() {
        guard case .archive(let a, _) = pane.location else { return }
        let inner = pane.selectedItems.compactMap(\.archivePath)
        guard !inner.isEmpty else { NSSound.beep(); return }
        let dest = a.deletingLastPathComponent()
        extract(a, inner, to: dest)
    }

    func convertHEIC() {
        let urls = localSelection().filter { ["heic", "heif"].contains($0.pathExtension.lowercased()) }
        guard !urls.isEmpty else { return }
        HEICWindow.show(urls, on: window) { [weak self] in self?.pane.reload() }
    }

    func setTag(_ name: String) {
        let items = pane.selectedItems.filter { $0.archivePath == nil }
        guard !items.isEmpty else { return }
        let all = items.allSatisfy { $0.tags.contains(name) }
        for i in items {
            var t = i.tags.filter { $0 != name }
            if !all { t.append(name) }
            try? (i.url as NSURL).setResourceValue(t, forKey: .tagNamesKey)
        }
        pane.reload()
    }

    func clearTags() {
        for i in pane.selectedItems where archivePathNil(i) { try? (i.url as NSURL).setResourceValue([String](), forKey: .tagNamesKey) }
        pane.reload()
    }

    private func archivePathNil(_ i: FileItem) -> Bool { i.archivePath == nil }

    func quickLook() {
        let urls = pane.selectedItems.filter { $0.archivePath == nil }.map(\.url)
        QLCenter.shared.toggle(urls) { [weak self] step in self?.moveSelection(step) }
    }

    func moveSelection(_ step: Int) {
        let rows = pane.shown
        guard !rows.isEmpty else { return }
        let cur = rows.firstIndex { pane.selection.contains($0.url) } ?? (step > 0 ? -1 : rows.count)
        let n = min(max(cur + step, 0), rows.count - 1)
        pane.selection = [rows[n].url]
        QLCenter.shared.update(rows[n].url)
    }

    // MARK: Palitra

    func togglePalette(_ preset: String? = nil) {
        if palette && preset == nil { palette = false; return }
        paletteModel.reset(preset ?? "")
        palette = true
    }

    // MARK: Menyu va qo'ng'iroqlar

    func hooks(for pane: PaneModel, tab: TabModel) -> TableHooks {
        TableHooks(
            activate: { [weak tab, weak pane] in
                guard let tab, let pane else { return }
                let right = pane === tab.right
                if tab.activeRight != right { tab.activeRight = right }
            },
            open: { [weak self, weak pane] item in
                guard let self, let pane else { return }
                self.open(item, in: pane)
            },
            drop: { [weak self] urls, dest, copy in self?.dropped(urls, to: dest, copy: copy) },
            menu: { [weak self] in self?.buildMenu() },
            rename: { [weak self, weak pane] item, name in
                guard let self, let pane else { return }
                self.applyRename(item, name, in: pane)
            })
    }

    // MARK: Tugmalar

    func handleKey(_ e: NSEvent) -> Bool {
        guard let w = window, e.window === w else { return false }
        let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let cmd = f.contains(.command), shift = f.contains(.shift), opt = f.contains(.option), ctrl = f.contains(.control)
        let code = Int(e.keyCode)
        let editing = w.firstResponder is NSText
        // Tugmani bosib turish ketma-ket nusxa/ko'chirish ishlarini yaratmasin
        // (sahifalash va harf bilan tanlash kabi oddiy tugmalar jadvalga o'tib ketaveradi)
        if e.isARepeat && !editing && ![123, 124, 125, 126, 51, 117].contains(code) {
            return cmd || ctrl || [36, 76, 49, 48, 96, 97, 98, 120, 53].contains(code)
        }

        if palette { return paletteKey(code, cmd: cmd, opt: opt) }

        if cmd && !opt && !ctrl {
            switch code {
            case 40 where !shift: togglePalette(); return true          // ⌘K
            case 17 where !shift: newTab(); return true                 // ⌘T (⌘⇧T — Telegram, pastda)
            case 13 where !shift: closeTab(index); return true          // ⌘W
            case 37 where !shift: pathEditing = pane.id; return true    // ⌘L
            default: break
            }
        }
        if ctrl && !cmd && code == 48 { nextTab(shift ? -1 : 1); return true }   // ⌃Tab
        // Fokus bo'sh matn maydonida (filtr va h.k.) qolib ketgan bo'lsa ham Backspace yuqoriga chiqarsin
        if editing, code == 51, !cmd, !opt, !ctrl, !e.isARepeat, FilesPrefs.winKeys,
           let t = w.firstResponder as? NSTextView, t.string.isEmpty, pathEditing == nil,
           TableRegistry.coordinator(for: pane)?.isRenaming != true {
            pane.goUp()
            TableRegistry.focus(pane)
            return true
        }
        if editing { return false }

        if cmd && !opt && !ctrl {
            switch code {
            case 8: copy(); return true                                 // ⌘C
            case 7: cut(); return true                                  // ⌘X
            case 9: paste(); return true                                // ⌘V
            case 0: selectAll(); return true                            // ⌘A
            case 6 where !shift: FileOps.shared.undoLast(); return true // ⌘Z
            case 2: duplicate(); return true                            // ⌘D
            case 45 where shift: newFolder(); return true               // ⌘⇧N
            case 47 where shift: toggleHidden(); return true            // ⌘⇧.
            case 33 where !shift: pane.goBack(); return true            // ⌘[
            case 30 where !shift: pane.goForward(); return true         // ⌘]
            case 126: pane.goUp(); return true                          // ⌘↑
            case 125: openSelected(); return true                       // ⌘↓
            case 51: trashSelected(); return true                       // ⌘⌫
            case 15: pane.reload(); return true                         // ⌘R
            case 34 where shift: newFolder(withSelection: true); return true // ⌘⇧I (papka + elementlar)
            case 17 where shift:                                        // ⌘⇧T — Telegramga
                Share.telegram(pane.selectedItems.filter { $0.archivePath == nil }.map(\.url)); return true
            default: return false
            }
        }
        if cmd && ctrl && !opt && code == 45 { newFolder(withSelection: true); return true }   // ⌃⌘N (Finder kabi)
        if cmd && opt && !ctrl && code == 9 { paste(forceMove: true); return true }   // ⌥⌘V
        if cmd || ctrl || opt { return false }

        switch code {
        case 49: quickLook(); return true                               // Space
        case 36, 76:                                                    // Return
            if FilesPrefs.winKeys { openSelected() } else { renameSelected() }
            return true
        case 120: renameSelected(); return true                         // F2
        case 96: toOther(move: false); return true                      // F5
        case 97: toOther(move: true); return true                       // F6
        case 98: newFolder(); return true                               // F7
        case 117: trashSelected(); return true                          // ⌦
        case 51:                                                        // ⌫
            // Bosib turilganda ildizgacha chiqib ketmasin
            if FilesPrefs.winKeys { if !e.isARepeat { pane.goUp() }; return true }
            return false
        case 48:                                                        // Tab
            guard dualOn else { return false }
            tab.activeRight.toggle()
            TableRegistry.focus(pane)
            return true
        case 53:                                                        // Esc
            if !pane.filter.isEmpty { pane.filter = ""; return true }
            return false
        default: return false
        }
    }

    private func paletteKey(_ code: Int, cmd: Bool, opt: Bool) -> Bool {
        switch code {
        case 53: paletteModel.close(self); return true
        case 125: paletteModel.move(1); return true
        case 126: paletteModel.move(-1); return true
        case 36, 76:
            if paletteModel.flushIfPending() { return true }
            if cmd { paletteModel.openSelected(self) } else { paletteModel.revealSelected(self) }
            return true
        default: return false
        }
    }
}

// MARK: - Quick Look (Space)

@MainActor
final class QLCenter: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QLCenter()
    private var urls: [URL] = []
    private var step: ((Int) -> Void)?

    func toggle(_ u: [URL], step: @escaping (Int) -> Void) {
        let p = QLPreviewPanel.shared()
        if let p, p.isVisible { p.orderOut(nil); return }
        guard !u.isEmpty, let p else { return }
        urls = u
        self.step = step
        p.dataSource = self
        p.delegate = self
        p.reloadData()
        p.makeKeyAndOrderFront(nil)
    }

    func update(_ u: URL) {
        guard let p = QLPreviewPanel.shared(), p.isVisible else { return }
        urls = [u]
        p.reloadData()
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! { index >= 0 && index < urls.count ? urls[index] as NSURL : NSURL() }

    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown else { return false }
        switch Int(event.keyCode) {
        case 126, 123: step?(-1); return true
        case 125, 124: step?(1); return true
        case 49, 53: panel.orderOut(nil); return true
        default: return false
        }
    }
}
