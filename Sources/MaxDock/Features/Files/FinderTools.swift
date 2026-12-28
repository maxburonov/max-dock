import SwiftUI
import AppKit
import AVFoundation

// MARK: - Köp nomni özgartiriş

@MainActor
final class RenameModel: ObservableObject {
    enum Mode: String, CaseIterable, Identifiable {
        case pattern, replace, number, tags
        var id: String { rawValue }
        var title: String {
            switch self {
            case .pattern: return T("Şablon", "Pattern", "Шаблон")
            case .replace: return T("Almaştiriş", "Replace", "Замена")
            case .number: return T("Raqamlaş", "Number", "Нумерация")
            case .tags: return T("Teglardan", "From Tags", "Из тегов")
            }
        }
    }

    let urls: [URL]
    @Published var mode: Mode = .pattern {
        didSet {
            if mode == .tags && oldValue != .tags { pattern = "[Artist] - [Title]" }
            if mode == .pattern && oldValue == .tags { pattern = "[Original]" }
        }
    }
    @Published var pattern = "[Original]"
    @Published var find = ""
    @Published var with = ""
    @Published var caseSensitive = false
    @Published var numBase = "Track"
    @Published var start = 1
    @Published var pad = 2
    @Published var tags: [URL: [String]] = [:]
    @Published var presets: [String] = UserDefaults.standard.stringArray(forKey: "files.renamePresets") ?? ["[Artist] - [Release] [#]", "[Original] [Date]", "[Type] - [Original]"]

    static let tokens = ["[Original]", "[#]", "[Date]", "[Type]", "[Artist]", "[Release]", "[Title]", "[Key]"]

    init(_ urls: [URL]) {
        self.urls = urls
        loadTags()
    }

    func savePreset() {
        let p = pattern.trimmingCharacters(in: .whitespaces)
        guard !p.isEmpty, !presets.contains(p) else { return }
        presets.append(p)
        UserDefaults.standard.set(presets, forKey: "files.renamePresets")
    }

    private func loadTags() {
        let list = urls.filter { FinderPreview.isAudio($0) }
        guard !list.isEmpty else { return }
        Task {
            for u in list {
                let asset = AVURLAsset(url: u)
                let md = (try? await asset.load(.commonMetadata)) ?? []
                func read(_ id: AVMetadataIdentifier) async -> String {
                    guard let it = AVMetadataItem.metadataItems(from: md, filteredByIdentifier: id).first else { return "" }
                    return (try? await it.load(.stringValue)) ?? ""
                }
                let a = await read(.commonIdentifierArtist)
                let r = await read(.commonIdentifierAlbumName)
                let t = await read(.commonIdentifierTitle)
                tags[u] = [a, r, t]
            }
        }
    }

    private func key(from base: String) -> String {
        guard let re = try? NSRegularExpression(pattern: #"(?<![A-Za-z])([A-G][#b]?(?:m|min|maj)?)(?![A-Za-z])"#) else { return "" }
        let ns = base as NSString
        guard let m = re.firstMatch(in: base, range: NSRange(location: 0, length: ns.length)) else { return "" }
        return ns.substring(with: m.range(at: 1))
    }

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()

    private func compute(_ i: Int, _ u: URL) -> String {
        let ext = u.pathExtension
        let base = u.deletingPathExtension().lastPathComponent
        var out: String
        switch mode {
        case .replace:
            out = find.isEmpty ? base : base.replacingOccurrences(of: find, with: with, options: caseSensitive ? [] : .caseInsensitive)
        case .number:
            out = numBase + " " + String(format: "%0\(max(1, pad))d", start + i)
        case .pattern, .tags:
            let tg = tags[u] ?? ["", "", ""]
            let date = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            out = pattern
            let map: [(String, String)] = [
                ("[Original]", base),
                ("[#]", String(format: "%0\(max(1, pad))d", start + i)),
                ("[Date]", date.map { RenameModel.dateFmt.string(from: $0) } ?? ""),
                ("[Type]", ext.uppercased()),
                ("[Artist]", tg[0]), ("[Release]", tg[1]), ("[Title]", tg[2].isEmpty ? base : tg[2]),
                ("[Key]", key(from: base)),
            ]
            for (k, v) in map { out = out.replacingOccurrences(of: k, with: v) }
        }
        out = out.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespaces)
        if out.isEmpty { out = base }
        var name = ext.isEmpty ? out : out + "." + ext
        if let v = Volumes.shared.volume(of: u), FSInfo.isWindowsFS(v.fsType) { name = FSInfo.windowsSafe(name) }
        return name
    }

