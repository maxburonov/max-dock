import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Jadval qanday qo'ng'iroqlar chiqaradi

struct TableHooks {
    var activate: () -> Void = {}
    var open: (FileItem) -> Void = { _ in }
    /// manbalar, manzil papka, nusxa (true) yoki ko'chirish (false)
    var drop: ([URL], URL, Bool) -> Void = { _, _, _ in }
    var menu: () -> NSMenu? = { nil }
    var rename: (FileItem, String) -> Void = { _, _ in }
}

// MARK: - Ikonkalar keshi

@MainActor
enum FileIcons {
    private static var cache: [String: NSImage] = [:]

    /// Maxsus ikonkali papkalar (Yuklamalar, Ish stoli...) — uy papkasining bevosita ichidagilar
    static func special(_ u: URL) -> Bool {
        let parent = u.deletingLastPathComponent().path
        return parent == NSHomeDirectory() || parent == "/" || parent == "/System" || parent == "/Library"
    }

    static func icon(for item: FileItem) -> NSImage {
        let key: String
        if item.archivePath != nil { key = item.isDir ? "a:dir" : "a:" + item.ext }
        else if item.isDir && !item.isPackage && item.ext.isEmpty && !FileIcons.special(item.url) { key = "dir" }
        else if item.isDir || item.ext.isEmpty { key = item.url.path }
        else { key = "e:" + item.ext }
        if let i = cache[key] { return i }
        if cache.count > 4000 { cache.removeAll() }
        let img: NSImage
        if item.archivePath != nil {
            img = item.isDir ? NSWorkspace.shared.icon(for: .folder)
                             : NSWorkspace.shared.icon(for: UTType(filenameExtension: item.ext) ?? .data)
        } else if key == "dir" {
            img = NSWorkspace.shared.icon(for: .folder)
        } else if item.isDir || item.ext.isEmpty {
            img = NSWorkspace.shared.icon(forFile: item.url.path)
        } else {
            img = NSWorkspace.shared.icon(for: UTType(filenameExtension: item.ext) ?? .data)
        }
        cache[key] = img
        return img
    }
}

/// Fayl yorlig'i (tag) ranglari
enum FinderTag {
    static let names = ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Gray"]
    static func color(_ name: String) -> NSColor {
        switch name.lowercased() {
        case "red", "красный": return .systemRed
        case "orange", "оранжевый": return .systemOrange
        case "yellow", "жёлтый", "желтый": return .systemYellow
        case "green", "зелёный", "зеленый": return .systemGreen
        case "blue", "синий": return .systemBlue
        case "purple", "фиолетовый": return .systemPurple
        default: return .systemGray
        }
    }
    static func title(_ name: String) -> String {
        switch name {
        case "Red": return T("Qizil", "Red", "Красный")
        case "Orange": return T("Zarğaldoq", "Orange", "Оранжевый")
        case "Yellow": return T("Sariq", "Yellow", "Жёлтый")
        case "Green": return T("Yaşil", "Green", "Зелёный")
        case "Blue": return T("Kök", "Blue", "Синий")
        case "Purple": return T("Binafşa", "Purple", "Фиолетовый")
        default: return T("Kulrang", "Gray", "Серый")
        }
    }
    static func dot(_ c: NSColor, size: CGFloat = 11) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            c.setFill()
            NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5)).fill()
            return true
        }
    }
}

// MARK: - AppKit jadvali

final class FTableView: NSTableView {
    var menuProvider: (() -> NSMenu?)?
    var onMouseDown: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onMouseDown?()
        super.mouseDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let p = convert(event.locationInWindow, from: nil)
        let r = row(at: p)
        onMouseDown?()
        if r >= 0 { if !selectedRowIndexes.contains(r) { selectRowIndexes([r], byExtendingSelection: false) } }
        else { deselectAll(nil) }
        return menuProvider?()
    }
}

final class NameCell: NSTableCellView {
    let tags = NSTextField(labelWithString: "")

