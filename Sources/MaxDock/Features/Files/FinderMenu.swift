import AppKit
import UniformTypeIdentifiers

final class BlockItem: NSMenuItem {
    private let block: () -> Void

    init(_ title: String, key: String = "", block: @escaping () -> Void) {
        self.block = block
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func fire() { block() }
}

extension FinderState {
    private static func hasQuarantine(_ u: URL) -> Bool {
        getxattr(u.path, "com.apple.quarantine", nil, 0, 0, 0) >= 0
    }

    func buildMenu() -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        let pane = self.pane
        let sel = pane.selectedItems
        var inArchive = false
        if case .archive = pane.location { inArchive = true }

        func add(_ title: String, key: String = "", mods: NSEvent.ModifierFlags = [.command], symbol: String? = nil,
                 enabled: Bool = true, to menu: NSMenu? = nil, _ block: @escaping () -> Void) {
            let it = BlockItem(title, key: key, block: block)
            if !key.isEmpty { it.keyEquivalentModifierMask = mods }
            if let s = symbol { it.image = NSImage(systemSymbolName: s, accessibilityDescription: nil) }
            it.isEnabled = enabled
            (menu ?? m).addItem(it)
        }
        func sep() { if let l = m.items.last, !l.isSeparatorItem { m.addItem(.separator()) } }

        // MARK: Arxiv ichida
        if inArchive {
            if !sel.isEmpty {
                add(T("Oçiş", "Open", "Открыть"), symbol: "arrow.up.forward.app") { [weak self] in self?.openSelected() }
                add(T("Bu yerga çiqariş", "Extract Here", "Извлечь сюда"), symbol: "arrow.down.doc") { [weak self] in self?.extractHere() }
                if tab.other.location.folderURL != nil && dualOn {
                    add(T("Ikkinçi panelga çiqariş", "Extract to Other Pane", "Извлечь в другую панель"), key: "", symbol: "rectangle.righthalf.inset.filled.arrow.right") { [weak self] in self?.toOther(move: false) }
                }
                sep()
            }
            add(T("Hammasini çiqariş", "Extract All", "Извлечь всё"), symbol: "archivebox") { [weak self] in self?.extractAll() }
            sep()
            add(T("Yaşirin fayllar", "Show Hidden Files", "Показывать скрытые файлы"), key: ".", mods: [.command, .shift]) { [weak self] in self?.toggleHidden() }
            m.items.last?.state = hiddenOn ? .on : .off
            return m
        }

        let single = sel.count == 1 ? sel[0] : nil

        // MARK: Hech narsa tanlanmagan
        if sel.isEmpty {
            add(T("Yangi papka", "New Folder", "Новая папка"), key: "n", mods: [.command, .shift], symbol: "folder.badge.plus") { [weak self] in self?.newFolder() }
            let newFile = NSMenuItem(title: T("Yangi fayl", "New File", "Новый файл"), action: nil, keyEquivalent: "")
            newFile.image = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: nil)
            newFile.submenu = newFileMenu()
            m.addItem(newFile)
            sep()
            add(T("Joylaş", "Paste", "Вставить"), key: "v", symbol: "doc.on.clipboard") { [weak self] in self?.paste() }
            sep()
            add(T("Yölni nusxalaş", "Copy Path", "Скопировать путь"), symbol: "link") { [weak self] in self?.copyPath() }
            add(T("Terminalda oçiş", "Open in Terminal", "Открыть в Терминале"), symbol: "terminal") { [weak self] in self?.openTerminal() }
            if let f = folder {
                let pinned = SidebarFolders.shared.contains(f)
                add(pinned ? T("Yan paneldan öçiriş", "Remove from Sidebar", "Убрать из боковой панели") : T("Yan panelga qöşiş", "Add to Sidebar", "Добавить в боковую панель"),
                    symbol: pinned ? "sidebar.left" : "pin") { SidebarFolders.shared.toggle(f) }
            }
            sep()
            add(T("Yaşirin fayllar", "Show Hidden Files", "Показывать скрытые файлы"), key: ".", mods: [.command, .shift], symbol: "eye") { [weak self] in self?.toggleHidden() }
            m.items.last?.state = hiddenOn ? .on : .off
            if let f = folder, Volumes.shared.volume(of: f).map({ FSInfo.isWindowsFS($0.fsType) }) == true {
                add(T("Bu diskdan ._ va .DS_Store öçiriş", "Clean ._ and .DS_Store here", "Удалить ._ и .DS_Store"), symbol: "sparkles") {
                    DispatchQueue.global(qos: .userInitiated).async {
                        Volumes.cleanJunk(f)
                        Task { @MainActor in Toast.show(T("Tozalandi", "Cleaned", "Очищено"), nil, icon: "sparkles", color: Theme.green) }
                    }
                }
            }
            return m
        }