    var rows: [(old: String, new: String, bad: Bool)] {
        let names = urls.enumerated().map { compute($0.offset, $0.element) }
        var count: [String: Int] = [:]
        for n in names { count[n.lowercased(), default: 0] += 1 }
        let oldNames = Set(urls.map { $0.lastPathComponent.lowercased() })
        var out: [(String, String, Bool)] = []
        for (i, u) in urls.enumerated() {
            let n = names[i]
            let same = n == u.lastPathComponent
            var bad = !same && (count[n.lowercased()] ?? 0) > 1
            if !same && !bad {
                let target = u.deletingLastPathComponent().appendingPathComponent(n)
                if FileManager.default.fileExists(atPath: target.path) && n.lowercased() != u.lastPathComponent.lowercased() { bad = true }
                if oldNames.contains(n.lowercased()) && n.lowercased() != u.lastPathComponent.lowercased() { bad = true }
            }
            out.append((u.lastPathComponent, n, bad))
        }
        return out
    }

    func apply() -> Int {
        let r = rows
        var pairs: [(URL, URL)] = []
        for (i, u) in urls.enumerated() where !r[i].bad && r[i].new != u.lastPathComponent {
            pairs.append((u, u.deletingLastPathComponent().appendingPathComponent(r[i].new)))
        }
        guard !pairs.isEmpty else { return 0 }
        let errs = FileOps.shared.rename(pairs, title: T("Köp nom özgartirildi: \(pairs.count)", "Batch renamed \(pairs.count) items", "Пакетно переименовано: \(pairs.count)"))
        if let e = errs.first { Toast.show(T("Baʼzi nomlar özgarmadi", "Some names weren’t changed", "Некоторые имена не изменены"), e, icon: "exclamationmark.triangle.fill", color: Theme.amber) }
        return pairs.count - errs.count
    }
}

struct RenameView: View {
    @ObservedObject var m: RenameModel
    let close: () -> Void
    let apply: () -> Void