    init(id: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        identifier = id
        let iv = NSImageView()
        iv.imageScaling = .scaleProportionallyUpOrDown
        let tf = NSTextField(labelWithString: "")
        tf.lineBreakMode = .byTruncatingMiddle
        tf.font = .systemFont(ofSize: 13)
        tf.isEditable = false
        tf.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tags.setContentCompressionResistancePriority(.required, for: .horizontal)
        tags.setContentHuggingPriority(.required, for: .horizontal)
        for v in [iv, tf, tags] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        imageView = iv
        textField = tf
        NSLayoutConstraint.activate([
            iv.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            iv.centerYAnchor.constraint(equalTo: centerYAnchor),
            iv.widthAnchor.constraint(equalToConstant: 18),
            iv.heightAnchor.constraint(equalToConstant: 18),
            tf.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 7),
            tf.centerYAnchor.constraint(equalTo: centerYAnchor),
            tf.trailingAnchor.constraint(lessThanOrEqualTo: tags.leadingAnchor, constant: -4),
            tags.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            tags.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

@MainActor
final class TableRegistry {
    static var map: [UUID: WeakBox] = [:]
    final class WeakBox { weak var c: FileTableCoordinator?; init(_ c: FileTableCoordinator) { self.c = c } }
    static func coordinator(for pane: PaneModel) -> FileTableCoordinator? { map[pane.id]?.c }
    static func focus(_ pane: PaneModel) {
        guard let t = coordinator(for: pane)?.table else { return }
        t.window?.makeFirstResponder(t)
    }
}

@MainActor
final class FileTableCoordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    var pane: PaneModel!
    var hooks = TableHooks()
    private var dropOp: NSDragOperation = []
    var rows: [FileItem] = []
    var syncing = false
    weak var table: FTableView?
    private var sizeVersion = -1
    private var editingURL: URL?
    var isRenaming: Bool { editingURL != nil }
    /// Yangi yaratilgan element: nom yozish holati tasodifan uzilsa, qayta ochiladi
    private var fresh: (url: URL, at: Date, retries: Int)?
    private var cancelled = false

    // MARK: Ma'lumot

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tv: NSTableView, viewFor col: NSTableColumn?, row: Int) -> NSView? {
        guard let col, row < rows.count else { return nil }
        let item = rows[row]
        switch col.identifier.rawValue {
        case "name":
            let id = NSUserInterfaceItemIdentifier("nameCell")
            let cell = (tv.makeView(withIdentifier: id, owner: nil) as? NameCell) ?? NameCell(id: id)
            cell.imageView?.image = FileIcons.icon(for: item)
            cell.textField?.stringValue = item.name
            cell.textField?.delegate = self
            // Qayta ishlatilgan katak tahrirlanadigan bo'lib qolmasin
            if editingURL != item.url { cell.textField?.isEditable = false }
            cell.textField?.textColor = item.isHidden ? .secondaryLabelColor : .labelColor
            if item.tags.isEmpty { cell.tags.attributedStringValue = NSAttributedString(string: "") }
            else {
                let s = NSMutableAttributedString()
                for t in item.tags.prefix(4) { s.append(NSAttributedString(string: "●", attributes: [.foregroundColor: FinderTag.color(t), .font: NSFont.systemFont(ofSize: 11)])) }
                cell.tags.attributedStringValue = s
            }
            return cell
        case "date":
            return textCell(tv, "dateCell", Fmt.date(item.modified), .left)
        case "size":
            let s: String
            if item.isDir && !item.isPackage {
                if item.archivePath != nil { s = "—" }
                else if let b = FolderSizes.shared.size(item.url) { s = Fmt.size(b) }
                else { s = FilesPrefs.folderSizes && !FolderSizes.skip(item.url) ? "…" : "—" }
            } else if item.isPackage {
                s = FolderSizes.shared.size(item.url).map { Fmt.size($0) } ?? Fmt.size(item.size)
            } else { s = Fmt.size(item.size) }
            return textCell(tv, "sizeCell", s, .right)
        default:
            return textCell(tv, "kindCell", item.kind, .left)
        }
    }

    private func textCell(_ tv: NSTableView, _ id: String, _ text: String, _ align: NSTextAlignment) -> NSView {
        let uid = NSUserInterfaceItemIdentifier(id)
        if let c = tv.makeView(withIdentifier: uid, owner: nil) as? NSTableCellView {
            c.textField?.stringValue = text
            return c
        }
        let c = NSTableCellView()
        c.identifier = uid
        let tf = NSTextField(labelWithString: text)
        tf.font = .systemFont(ofSize: 12)
        tf.textColor = .secondaryLabelColor
        tf.alignment = align
        tf.lineBreakMode = .byTruncatingTail
        tf.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(tf)
        c.textField = tf
        NSLayoutConstraint.activate([
            tf.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 2),
            tf.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -2),
            tf.centerYAnchor.constraint(equalTo: c.centerYAnchor),
        ])
        return c
    }

    func tableView(_ tv: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        row < rows.count ? rows[row].name : nil
    }

    // MARK: Yangilash (modeldan jadvalga)

    func reload() {
        guard let tv = table, pane != nil, editingURL == nil else { return }
        let new = pane.shown
        let v = FolderSizes.shared.version
        syncing = true
        defer { syncing = false }
        if new != rows || v != sizeVersion {
            rows = new
            sizeVersion = v
            tv.reloadData()
        }
        let want = [NSSortDescriptor(key: pane.sortKey.rawValue, ascending: pane.ascending)]
        if tv.sortDescriptors.first?.key != want[0].key || tv.sortDescriptors.first?.ascending != want[0].ascending { tv.sortDescriptors = want }
        var idx = IndexSet()
        for (i, r) in rows.enumerated() where pane.selection.contains(r.url) { idx.insert(i) }
        if idx != tv.selectedRowIndexes {
            tv.selectRowIndexes(idx, byExtendingSelection: false)
            if let f = idx.first { tv.scrollRowToVisible(f) }
        }
        if let u = pane.renameRequest, rows.contains(where: { $0.url == u }) {
            pane.renameRequest = nil
            fresh = (u, Date(), 0)
            DispatchQueue.main.async { [weak self] in self?.beginRename(u) }
        }
    }

    func tableViewSelectionDidChange(_ n: Notification) {
        guard !syncing, let tv = table else { return }
        var sel = Set<URL>()
        for i in tv.selectedRowIndexes where i < rows.count { sel.insert(rows[i].url) }
        if sel != pane.selection { pane.selection = sel }
        hooks.activate()
    }

    func tableView(_ tv: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) {
        guard !syncing, let d = tv.sortDescriptors.first, let k = d.key, let key = SortKey(rawValue: k) else { return }
        pane.sortKey = key
        pane.ascending = d.ascending
    }

    @objc func doubleClicked(_ sender: Any?) {
        guard let tv = table else { return }
        let r = tv.clickedRow
        guard r >= 0, r < rows.count else { return }
        hooks.open(rows[r])
    }

    // MARK: Nomini o'zgartirish

    func beginRename(_ url: URL) {
        guard let tv = table, let row = rows.firstIndex(where: { $0.url == url }) else { return }
        tv.scrollRowToVisible(row)
        guard let cell = tv.view(atColumn: 0, row: row, makeIfNecessary: true) as? NameCell, let tf = cell.textField else { return }
        editingURL = url
        cancelled = false
        tf.isEditable = true
        tf.isSelectable = true
        tf.delegate = self
        guard tv.window?.makeFirstResponder(tf) == true, let ed = tf.currentEditor() else {
            // Tahrir boshlanmadi — "nom yozilmoqda" holatida qotib qolmaymiz
            editingURL = nil
            tf.isEditable = false
            return
        }
        let base = rows[row].isDir ? tf.stringValue : (tf.stringValue as NSString).deletingPathExtension
        ed.selectedRange = NSRange(location: 0, length: base.utf16.count)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.cancelOperation(_:)) {
            // Esc: abortEditing "tahrir tugadi" xabarini yubormaydi — o'zimiz yakunlaymiz,
            // aks holda editingURL tozalanmay jadval boshqa yangilanmay qolardi
            cancelled = true
            control.abortEditing()
            endRename(control as? NSTextField, refocus: true)
            return true
        }
        return false
    }

    /// Nom yozish holatini yopadi (takror chaqirilsa — hech narsa qilmaydi)
    private func endRename(_ tf: NSTextField?, refocus: Bool) {
        guard let url = editingURL else { return }
        fresh = nil
        editingURL = nil
        tf?.isEditable = false
        let new = (tf?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let item = rows.first { $0.url == url }
        let wasCancelled = cancelled
        cancelled = false
        if refocus { table?.window?.makeFirstResponder(table) }
        if let item {
            tf?.stringValue = item.name
            if !wasCancelled, !new.isEmpty, new != item.name { hooks.rename(item, new) }
        }
        reload()
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let tf = obj.object as? NSTextField, let url = editingURL else { return }
        // Yangi papka nomi Enter/Tab bilan emas, tasodifiy fokus yo'qolishi bilan uzilsa — qayta ochamiz
        let movement = (obj.userInfo?["NSTextMovement"] as? Int) ?? 0
        if movement == 0, !cancelled, let f = fresh, f.url == url, f.retries < 3, Date().timeIntervalSince(f.at) < 2 {
            fresh = (f.url, f.at, f.retries + 1)
            editingURL = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.beginRename(url) }
            return
        }
        // Fokusni faqat Enter/Tab bilan tugaganda jadvalga qaytaramiz; boshqa joyga bosilgan bo'lsa — tortib olmaymiz
        endRename(tf, refocus: movement == NSReturnTextMovement || movement == NSTabTextMovement || movement == NSBacktabTextMovement)
    }

    // MARK: Sudrash

    func tableView(_ tv: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard row < rows.count, rows[row].archivePath == nil else { return nil }
        return rows[row].url as NSURL
    }

    func tableView(_ tv: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dop: NSTableView.DropOperation) -> NSDragOperation {
        guard case .folder(let here) = pane.location else { return [] }
        guard let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return [] }
        var dest = here
        if dop == .on, row >= 0, row < rows.count, rows[row].isFolderLike, rows[row].archivePath == nil { dest = rows[row].url }
        else { tv.setDropRow(-1, dropOperation: .on) }
        if urls.contains(where: { dest.path == $0.path || dest.path.hasPrefix($0.path + "/") }) { return [] }
        // Bir xil papkaga ko'chirish ma'nosiz
        if urls.allSatisfy({ FSInfo.sameFolder($0.deletingLastPathComponent(), dest) }) && !NSEvent.modifierFlags.contains(.option) { return [] }
        let va = Volumes.shared.volume(of: urls[0]), vb = Volumes.shared.volume(of: dest)
        let sameVolume = va != nil && va?.url == vb?.url
        let mods = NSEvent.modifierFlags
        let op: NSDragOperation
        if mods.contains(.option) { op = .copy }
        else if mods.contains(.command) { op = .move }
        else { op = sameVolume ? .move : .copy }
        let mask = info.draggingSourceOperationMask
        var result: NSDragOperation = []
        if mask.contains(op) { result = op }
        else if mask.contains(.copy) { result = .copy }
        else if mask.contains(.generic) { result = op }
        dropOp = result
        return result
    }

    func tableView(_ tv: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation dop: NSTableView.DropOperation) -> Bool {
        guard case .folder(let here) = pane.location else { return false }
        guard let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return false }
        var dest = here
        if dop == .on, row >= 0, row < rows.count, rows[row].isFolderLike, rows[row].archivePath == nil { dest = rows[row].url }
        hooks.drop(urls, dest, dropOp != .move)
        return true
    }
}

