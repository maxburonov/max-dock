import Foundation

/// Arxiv ichini papka kabi ko'rish — macOS'ning o'z bsdtar'i orqali (zip, rar, 7z, tar, iso...)
final class ArchiveIndex {
    struct Entry { let path: String; let isDir: Bool; let size: Int64?; let date: Date? }

    let url: URL
    let entries: [Entry]
    /// Windows'da yaratilgan zip uchun to'g'ri kodlash (masalan CP866)
    let charset: String?

    static let exts: Set<String> = ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz", "lzma", "cpio", "iso", "cab", "lha", "lzh", "xar", "jar", "apk"]
    static func isArchive(_ u: URL) -> Bool { exts.contains(u.pathExtension.lowercased()) }

    private static var cache: [URL: (Date, ArchiveIndex)] = [:]
    private static let lock = NSLock()

    private init(url: URL, entries: [Entry], charset: String?) { self.url = url; self.entries = entries; self.charset = charset }

    static func load(_ u: URL) -> ArchiveIndex? {
        let mdate = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        lock.lock()
        if let c = cache[u], c.0 == mdate { lock.unlock(); return c.1 }
        lock.unlock()
        // 1) oddiy (UTF-8). Nomlar buzuq chiqsa — Windows kodlashlari bilan qayta
        var best: (lines: [String], cs: String?)?
        for cs in [nil, "CP866", "CP1251", "CP437"] as [String?] {
            guard let out = run(u, list: true, charset: cs) else { continue }
            let lines = out.split(separator: "\n").map(String.init)
            if best == nil { best = (lines, cs) }
            if !lines.contains(where: looksBroken) { best = (lines, cs); break }
        }
        guard let b = best else { return nil }
        let idx = ArchiveIndex(url: u, entries: parse(b.lines), charset: b.cs)
        lock.lock(); cache[u] = (mdate, idx); lock.unlock()
        return idx
    }

    private static func looksBroken(_ s: String) -> Bool {
        s.contains("\u{FFFD}") || s.range(of: #"\\[0-7]{3}"#, options: .regularExpression) != nil || s.contains("╨") || s.contains("Ð")
    }

    private static let re = try! NSRegularExpression(pattern: #"^(\S+)\s+\d+\s+\S+\s+\S+\s+(\d+)\s+(\w{3})\s+(\d+)\s+(\d{1,2}:\d{2}|\d{4})\s+(.*)$"#)

    private static func parse(_ lines: [String]) -> [Entry] {
        let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX")
        var out: [Entry] = []
        let year = Calendar.current.component(.year, from: Date())
        for l in lines {
            let ns = l as NSString
            if let m = re.firstMatch(in: l, range: NSRange(location: 0, length: ns.length)) {
                let mode = ns.substring(with: m.range(at: 1))
                var name = ns.substring(with: m.range(at: 6))
                if let r = name.range(of: " -> ") { name = String(name[..<r.lowerBound]) }
                let isDir = mode.hasPrefix("d") || name.hasSuffix("/")
                let size = Int64(ns.substring(with: m.range(at: 2)))
                let mon = ns.substring(with: m.range(at: 3)), day = ns.substring(with: m.range(at: 4)), ty = ns.substring(with: m.range(at: 5))
                var date: Date?
                if ty.contains(":") { df.dateFormat = "MMM d yyyy HH:mm"; date = df.date(from: "\(mon) \(day) \(year) \(ty)") }
                else { df.dateFormat = "MMM d yyyy"; date = df.date(from: "\(mon) \(day) \(ty)") }
                out.append(Entry(path: name.trimmingCharacters(in: CharacterSet(charactersIn: "/")), isDir: isDir, size: isDir ? nil : size, date: date))
            } else if !l.isEmpty {
                out.append(Entry(path: l.trimmingCharacters(in: CharacterSet(charactersIn: "/")), isDir: l.hasSuffix("/"), size: nil, date: nil))
            }
        }
        return out.filter { !$0.path.isEmpty && !$0.path.hasPrefix("__MACOSX") }
    }

    /// Ichki papkadagi elementlar (yashirin papkalar ham hisobga olinadi)
    func children(of dir: String) -> [FileItem] {
        let prefix = dir.isEmpty ? "" : dir + "/"
        var seen: [String: FileItem] = [:]
        for e in entries where e.path.hasPrefix(prefix) && e.path != dir {
            let rest = String(e.path.dropFirst(prefix.count))
            guard let first = rest.split(separator: "/").first.map(String.init) else { continue }
            let isLeaf = !rest.contains("/")
            let full = prefix + first
            let dirLike = isLeaf ? e.isDir : true
            if seen[first] != nil && !isLeaf { continue }
            let fake = URL(fileURLWithPath: url.path + "/" + full)
            seen[first] = FileItem(url: fake, name: first, isDir: dirLike, isPackage: false, size: dirLike ? nil : e.size,
                                   modified: isLeaf ? e.date : nil,
                                   kind: dirLike ? T("Papka", "Folder", "Папка") : ((first as NSString).pathExtension.uppercased() + " " + T("fayl", "file", "файл")),
                                   isHidden: first.hasPrefix("."), archivePath: full)
        }
        return Array(seen.values)
    }

    /// Ichki element(lar)ni chiqarish. Bo'sh ro'yxat — hammasi.
    @discardableResult
    func extract(_ inner: [String], to dest: URL) -> Bool {
        if inner.isEmpty { return ArchiveIndex.run(url, list: false, charset: charset, dest: dest, items: [], strip: 0) != nil }
        var ok = true
        for p in inner {
            let depth = p.split(separator: "/").count - 1
            if ArchiveIndex.run(url, list: false, charset: charset, dest: dest, items: [p], strip: depth) == nil { ok = false }
        }
        return ok
    }

    @discardableResult
    private static func run(_ u: URL, list: Bool, charset: String?, dest: URL? = nil, items: [String] = [], strip: Int = 0) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        var args = [list ? "-tvf" : "-xkf", u.path]   // -k: mavjud fayllar ustiga yozilmaydi
        if let cs = charset { args += ["--options", "hdrcharset=\(cs)"] }
        if let d = dest { args += ["-C", d.path] }
        if strip > 0 { args += ["--strip-components", "\(strip)"] }
        if !items.isEmpty {
            // bsdtar nomlarni andoza deb o'qiydi: [ ] * ? \ belgilarini himoyalaymiz
            func esc(_ s: String) -> String { var o = ""; for c in s { if "[]*?\\".contains(c) { o.append("\\") }; o.append(c) }; return o }
            args += ["--"] + items.map(esc)
        }
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["LANG"] = "en_US.UTF-8"; env["LC_ALL"] = "en_US.UTF-8"
        p.environment = env
        let out = Pipe(); p.standardOutput = out; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return list && !data.isEmpty ? String(decoding: data, as: UTF8.self) : nil }
        return String(decoding: data, as: UTF8.self)
    }
}