    private var changed: Int { m.rows.filter { $0.old != $0.new && !$0.bad }.count }
    private var anyBad: Bool { m.rows.contains { $0.bad } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(T("Köp nomni özgartiriş", "Batch Rename", "Пакетное переименование")).font(.system(size: 17, weight: .bold))
            Picker("", selection: $m.mode) {
                ForEach(RenameModel.Mode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            fields
            Text(T("Körib çiqiş", "Preview", "Предпросмотр")).font(.system(size: 11, weight: .semibold)).foregroundColor(.secondary)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(m.rows.enumerated()), id: \.offset) { _, r in
                        HStack(spacing: 8) {
                            Text(r.old).font(.system(size: 12)).foregroundColor(.secondary).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "arrow.right").font(.system(size: 10)).foregroundColor(.secondary)
                            Text(r.new).font(.system(size: 12, weight: .medium)).foregroundColor(r.bad ? .red : .primary).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 5).padding(.horizontal, 8)
                        Divider()
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.15)))
            if anyBad {
                Text(T("Qizil nomlar band yoki takrorlanadi — ular özgartirilmaydi.", "Red names clash with another file — they will be skipped.", "Красные имена конфликтуют — они будут пропущены."))
                    .font(.system(size: 11)).foregroundColor(.red)
            }
            HStack {
                Text(T("⌘Z — qaytariş", "⌘Z undoes it", "⌘Z — отмена")).font(.system(size: 11)).foregroundColor(.secondary)
                Spacer()
                Button(T("Bekor", "Cancel", "Отмена"), action: close).keyboardShortcut(.cancelAction)
                Button(T("Nomini özgartiriş (\(changed))", "Rename (\(changed))", "Переименовать (\(changed))"), action: apply)
                    .keyboardShortcut(.defaultAction).disabled(changed == 0)
            }
        }
        .padding(20)
        .frame(width: 660, height: 580)
    }

    @ViewBuilder private var fields: some View {
        switch m.mode {
        case .pattern, .tags:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField(T("Şablon", "Pattern", "Шаблон"), text: $m.pattern).textFieldStyle(.roundedBorder)
                    Menu {
                        ForEach(m.presets, id: \.self) { p in Button(p) { m.pattern = p } }
                        Divider()
                        Button(T("Hozirgisini saqlaş", "Save current", "Сохранить текущий")) { m.savePreset() }
                    } label: { Text(T("Şablonlar", "Presets", "Пресеты")) }
                    .frame(width: 100)
                }
                HStack(spacing: 6) {
                    ForEach(RenameModel.tokens, id: \.self) { t in
                        Button(t) { m.pattern += t }
                            .buttonStyle(.plain).font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 7).frame(height: 22)
                            .background(Capsule().fill(Color.accentColor.opacity(0.15))).foregroundColor(.accentColor)
                    }
                }
                HStack {
                    Stepper(T("Boşlaniş: \(m.start)", "Start at: \(m.start)", "С номера: \(m.start)"), value: $m.start, in: 0...9999)
                    Stepper(T("Raqamlar: \(m.pad)", "Digits: \(m.pad)", "Цифр: \(m.pad)"), value: $m.pad, in: 1...6)
                }
            }
        case .replace:
            VStack(alignment: .leading, spacing: 8) {
                TextField(T("Nimani", "Find", "Найти"), text: $m.find).textFieldStyle(.roundedBorder)
                TextField(T("Nimaga", "Replace with", "Заменить на"), text: $m.with).textFieldStyle(.roundedBorder)
                Toggle(T("Harf kattaligi muhim", "Match case", "Учитывать регистр"), isOn: $m.caseSensitive)
            }
        case .number:
            VStack(alignment: .leading, spacing: 8) {
                TextField(T("Nom", "Name", "Имя"), text: $m.numBase).textFieldStyle(.roundedBorder)
                HStack {
                    Stepper(T("Boşlaniş: \(m.start)", "Start at: \(m.start)", "С номера: \(m.start)"), value: $m.start, in: 0...9999)
                    Stepper(T("Raqamlar: \(m.pad)", "Digits: \(m.pad)", "Цифр: \(m.pad)"), value: $m.pad, in: 1...6)
                }
            }
        }
    }
}

@MainActor
enum RenameWindow {
    private static var win: NSWindow?

    static func show(_ urls: [URL], on parent: NSWindow?, done: @escaping () -> Void) {
        let m = RenameModel(urls)
        let v = RenameView(m: m, close: { SheetHost.close(win); win = nil },
                           apply: { _ = m.apply(); SheetHost.close(win); win = nil; done() })
        win = SheetHost.present(v, on: parent, size: CGSize(width: 660, height: 580))
    }
}

// MARK: - HEIC → JPG

@MainActor
final class HEICModel: ObservableObject {
    let urls: [URL]
    @Published var quality = 85.0
    @Published var maxSide = 0
    @Published var trashOriginals = false
    @Published var running = false
    @Published var done = 0
    /// "Bekor" bosilganda navbatdagi rasmlar o'girilmaydi
    private let stop = CancelFlag()

    init(_ urls: [URL]) { self.urls = urls }

    func cancel() { stop.set() }