        // MARK: Tanlangan elementlar
        add(T("Oçiş", "Open", "Открыть"), key: "\u{F701}", symbol: "arrow.up.forward.app") { [weak self] in self?.openSelected() }
        if let s = single, !s.isDir || s.isPackage {
            let apps = NSWorkspace.shared.urlsForApplications(toOpen: s.url).prefix(14)
            if !apps.isEmpty {
                let ow = NSMenuItem(title: T("Dasturda oçiş", "Open With", "Открыть в программе"), action: nil, keyEquivalent: "")
                let sub = NSMenu()
                for a in apps {
                    let it = BlockItem(FileManager.default.displayName(atPath: a.path).replacingOccurrences(of: ".app", with: "")) {
                        NSWorkspace.shared.open([s.url], withApplicationAt: a, configuration: NSWorkspace.OpenConfiguration())
                    }
                    let ic = NSWorkspace.shared.icon(forFile: a.path)
                    ic.size = NSSize(width: 16, height: 16)
                    it.image = ic
                    sub.addItem(it)
                }
                ow.submenu = sub
                m.addItem(ow)
            }
        }
        if single?.isFolderLike == true, let s = single {
            add(T("Ikkinçi panelda oçiş", "Open in Other Pane", "Открыть в другой панели"), symbol: "rectangle.righthalf.inset.filled") { [weak self] in self?.openInOtherPane(s.url) }
        }
        add(T("Tez köriş", "Quick Look", "Быстрый просмотр"), key: " ", mods: [], symbol: "eye") { [weak self] in self?.quickLook() }
        sep()
        let files = sel.filter { $0.archivePath == nil }.map(\.url)
        if !files.isEmpty {
            add(T("Telegramga yuboriş", "Send to Telegram", "Отправить в Telegram"), key: "t", mods: [.command, .shift], symbol: "paperplane.fill") { Share.telegram(files) }
            add("AirDrop", symbol: "wifi") { Share.airDrop(files) }
            let more = NSMenuItem(title: T("Ulaşiş…", "Share…", "Поделиться…"), action: nil, keyEquivalent: "")
            more.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: nil)
            more.submenu = Share.menu(files)
            m.addItem(more)
            sep()
        }
        add(T("Qirqiş", "Cut", "Вырезать"), key: "x", symbol: "scissors") { [weak self] in self?.cut() }
        add(T("Nusxalaş", "Copy", "Копировать"), key: "c", symbol: "doc.on.doc") { [weak self] in self?.copy() }
        add(T("Joylaş", "Paste", "Вставить"), key: "v", symbol: "doc.on.clipboard") { [weak self] in self?.paste() }
        add(T("Takrorlaş", "Duplicate", "Дублировать"), key: "d", symbol: "plus.square.on.square") { [weak self] in self?.duplicate() }
        sep()
        // Windows uslubidagi tugmalarda nom o'zgartirish — F2 (Enter faylni ochadi)
        add(T("Nomini özgartiriş", "Rename", "Переименовать"), key: FilesPrefs.winKeys ? String(Character(UnicodeScalar(NSF2FunctionKey)!)) : "\r", mods: [], symbol: "pencil") { [weak self] in self?.renameSelected() }
        if sel.count > 1 || (single != nil) {
            add(T("Köp nomni özgartiriş…", "Batch Rename…", "Пакетное переименование…"), symbol: "textformat.123") { [weak self] in self?.batchRename() }
        }
        add(T("Savatçaga taşlaş", "Move to Trash", "Переместить в Корзину"), key: "\u{8}", symbol: "trash") { [weak self] in self?.trashSelected() }
        sep()
        add(T("Siqiş (ZIP)", "Compress (ZIP)", "Сжать (ZIP)"), symbol: "doc.zipper") { [weak self] in self?.compress() }
        if let s = single, !s.isDir, FinderState.browseExts.contains(s.ext) {
            add(T("Bu yerga çiqariş", "Extract Here", "Извлечь сюда"), symbol: "arrow.down.doc") { [weak self] in
                let base = s.url.deletingPathExtension().lastPathComponent
                let dest = FileOps.uniqueURL(s.url.deletingLastPathComponent().appendingPathComponent(base))
                try? FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                self?.extract(s.url, [], to: dest)
            }
        }
        add(T("Elementlar bilan yangi papka", "New Folder with Items", "Новая папка с объектами"), key: "i", mods: [.command, .shift], symbol: "folder.badge.plus") { [weak self] in self?.newFolder(withSelection: true) }
        if let conv = convertMenuItem(sel) { m.addItem(conv) }
        if sel.contains(where: { ["heic", "heif"].contains($0.ext) }) {
            add(T("HEIC → JPG ögiriş…", "Convert HEIC → JPG…", "HEIC → JPG…"), symbol: "photo") { [weak self] in self?.convertHEIC() }
        }
        if sel.contains(where: { FinderState.hasQuarantine($0.url) }) {
            add(T("Oçişga ruxsat beriş", "Allow to Open", "Разрешить открытие"), symbol: "checkmark.shield") { [weak self] in self?.allowToOpen() }
        }
        sep()
        add(T("Yölni nusxalaş", "Copy Path", "Скопировать путь"), symbol: "link") { [weak self] in self?.copyPath() }
        add(T("Terminalda oçiş", "Open in Terminal", "Открыть в Терминале"), symbol: "terminal") { [weak self] in self?.openTerminal() }
        if let s = single, s.isDir, !s.isPackage {
            let pinned = SidebarFolders.shared.contains(s.url)
            add(pinned ? T("Yan paneldan öçiriş", "Remove from Sidebar", "Убрать из боковой панели") : T("Yan panelga qöşiş", "Add to Sidebar", "Добавить в боковую панель"),
                symbol: pinned ? "sidebar.left" : "pin") { SidebarFolders.shared.toggle(s.url) }
        }
        if let s = single, s.isFolderLike {
            // papka nomi bo'yicha qidiruv palitrasi
            add(T("Bu papkada qidiriş", "Search in This Folder", "Искать в этой папке"), symbol: "magnifyingglass") { [weak self] in
                self?.togglePalette("in \(FolderPins.shared.pin(s.url)) ")
            }
        }
        sep()
        let tags = NSMenuItem(title: T("Yorliqlar", "Tags", "Теги"), action: nil, keyEquivalent: "")
        tags.image = NSImage(systemSymbolName: "tag", accessibilityDescription: nil)
        let tm = NSMenu()
        for name in FinderTag.names {
            let it = BlockItem(FinderTag.title(name)) { [weak self] in self?.setTag(name) }
            it.image = FinderTag.dot(FinderTag.color(name))
            if !sel.isEmpty && sel.allSatisfy({ $0.tags.contains(name) }) { it.state = .on }
            tm.addItem(it)
        }
        tm.addItem(.separator())
        tm.addItem(BlockItem(T("Yorliqlarni öçiriş", "Clear Tags", "Убрать теги")) { [weak self] in self?.clearTags() })
        tags.submenu = tm
        m.addItem(tags)
        return m
    }

    /// Tanlangan fayllarni bir bosişda boshqa formatga ögiriş (audio/video yoki rasm)
    func convertMenuItem(_ sel: [FileItem]) -> NSMenuItem? {
        let files = sel.filter { $0.archivePath == nil && !$0.isDir }
        guard !files.isEmpty, files.count == sel.count else { return nil }
        func kind(_ i: FileItem) -> Int? {
            guard let t = UTType(filenameExtension: i.ext.lowercased()) else { return nil }
            if t.conforms(to: .image) { return 1 }
            if t.conforms(to: .audiovisualContent) { return 2 }
            return nil
        }
        let kinds = files.map(kind)
        guard let first = kinds.first, let k = first, kinds.allSatisfy({ $0 == k }) else { return nil }
        let formats: [ConvFormat] = k == 1 ? [.jpg, .png, .webp, .jpg3000] : [.mp3, .wav24, .flac, .m4a, .mp4]
        let urls = files.map(\.url)
        let last = ConverterModel.shared.format
        func run(_ f: ConvFormat) {
            let cm = ConverterModel.shared
            if cm.running {
                // Boshqa ögiriş ketayotgan bölsa — fayllarni navbatga qöyib, oynani körsatamiz
                ConverterWindow.show(files: urls)
                Toast.show(T("Konvertor band", "Converter is busy", "Конвертер занят"), T("Fayllar navbatga qöşildi", "Files were queued", "Файлы добавлены в очередь"), icon: "arrow.triangle.2.circlepath", color: Theme.orange)
                return
            }
            cm.pending = []
            cm.add(urls)
            cm.format = f
            cm.start()
            ConverterWindow.show(files: [])
        }
        let item = NSMenuItem(title: T("Ögiriş", "Convert", "Конвертировать"), action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
        let sub = NSMenu()
        if formats.contains(last), last != .jpg3000 {
            let top = BlockItem(T("\(last.title) ga ögiriş", "Convert to \(last.title)", "В \(last.title)")) { run(last) }
            sub.addItem(top)
            sub.addItem(.separator())
        }
        for f in formats {
            let it = BlockItem(f.title) { run(f) }
            if f == last { it.state = .on }
            sub.addItem(it)
        }
        item.submenu = sub
        return item
    }

    func newFileMenu() -> NSMenu {
        let sub = NSMenu()
        func item(_ t: String, _ sym: String, _ kind: NewFileKind) {
            let it = BlockItem(t) { [weak self] in self?.newFile(kind) }
            it.image = NSImage(systemSymbolName: sym, accessibilityDescription: nil)
            sub.addItem(it)
        }
        item(T("Matn hujjati (.txt)", "Text Document (.txt)", "Текстовый документ (.txt)"), "doc.text", .txt)
        item(T("Markdown (.md)", "Markdown (.md)", "Markdown (.md)"), "doc.plaintext", .md)
        sub.addItem(.separator())
        item(T("Word (.docx)", "Word (.docx)", "Word (.docx)"), "doc.richtext", .docx)
        item(T("Excel (.xlsx)", "Excel (.xlsx)", "Excel (.xlsx)"), "tablecells", .xlsx)
        item(T("PowerPoint (.pptx)", "PowerPoint (.pptx)", "PowerPoint (.pptx)"), "rectangle.on.rectangle", .pptx)
        let user = FinderState.userTemplates
        if !user.isEmpty {
            sub.addItem(.separator())
            for u in user { item(u.lastPathComponent, "doc", .template(u)) }
        }
        sub.addItem(.separator())
        sub.addItem(BlockItem(T("Şablonlar papkasi…", "Templates Folder…", "Папка шаблонов…")) { FinderState.openTemplatesFolder() })
        return sub
    }
}
