import SwiftUI
import AppKit

// MARK: - NTFS disklarga yozish (Tuxera o'rnini bosadi)
// Ishlash tartibi: Apple NTFS'ni faqat o'qiydi. Disk "faqat o'qish" bo'lib ulansa, ntfs-3g (fuse-t orqali)
// bilan yozish rejimida qayta ulanadi. Drayver bir marta o'rnatiladi.

struct NTFSVolume: Identifiable, Equatable {
    var id: String { device }
    let name: String
    let path: String
    let device: String
    let writable: Bool
}

@MainActor
final class NTFSManager: ObservableObject {
    static let shared = NTFSManager()

    @Published private(set) var volumes: [NTFSVolume] = []
    @Published var busy = false
    @Published var message: String?
    @Published var isError = false
    @Published var failure: Failure?
    @Published var lastLog = ""

    enum Failure: Equatable { case dirty(NTFSVolume), hibernated(NTFSVolume), other }
    @Published var ready = NTFSManager.driverReady

    @AppStorage("ntfs.auto") var auto = false

    private var started = false
    private var attempted: Set<String> = []
    private var ownMounts: Set<String> = []   // o'zimiz yozish rejimida ulagan disklar (nom)

    var readOnly: [NTFSVolume] { volumes.filter { !$0.writable } }

    // MARK: Drayver

    nonisolated static var ntfs3gPath: String? {
        ["/usr/local/bin/ntfs-3g", "/opt/homebrew/bin/ntfs-3g", "/usr/local/sbin/ntfs-3g", "/opt/homebrew/sbin/ntfs-3g"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// ntfsfix (dirty bayrog'ini tozalash) — ntfs-3g bilan bir papkada
    nonisolated static var ntfsfixPath: String? {
        guard let b = ntfs3gPath else { return nil }
        let p = (b as NSString).deletingLastPathComponent + "/ntfsfix"
        return FileManager.default.isExecutableFile(atPath: p) ? p : nil
    }

    nonisolated static var fuseFound: Bool {
        let fm = FileManager.default
        return ["/usr/local/lib/libfuse-t.dylib", "/Library/Filesystems/macfuse.fs", "/Library/Application Support/fuse-t",
                "/Applications/fuse-t.app", "/usr/local/lib/libfuse.2.dylib"].contains { fm.fileExists(atPath: $0) }
    }

    nonisolated static var driverReady: Bool { ntfs3gPath != nil && fuseFound }

    // MARK: Ishga tushirish

    func start() {
        guard !started else { refresh(); return }
        started = true
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.mounted() }
        }
        nc.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        refresh()
    }

    func stop() { /* kuzatuvchi yengil — o'chirish shart emas */ }

    private func mounted() {
        refresh()
        guard Module.ntfs.isOn, auto, ready, !busy else { return }
        if let v = readOnly.first(where: { !attempted.contains($0.device) }) { enableWrite(v) }
    }

    // MARK: Disklar ro'yxati

    func refresh() {
        ready = Self.driverReady
        var list: [NTFSVolume] = []
        let n = getfsstat(nil, 0, MNT_NOWAIT)
        if n > 0 {
            let buf = UnsafeMutablePointer<statfs>.allocate(capacity: Int(n))
            buf.initialize(repeating: statfs(), count: Int(n))
            defer { buf.deallocate() }
            let got = getfsstat(buf, Int32(MemoryLayout<statfs>.stride * Int(n)), MNT_NOWAIT)
            for i in 0..<Int(max(got, 0)) {
                let s = buf[i]
                let fs = Self.cstr(s.f_fstypename)
                let on = Self.cstr(s.f_mntonname)
                let from = Self.cstr(s.f_mntfromname)
                let name = (on as NSString).lastPathComponent
                if fs == "ntfs" {
                    let ro = (s.f_flags & UInt32(MNT_RDONLY)) != 0
                    list.append(NTFSVolume(name: name, path: on, device: from, writable: !ro))
                } else if ownMounts.contains(name), on.hasPrefix("/Volumes/") {
                    list.append(NTFSVolume(name: name, path: on, device: from.isEmpty ? name : from, writable: true))
                }
            }
        }
        let live = Set(list.map(\.device))
        attempted = attempted.filter { live.contains($0) }
        ownMounts = ownMounts.filter { n in list.contains { $0.name == n } }
        if list != volumes { volumes = list }
    }