    func run(finished: @escaping () -> Void) {
        guard !running else { return }
        running = true
        done = 0
        let stop = self.stop
        let q = Int(quality), side = maxSide, trash = trashOriginals, list = urls
        DispatchQueue.global(qos: .userInitiated).async {
            var outs: [URL] = []
            var converted: [URL] = []
            for (i, u) in list.enumerated() {
                if stop.isSet { break }
                let dir = u.deletingLastPathComponent()
                let out = FileOps.uniqueURL(dir.appendingPathComponent(u.deletingPathExtension().lastPathComponent + ".jpg"))
                var args = ["-s", "format", "jpeg", "-s", "formatOptions", "\(q)"]
                if side > 0 { args += ["-Z", "\(side)"] }
                args += [u.path, "--out", out.path]
                let r = FSShell.run("/usr/bin/sips", args)
                if r.status == 0, FileManager.default.fileExists(atPath: out.path) { outs.append(out); converted.append(u) }
                else { try? FileManager.default.removeItem(at: out) }   // yarim yozilgan fayl qolmasin
                Task { @MainActor in self.done = i + 1 }
            }
            Task { @MainActor in
                self.running = false
                if !outs.isEmpty {
                    FileOps.shared.created(outs, title: T("HEIC → JPG: \(outs.count)", "Converted \(outs.count) HEIC to JPG", "HEIC → JPG: \(outs.count)"))
                    if trash { FileOps.shared.trash(converted) }
                }
                let failed = list.count - outs.count
                // Foydalanuvchi o'zi bekor qilgan — "bo'lmadi" degan xabar chiqmaydi
                if !(stop.isSet && outs.isEmpty) { Toast.show(outs.isEmpty ? T("Rasmlarni ögirib bölmadi", "Couldn't convert the photos", "Не удалось конвертировать фото")
                                        : T("Tayyor: \(outs.count) ta rasm", outs.count == 1 ? "Done: 1 photo" : "Done: \(outs.count) photos", "Готово: \(outs.count) фото"),
                           failed > 0 && !outs.isEmpty && !stop.isSet ? T("\(failed) tasi ögirilmadi", "\(failed) not converted", "Не конвертировано: \(failed)") : nil,
                           icon: outs.isEmpty ? "exclamationmark.triangle.fill" : "checkmark", color: outs.isEmpty ? Theme.amber : Theme.green) }
                finished()
            }
        }
    }
}

struct HEICView: View {
    @ObservedObject var m: HEICModel
    let close: () -> Void
    let go: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(T("HEIC → JPG", "Convert HEIC → JPG", "HEIC → JPG")).font(.system(size: 17, weight: .bold))
            Text(T("\(m.urls.count) ta rasm", "\(m.urls.count) photos", "Фото: \(m.urls.count)")).font(.system(size: 12)).foregroundColor(.secondary)
            HStack {
                Text(T("Sifat", "Quality", "Качество")).frame(width: 120, alignment: .leading)
                Slider(value: $m.quality, in: 50...100, step: 5)
                Text("\(Int(m.quality))%").frame(width: 44, alignment: .trailing).monospacedDigit()
            }
            HStack {
                Text(T("Eng katta tomon", "Max size", "Макс. сторона")).frame(width: 120, alignment: .leading)
                Picker("", selection: $m.maxSide) {
                    Text(T("Asl ölçam", "Original", "Оригинал")).tag(0)
                    Text("4096 px").tag(4096)
                    Text("3000 px").tag(3000)
                    Text("2048 px").tag(2048)
                    Text("1600 px").tag(1600)
                    Text("1024 px").tag(1024)
                }.labelsHidden().frame(width: 160)
                Spacer()
            }
            Toggle(T("Asl fayllarni Savatçaga taşlaş", "Move originals to Trash", "Оригиналы в Корзину"), isOn: $m.trashOriginals)
            if m.running { ProgressView(value: Double(m.done), total: Double(max(1, m.urls.count))) }
            HStack {
                Spacer()
                Button(T("Bekor", "Cancel", "Отмена"), action: close).keyboardShortcut(.cancelAction)
                Button(T("Ögiriş", "Convert", "Конвертировать"), action: go).keyboardShortcut(.defaultAction).disabled(m.running)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

/// Fon ishini to'xtatish belgisi (oqimlararo xavfsiz)
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var on = false
    func set() { lock.lock(); on = true; lock.unlock() }
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return on }
}

@MainActor
enum HEICWindow {
    private static var win: NSWindow?

    static func show(_ urls: [URL], on parent: NSWindow?, done: @escaping () -> Void) {
        let m = HEICModel(urls)
        // Har oyna o'zini yopadi: ikkinchi marta ochilganda birinchisining tugmasi yangisini yopib qo'ymaydi
        var mine: NSWindow?
        let shut = { SheetHost.close(mine); if win === mine { win = nil }; mine = nil }
        let v = HEICView(m: m, close: { m.cancel(); shut() }, go: { m.run { shut(); done() } })
        mine = SheetHost.present(v, on: parent, size: CGSize(width: 440, height: 270))
        win = mine
    }
}