// MARK: - SwiftUI o'rami

struct FileTable: NSViewRepresentable {
    @ObservedObject var pane: PaneModel
    @ObservedObject var sizes = FolderSizes.shared
    let hooks: TableHooks

    func makeCoordinator() -> FileTableCoordinator { FileTableCoordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let c = context.coordinator
        c.pane = pane
        c.hooks = hooks
        let sv = NSScrollView()
        sv.hasVerticalScroller = true
        sv.autohidesScrollers = true
        sv.borderType = .noBorder
        let tv = FTableView()
        tv.style = .fullWidth
        tv.usesAlternatingRowBackgroundColors = true
        tv.rowHeight = 24
        tv.allowsMultipleSelection = true
        tv.allowsColumnReordering = false
        tv.allowsColumnSelection = false
        tv.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tv.intercellSpacing = NSSize(width: 8, height: 0)

        func column(_ id: String, _ title: String, _ w: CGFloat, _ minW: CGFloat, _ key: String) -> NSTableColumn {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.title = title
            col.width = w
            col.minWidth = minW
            col.sortDescriptorPrototype = NSSortDescriptor(key: key, ascending: true)
            if id == "name" { col.resizingMask = .autoresizingMask } else { col.resizingMask = .userResizingMask }
            return col
        }
        tv.addTableColumn(column("name", T("Nomi", "Name", "Имя"), 280, 140, "name"))
        tv.addTableColumn(column("date", T("Özgargan sana", "Date Modified", "Дата изменения"), 140, 90, "date"))
        let sizeCol = column("size", T("Hajmi", "Size", "Размер"), 80, 60, "size")
        sizeCol.headerCell.alignment = .right
        tv.addTableColumn(sizeCol)
        tv.addTableColumn(column("kind", T("Turi", "Kind", "Тип"), 130, 70, "kind"))

        tv.dataSource = c
        tv.delegate = c
        tv.target = c
        tv.doubleAction = #selector(FileTableCoordinator.doubleClicked(_:))
        tv.registerForDraggedTypes([.fileURL])
        tv.setDraggingSourceOperationMask([.copy, .move, .generic], forLocal: true)
        tv.setDraggingSourceOperationMask([.copy, .generic], forLocal: false)
        tv.menuProvider = { [weak c] in c?.hooks.menu() }
        tv.onMouseDown = { [weak c] in c?.hooks.activate() }
        sv.documentView = tv
        c.table = tv
        TableRegistry.map[pane.id] = TableRegistry.WeakBox(c)
        DispatchQueue.main.async { c.reload() }
        return sv
    }

    func updateNSView(_ sv: NSScrollView, context: Context) {
        let c = context.coordinator
        c.pane = pane
        c.hooks = hooks
        c.reload()
    }
}