    nonisolated private static func cstr<T>(_ t: T) -> String {
        var t = t
        return withUnsafePointer(to: &t) {
            $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<T>.size) { String(cString: $0) }
        }
    }

    // MARK: Yozishni yoqish

    func enableWrite(_ v: NTFSVolume, forceHibernated: Bool = false) {
        guard !busy else { return }
        guard let bin = Self.ntfs3gPath, ready else {
            say(T("Avval drayverni örnating", "Install the driver first", "Сначала установите драйвер"), error: true)
            return
        }
        busy = true
        message = nil
        failure = nil
        attempted.insert(v.device)
        let name = v.name, dev = v.device
        Task.detached {
            let log = NSTemporaryDirectory() + "maxdock-ntfs.log"
            let mp = "/Volumes/" + name
            let q = NTFSManager.q
            let extra = forceHibernated ? " -o remove_hiberfile" : ""
            let mount = "\(q(bin)) \(q(dev)) \(q(mp)) -o local -o allow_other -o auto_xattr -o volname=\(q(name))\(extra) >> \(q(log)) 2>&1"
            let plain = "\(q(bin)) \(q(dev)) \(q(mp)) -o volname=\(q(name))\(extra) >> \(q(log)) 2>&1"
            // Muvaffaqiyatsiz bo'lsa — disk yo'qolib qolmasin: oddiy (faqat o'qish) rejimda qaytariladi
            let sh = ": > \(q(log)); /usr/sbin/diskutil unmount \(q(dev)) >> \(q(log)) 2>&1 && /bin/mkdir -p \(q(mp)) && ( \(mount) || \(plain) ) || { /bin/rmdir \(q(mp)) 2>/dev/null; /usr/sbin/diskutil mount \(q(dev)) >> \(q(log)) 2>&1; exit 1; }"
            let r = NTFSManager.admin(sh)
            let tail = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
            await MainActor.run { NTFSManager.shared.finish(volume: v, code: r.code, output: r.output + "\n" + tail) }
        }
    }

    func enableAll() { if let v = readOnly.first { enableWrite(v) } }

    private func finish(volume v: NTFSVolume, code: Int32, output: String) {
        busy = false
        lastLog = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if code == 0 {
            ownMounts.insert(v.name)
            say(T("“\(v.name)” diskiga yoziş yoqildi", "Writing enabled for “\(v.name)”", "Запись включена для «\(v.name)»"), error: false)
        } else {
            let o = output.lowercased()
            if o.contains("-128") || o.contains("user canceled") {
                message = nil
                lastLog = ""
            } else if o.contains("hibernat") || o.contains("fast restart") || o.contains("fast start") {
                failure = .hibernated(v)
                say(T("Windows diskni uyqu holatida qoldirgan (Fast Startup). Windowsʼda töliq öçirib (Şut down) yana ulang, yoki pastdagi tugma bilan baribir ulang.",
                      "Windows left this drive in a hibernated state (Fast Startup). Shut Windows down fully and plug it in again, or use the button below to mount anyway.",
                      "Windows оставил диск в спящем состоянии (быстрый запуск). Полностью выключите Windows и подключите снова либо смонтируйте принудительно кнопкой ниже."), error: true)
            } else if o.contains("unclean") || o.contains("dirty") || o.contains("inconsistent") || o.contains("chkdsk") {
                failure = .dirty(v)
                say(T("Windows diskni toza öçirmagan. «Tuzatiş» tugmasi diskni tekşirib, yozişga tayyorlaydi.",
                      "Windows didn't shut this drive down cleanly. “Repair” checks the drive and makes it writable.",
                      "Windows не закрыл диск корректно. Кнопка «Исправить» проверит диск и подготовит его к записи."), error: true)
            } else {
                failure = .other
                say(T("Yozişni yoqib bölmadi. Disk bandmi yoki drayver töğri örnatilganini tekşiring. Xato matnini nusxalab oling.",
                      "Couldn't enable writing. Check that the drive isn't busy and the driver is installed correctly. You can copy the error text.",
                      "Не удалось включить запись. Проверьте, что диск не занят и драйвер установлен. Можно скопировать текст ошибки."), error: true)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.refresh() }
        refresh()
    }

    /// Windows "dirty" bayrog'ini tozalaydi (ntfsfix) va diskni qayta ulaydi
    func repair(_ v: NTFSVolume) {
        guard !busy, let fix = Self.ntfsfixPath else {
            say(T("ntfsfix topilmadi — drayverni qayta örnating", "ntfsfix not found — reinstall the driver", "ntfsfix не найден — переустановите драйвер"), error: true)
            return
        }
        busy = true
        message = nil
        failure = nil
        let dev = v.device
        Task.detached {
            let log = NSTemporaryDirectory() + "maxdock-ntfs.log"
            let q = NTFSManager.q
            let sh = ": > \(q(log)); /usr/sbin/diskutil unmount \(q(dev)) >> \(q(log)) 2>&1; \(q(fix)) -d \(q(dev)) >> \(q(log)) 2>&1; rc=$?; /usr/sbin/diskutil mount \(q(dev)) >> \(q(log)) 2>&1; exit $rc"
            let r = NTFSManager.admin(sh)
            let tail = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
            await MainActor.run { NTFSManager.shared.repaired(volume: v, code: r.code, output: r.output + "\n" + tail) }
        }
    }

    private func repaired(volume v: NTFSVolume, code: Int32, output: String) {
        busy = false
        lastLog = output.trimmingCharacters(in: .whitespacesAndNewlines)
        refresh()
        if code == 0 {
            // Tuzatilgach, yozish rejimini darrov yoqamiz
            attempted.remove(v.device)
            if let fresh = volumes.first(where: { $0.device == v.device && !$0.writable }) { enableWrite(fresh) }
            else { say(T("Disk tekşirildi", "Drive checked", "Диск проверен"), error: false) }
        } else {
            let o = output.lowercased()
            if o.contains("-128") || o.contains("user canceled") { message = nil; lastLog = "" }
            else { failure = .other; say(T("Diskni tuzatib bölmadi. Windowsʼda çkdsk bilan tekşirib köring.", "Couldn't repair the drive. Try running chkdsk in Windows.", "Не удалось исправить диск. Запустите chkdsk в Windows."), error: true) }
        }
    }

    /// Uyqudagi (Fast Startup) diskni baribir ulash — Windowsʼning saqlangan holati o'chadi
    func forceMount(_ v: NTFSVolume) {
        let alert = NSAlert()
        alert.messageText = T("Baribir ulaşmi?", "Mount anyway?", "Смонтировать принудительно?")
        alert.informativeText = T("Windows uyqu holatida saqlagan maʼlumot öçadi: Windowsʼda saqlanmagan işlar yöqolişi mumkin. Fayllaringiz özgarmaydi.",
                                  "The saved Windows hibernation state will be discarded: unsaved work in Windows may be lost. Your files are not changed.",
                                  "Сохранённое состояние гибернации Windows будет удалено: несохранённая работа в Windows может пропасть. Файлы не изменятся.")
        alert.addButton(withTitle: T("Ulaş", "Mount", "Смонтировать"))
        alert.addButton(withTitle: T("Bekor", "Cancel", "Отмена"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { enableWrite(v, forceHibernated: true) }
    }

    func copyLog() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lastLog.isEmpty ? "—" : lastLog, forType: .string)
    }

    func eject(_ v: NTFSVolume) {
        let url = URL(fileURLWithPath: v.path)
        do { try NSWorkspace.shared.unmountAndEjectDevice(at: url) }
        catch { say(T("Çiqarib bölmadi: disk band", "Couldn't eject: the drive is busy", "Не удалось извлечь: диск занят"), error: true) }
        refresh()
    }

    private func say(_ s: String, error: Bool) { message = s; isError = error }

    // MARK: Drayverni o'rnatish (Terminalda)

    func installDriver() {
        let script = """
        #!/bin/zsh
        clear
        echo "Max Dock — NTFS drayveri (ntfs-3g + fuse-t) o'rnatilmoqda"
        if ! command -v brew >/dev/null 2>&1; then
          echo ""
          echo "Homebrew topilmadi. Avval https://brew.sh dan o'rnating, so'ng yana urinib ko'ring."
          read -k 1 "?Yopish uchun istalgan tugma..."
          exit 1
        fi
        set -e
        sudo mkdir -p /usr/local/include
        brew tap macos-fuse-t/homebrew-cask
        brew install fuse-t git automake autoconf libtool libgcrypt pkg-config gnutls
        WORK="$(mktemp -d)"
        cd "$WORK"
        git clone https://github.com/macos-fuse-t/ntfs-3g
        cd ntfs-3g
        export CPPFLAGS="-I/usr/local/include/fuse"
        export LDFLAGS="-L/usr/local/lib -lfuse-t -Wl,-rpath,/usr/local/lib"
        ./autogen.sh
        ./configure --prefix=/usr/local --exec-prefix=/usr/local --with-fuse=external --sbindir=/usr/local/bin --bindir=/usr/local/bin
        make -j"$(sysctl -n hw.ncpu)"
        sudo make install
        echo ""
        echo "Tayyor. Agar macOS fuse-t uchun ruxsat so'rasa — Tizim sozlamalarida ruxsat bering."
        read -k 1 "?Yopish uchun istalgan tugma..."
        """
        let url = URL(fileURLWithPath: NSTemporaryDirectory() + "maxdock-ntfs-install.command")
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            NSWorkspace.shared.open(url)
        } catch {
            say(T("Örnatiş faylini yaratib bölmadi", "Couldn't create the installer", "Не удалось создать установщик"), error: true)
        }
    }

    // MARK: Yordamchilar

    nonisolated static func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Administrator parolini so'rab buyruq bajaradi (Touch ID ham ishlaydi)
    nonisolated static func admin(_ sh: String) -> (code: Int32, output: String) {
        let esc = sh.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", "do shell script \"\(esc)\" with administrator privileges"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, "\(error)") }
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }
}

