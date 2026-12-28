import AppKit

// MARK: - Ulangan disklar (fleshka, tashqi disk, tarmoq)

struct VolumeInfo: Identifiable, Hashable {
    let url: URL
    let name: String
    let isRoot: Bool
    let isEjectable: Bool
    let fsType: String
    let total: Int64
    let free: Int64
    var id: URL { url }
}

@MainActor
final class Volumes: ObservableObject {
    static let shared = Volumes()
    @Published private(set) var list: [VolumeInfo] = []
    private var tokens: [NSObjectProtocol] = []

    init() {
        refresh()
        let nc = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            tokens.append(nc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            })
        }
    }

    private var refreshing = false, again = false
    private var scanStart = Date.distantPast
    private var scanGen = 0

    /// Disklarni asosiy oqimdan tashqarida o'qiydi (sekin/uyquda disk oynani qotirmasin)
    func refresh() {
        // Osilib qolgan (o'lik tarmoq disk) skanerni 20 soniyadan keyin tashlab yuboramiz
        if refreshing && Date().timeIntervalSince(scanStart) < 20 { again = true; return }
        refreshing = true
        scanStart = Date()
        scanGen += 1
        let gen = scanGen
        DispatchQueue.global(qos: .utility).async {
            let out = Volumes.scan()
            DispatchQueue.main.async {
                guard gen == self.scanGen else { return }
                self.list = out
                self.refreshing = false
                if self.again { self.again = false; self.refresh() }
            }
        }
    }

    nonisolated private static func scan() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeLocalizedNameKey, .volumeIsRootFileSystemKey, .volumeIsEjectableKey,
                                      .volumeIsRemovableKey, .volumeIsBrowsableKey, .volumeTotalCapacityKey,
                                      .volumeAvailableCapacityKey, .volumeIsInternalKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        var out: [VolumeInfo] = []
        for u in urls {
            guard let v = try? u.resourceValues(forKeys: Set(keys)) else { continue }
            if v.volumeIsBrowsable == false { continue }
            let root = v.volumeIsRootFileSystem ?? (u.path == "/")
            let ejectable = (v.volumeIsEjectable ?? false) || (v.volumeIsRemovable ?? false) || (!root && !(v.volumeIsInternal ?? true))
            let fs = FSInfo.type(u)
            var free = Int64(v.volumeAvailableCapacity ?? 0)
            // "Muhim foydalanish" hajmi sekin — faqat tizim diski uchun
            if root, let imp = try? u.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage { free = imp }
            out.append(VolumeInfo(url: u, name: v.volumeLocalizedName ?? v.volumeName ?? u.lastPathComponent, isRoot: root,
                                  isEjectable: ejectable || fs == "smbfs", fsType: fs,
                                  total: Int64(v.volumeTotalCapacity ?? 0), free: free))
        }
        out.sort { a, b in a.isRoot != b.isRoot ? a.isRoot : a.name.localizedStandardCompare(b.name) == .orderedAscending }
        return out
    }

    /// Joylashuv qaysi diskda
    func volume(of u: URL) -> VolumeInfo? {
        let p = u.standardizedFileURL.path
        return list.filter { p == $0.url.path || p.hasPrefix($0.url.path == "/" ? "/" : $0.url.path + "/") }
            .max { $0.url.path.count < $1.url.path.count }
    }

    // MARK: Chiqarish

    func eject(_ v: VolumeInfo) {
        let u = v.url
        // O'zimizning nusxalash ishimiz shu diskda ketayotgan bo'lsa — chiqarmaymiz (majburan chiqarish fayllarni buzadi)
        let busy = FileOps.shared.jobs.contains { j in
            (j.state == .running || j.state == .waiting) && ([j.dest] + j.sources).contains { self.volume(of: $0)?.url == u }
        }
        if busy {
            Toast.show(T("«\(v.name)» band", "“\(v.name)” is busy", "«\(v.name)» занят"),
                       T("Nusxalaş tugaşini kuting yoki uni bekor qiling", "Wait for the copy to finish, or cancel it", "Дождитесь конца копирования или отмените его"),
                       icon: "exclamationmark.triangle.fill", color: Theme.amber)
            return
        }
        let clean = FilesPrefs.cleanDrives && ["msdos", "exfat"].contains(v.fsType)
        DispatchQueue.global(qos: .userInitiated).async {
            if clean { Volumes.cleanJunk(u) }
            var failure: Error?
            do { try NSWorkspace.shared.unmountAndEjectDevice(at: u) } catch { failure = error }
            guard failure != nil else {
                DispatchQueue.main.async { Toast.show(T("«\(v.name)» çiqarildi", "“\(v.name)” ejected", "«\(v.name)» извлечён"), nil, icon: "eject.fill", color: Theme.green) }
                return
            }
            let users = Volumes.usersOf(u)
            DispatchQueue.main.async { Volumes.shared.askBusy(v, users: users) }
        }
    }

    struct Hog: Identifiable { let id: Int32; let name: String; let app: NSRunningApplication? }

    private func askBusy(_ v: VolumeInfo, users: [Hog]) {
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = T("«\(v.name)» çiqarilmadi", "“\(v.name)” can’t be ejected", "«\(v.name)» нельзя извлечь")
        if users.isEmpty {
            a.informativeText = T("Disk band. Qaysi dastur işlatayotganini aniqlab bölmadi.", "The disk is busy. Couldn’t tell which app is using it.", "Диск занят. Не удалось определить, какая программа его использует.")
        } else {
            a.informativeText = T("Quyidagi dasturlar işlatyapti:\n", "These apps are using it:\n", "Диск используют:\n") + users.map { "• " + $0.name }.joined(separator: "\n")
        }
        if users.contains(where: { $0.app != nil }) { a.addButton(withTitle: T("Dasturlarni yopib çiqariş", "Quit Apps & Eject", "Закрыть программы и извлечь")) }
        a.addButton(withTitle: T("Majburan çiqariş", "Force Eject", "Извлечь принудительно"))
        a.addButton(withTitle: T("Bekor", "Cancel", "Отмена"))
        for b in a.buttons { b.keyEquivalent = "" }
        a.buttons.last?.keyEquivalent = "\r"
        let r = a.runModal()
        let hasQuit = users.contains(where: { $0.app != nil })
        let first = NSApplication.ModalResponse.alertFirstButtonReturn, second = NSApplication.ModalResponse.alertSecondButtonReturn
        if hasQuit && r == first {
            for h in users { h.app?.terminate() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { self.eject(v) }
        } else if (hasQuit && r == second) || (!hasQuit && r == first) {
            DispatchQueue.global(qos: .userInitiated).async {
                Volumes.run("/usr/sbin/diskutil", ["unmountDisk", "force", v.url.path])
                DispatchQueue.main.async { self.refresh() }
            }
        }
    }

    // MARK: Yordamchilar

    /// lsof orqali diskni ishlatayotgan jarayonlar
    nonisolated static func usersOf(_ u: URL) -> [Hog] {
        guard let out = run("/usr/sbin/lsof", ["-F", "pc", "+f", "--", u.path]) else { return [] }
        var seen = Set<Int32>()
        var res: [Hog] = []
        var pid: Int32 = 0
        for line in out.split(separator: "\n") {
            guard let f = line.first else { continue }
            let rest = String(line.dropFirst())
            if f == "p" { pid = Int32(rest) ?? 0 }
            else if f == "c", pid > 0, !seen.contains(pid) {
                seen.insert(pid)
                if pid == ProcessInfo.processInfo.processIdentifier { continue }
                let app = NSRunningApplication(processIdentifier: pid)
                let isGUI = app?.activationPolicy == .regular
                res.append(Hog(id: pid, name: app?.localizedName ?? rest, app: isGUI ? app : nil))
            }
        }
        return res
    }

    /// Windows fleshkasidagi `._*` va `.DS_Store` axlatini tozalash
    nonisolated static func cleanJunk(_ u: URL) {
        run("/usr/bin/find", [u.path, "(", "-name", "._*", "-o", "-name", ".DS_Store", ")", "-type", "f", "-delete"])
    }

    @discardableResult
    nonisolated static func run(_ exe: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    static func openDiskUtility() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Disk Utility.app"))
    }
}