// MARK: - Sozlamalar sahifasi

struct NTFSSettings: View {
    @ObservedObject var m = NTFSManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(text: T("DRAYVER", "DRIVER", "ДРАЙВЕР"))
            SettingsGroup {
                if m.ready {
                    SettingRow(title: "ntfs-3g + fuse-t",
                               sub: T("Drayver topildi — NTFS diskka yoziş tayyor", "Driver found — ready to write to NTFS drives",
                                      "Драйвер найден — запись на NTFS готова"), last: true) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(Theme.toggle)
                    }
                } else {
                    SettingRow(title: T("Drayver örnatilmagan", "Driver not installed", "Драйвер не установлен"),
                               sub: T("Bir martalik örnatiş: Terminal oçiladi, ntfs-3g va fuse-t qurilib örnatiladi. Homebrew kerak.",
                                      "One-time setup: Terminal opens and installs ntfs-3g with fuse-t. Needs Homebrew.",
                                      "Разовая установка: откроется Терминал и поставит ntfs-3g с fuse-t. Нужен Homebrew."), last: true) {
                        Button(T("Örnatiş", "Install", "Установить")) { m.installDriver() }.buttonStyle(AccentButtonStyle())
                    }
                }
            }
            Button(T("Tekşirib köriş", "Check again", "Проверить снова")) { m.refresh() }
                .buttonStyle(GhostButtonStyle())

            SectionTitle(text: T("DISKLAR", "DRIVES", "ДИСКИ"))
            SettingsGroup {
                if m.volumes.isEmpty {
                    SettingRow(title: T("NTFS disk ulanmagan", "No NTFS drives connected", "NTFS-диски не подключены"),
                               sub: T("Windows formatidagi fleşka yoki diskni ulang", "Plug in a Windows-formatted flash drive or disk",
                                      "Подключите флешку или диск в формате Windows"), last: true) { EmptyView() }
                }
                ForEach(Array(m.volumes.enumerated()), id: \.element.id) { i, v in
                    SettingRow(title: v.name,
                               sub: v.writable ? T("Yozişg yoniq", "Writable", "Запись включена")
                                               : T("Faqat öqiş", "Read-only", "Только чтение"),
                               last: i == m.volumes.count - 1) {
                        HStack(spacing: 8) {
                            if !v.writable {
                                Button(T("Yozişni yoqiş", "Enable writing", "Включить запись")) { m.enableWrite(v) }
                                    .buttonStyle(AccentButtonStyle()).disabled(m.busy || !m.ready)
                            }
                            Button(T("Çiqariş", "Eject", "Извлечь")) { m.eject(v) }.buttonStyle(GhostButtonStyle())
                        }
                    }
                }
            }
            if let msg = m.message {
                Text(msg).font(.system(size: 12.5)).foregroundStyle(m.isError ? Theme.coral : Theme.toggle)
                    .padding(.leading, 6).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    switch m.failure {
                    case .dirty(let v)?:
                        Button(T("Tuzatiş", "Repair", "Исправить")) { m.repair(v) }.buttonStyle(AccentButtonStyle()).disabled(m.busy)
                    case .hibernated(let v)?:
                        Button(T("Baribir ulaş", "Mount anyway", "Принудительно")) { m.forceMount(v) }.buttonStyle(AccentButtonStyle()).disabled(m.busy)
                    default: EmptyView()
                    }
                    if m.isError && !m.lastLog.isEmpty {
                        Button(T("Xatoni nusxalaş", "Copy error", "Копировать ошибку")) { m.copyLog() }.buttonStyle(GhostButtonStyle())
                    }
                }.padding(.leading, 6)
            }

            SectionTitle(text: T("AVTOMATIK", "AUTOMATIC", "АВТОМАТИЧЕСКИ"))
            SettingsGroup {
                SettingRow(title: T("Ulanganda yozişni özi yoqsin", "Enable writing on plug-in", "Включать запись при подключении"),
                           sub: T("NTFS disk ulanişi bilan parol (yoki Touch ID) söraladi",
                                  "Asks for your password (or Touch ID) when an NTFS drive is plugged in",
                                  "При подключении NTFS-диска запросит пароль (или Touch ID)"), last: true) {
                    Toggle("", isOn: $m.auto).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
            }
            Text(T("Eslatma: Windowsʼda diskni «Xavfsiz çiqariş» bilan öçiring va Fast Startupʼni öçiring — bölmasa disk faqat öqiş bölib qoladi.",
                   "Tip: eject drives safely in Windows and turn off Fast Startup, otherwise the drive stays read-only.",
                   "Совет: безопасно извлекайте диски в Windows и отключите быстрый запуск — иначе диск останется только для чтения."))
                .font(.system(size: 11.5)).foregroundStyle(Theme.muted).padding(.leading, 6)
        }
        .onAppear { m.start() }
    }
}
