import SwiftUI
import AppKit
import Darwin

// MARK: - Tizim monitori (iStat Menus o'rniga): protsessor, xotira, tarmoq, harorat, disk

@MainActor
final class SystemMonitor: NSObject, ObservableObject, NSPopoverDelegate {
    static let shared = SystemMonitor()

    // Ko'rsatkichlar
    @Published var cpu: Double = 0                 // 0…1
    @Published var cores: [Double] = []
    @Published var cpuHistory: [Double] = []
    @Published var memUsed: Double = 0             // bayt
    @Published var memTotal: Double = Double(ProcessInfo.processInfo.physicalMemory)
    @Published var memCompressed: Double = 0
    @Published var netIn: Double = 0               // bayt/s
    @Published var netOut: Double = 0
    @Published var netHistory: [Double] = []
    @Published var temp: Double?                   // °C
    @Published var disks: [(name: String, free: Int64, total: Int64)] = []
    @Published var top: [(name: String, pct: Double, bundle: String?)] = []
    @Published var uptime: TimeInterval = 0

    // Sozlamalar (menyu panelida nima ko'rinadi)
    @Published var showCPU: Bool { didSet { save("mon.cpu", showCPU) } }
    @Published var showRAM: Bool { didSet { save("mon.ram", showRAM) } }
    @Published var showNet: Bool { didSet { save("mon.net", showNet) } }
    @Published var showTemp: Bool { didSet { save("mon.temp", showTemp) } }
    @Published var showDisk: Bool { didSet { save("mon.disk", showDisk) } }
    @Published var alertHighCPU: Bool { didSet { save("mon.alert", alertHighCPU) } }

    let perfCores = SystemMonitor.sysctlInt("hw.perflevel0.logicalcpu")
    let effCores = SystemMonitor.sysctlInt("hw.perflevel1.logicalcpu")

    private var item: NSStatusItem?
    private let popover = NSPopover()
    private var timer: Timer?
    private var prevTicks: [[UInt32]] = []
    private var prevNet: (UInt64, UInt64, Date)?
    private var prevProc: [pid_t: UInt64] = [:]
    private var prevProcAt = Date()
    private var highSince: Date?
    private var alerted = false
    private var tick = 0
    private lazy var thermal = Thermal()

    private override init() {
        let d = UserDefaults.standard
        func b(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) as? Bool ?? def }
        showCPU = b("mon.cpu", true); showRAM = b("mon.ram", true); showNet = b("mon.net", true)
        showTemp = b("mon.temp", true); showDisk = b("mon.disk", false); alertHighCPU = b("mon.alert", true)
        super.init()
    }

    private func save(_ k: String, _ v: Bool) { UserDefaults.standard.set(v, forKey: k); renderTitle() }

    func start() {
        guard item == nil else { return }
        MenuBarHider.placeNew("maxdock.monitor")
        let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        it.autosaveName = "maxdock.monitor"
        it.button?.target = self
        it.button?.action = #selector(toggle)
        item = it
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        sample()
        let t = Timer(timeInterval: 2, repeats: true) { _ in Task { @MainActor in SystemMonitor.shared.sample() } }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if let it = item { NSStatusBar.system.removeStatusItem(it) }
        item = nil
        popover.performClose(nil)
    }

    @objc private func toggle() {
        guard let b = item?.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        let hc = NSHostingController(rootView: MonitorPopover().environment(\.colorScheme, .dark).langDirection())
        hc.sizingOptions = .preferredContentSize
        popover.contentViewController = hc
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        sampleProcesses()
        sampleDisks()
    }

    // MARK: O'lchash

    func sample() {
        tick += 1
        sampleCPU()
        sampleMemory()
        sampleNetwork()
        if tick % 5 == 1 {
            temp = thermal.read()
            if showDisk || popover.isShown { sampleDisks() }
        }
        if popover.isShown || alertHighCPU { sampleProcesses() }
        uptime = ProcessInfo.processInfo.systemUptime
        checkAlert()
        renderTitle()
    }

    private func sampleCPU() {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return }
        defer { vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)) }
        var now: [[UInt32]] = []
        for i in 0..<Int(count) {
            let base = i * Int(CPU_STATE_MAX)
            now.append((0..<Int(CPU_STATE_MAX)).map { UInt32(bitPattern: info[base + $0]) })
        }
        if prevTicks.count == now.count {
            var per: [Double] = []
            var busyAll = 0.0, totalAll = 0.0
            for (a, b) in zip(now, prevTicks) {
                let d = zip(a, b).map { Double($0 &- $1) }
                let total = d.reduce(0, +)
                let idle = d[Int(CPU_STATE_IDLE)]
                per.append(total > 0 ? (total - idle) / total : 0)
                busyAll += total - idle; totalAll += total
            }
            cores = per
            cpu = totalAll > 0 ? busyAll / totalAll : 0
            cpuHistory = Array((cpuHistory + [cpu]).suffix(60))
        }
        prevTicks = now
    }

    private func sampleMemory() {
        var stats = vm_statistics64()
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &size) }
        }
        guard r == KERN_SUCCESS else { return }
        let page = Double(vm_kernel_page_size)
        let app = Double(stats.internal_page_count) - Double(stats.purgeable_count)
        memUsed = (app + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
        memCompressed = Double(stats.compressor_page_count) * page
    }

    private func sampleNetwork() {
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0, let first = ifap else { return }
        defer { freeifaddrs(ifap) }
        var inB: UInt64 = 0, outB: UInt64 = 0
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = p {
            let ifa = cur.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK), let data = ifa.ifa_data,
               let name = String(validatingUTF8: ifa.ifa_name), name.hasPrefix("en"),   // faqat Wi-Fi/Ethernet (VPN ikki marta sanalmasin)
               (ifa.ifa_flags & UInt32(IFF_UP)) != 0 {
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                inB += UInt64(d.ifi_ibytes); outB += UInt64(d.ifi_obytes)
            }
            p = ifa.ifa_next
        }
        let now = Date()
        if let (pi, po, pt) = prevNet {
            let dt = max(0.5, now.timeIntervalSince(pt))
            // 32-bit hisoblagich aylanib ketsa — shu o'lchovni tashlaymiz
            if inB >= pi && outB >= po {
                netIn = Double(inB - pi) / dt
                netOut = Double(outB - po) / dt
                netHistory = Array((netHistory + [netIn]).suffix(60))
            }
        }
        prevNet = (inB, outB, now)
    }

    private var diskBusy = false

    /// Fonda: faqat mahalliy disklar (tarmoq disklari osilib qolmasin)
    private func sampleDisks() {
        guard !diskBusy else { return }
        diskBusy = true
        Task.detached(priority: .utility) {
            let keys: [URLResourceKey] = [.volumeNameKey, .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey,
                                          .volumeIsBrowsableKey, .volumeIsLocalKey]
            let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsLocalKey], options: [.skipHiddenVolumes]) ?? []
            var out: [(name: String, free: Int64, total: Int64)] = []
            for u in urls {
                guard (try? u.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) == true,
                      let v = try? u.resourceValues(forKeys: Set(keys)), v.volumeIsBrowsable != false,
                      let total = v.volumeTotalCapacity, total > 1_000_000_000 else { continue }
                out.append((name: v.volumeName ?? u.lastPathComponent, free: v.volumeAvailableCapacityForImportantUsage ?? 0, total: Int64(total)))
            }
            await MainActor.run {
                SystemMonitor.shared.disks = out
                SystemMonitor.shared.diskBusy = false
            }
        }
    }

    private func sampleProcesses() {
        let now = Date()
        let dt = now.timeIntervalSince(prevProcAt)
        guard dt > 1 || prevProc.isEmpty else { return }
        var tb = mach_timebase_info_data_t(); mach_timebase_info(&tb)
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return }
        var pids = [pid_t](repeating: 0, count: Int(n) + 32)
        let got = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        var next: [pid_t: UInt64] = [:]
        var rows: [(pid_t, Double)] = []
        for pid in pids.prefix(Int(max(0, got))) where pid > 0 {
            var ri = rusage_info_v2()
            let ok = withUnsafeMutablePointer(to: &ri) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
            }
            guard ok == 0 else { continue }
            let t = (ri.ri_user_time + ri.ri_system_time) * UInt64(tb.numer) / UInt64(max(1, tb.denom))
            next[pid] = t
            if let p = prevProc[pid], t >= p, dt > 0 {
                rows.append((pid, Double(t - p) / (dt * 1e9) * 100))
            }
        }
        prevProc = next
        prevProcAt = now
        top = rows.sorted { $0.1 > $1.1 }.prefix(3).map { row -> (name: String, pct: Double, bundle: String?) in
            let pid = row.0, pct = row.1
            let app = NSRunningApplication(processIdentifier: pid)
            var buf = [CChar](repeating: 0, count: 256)
            proc_name(pid, &buf, UInt32(buf.count))
            return (name: app?.localizedName ?? String(cString: buf), pct: pct, bundle: app?.bundleIdentifier)
        }
    }

    private func checkAlert() {
        guard alertHighCPU else { highSince = nil; return }
        if cpu > 0.9 {
            if highSince == nil { highSince = Date() }
            if !alerted, let s = highSince, Date().timeIntervalSince(s) > 60 {
                alerted = true
                let who = top.first.map { "\($0.name) — \(Int($0.pct))%" } ?? ""
                Toast.show(T("Protsessor 90% dan oşdi", "CPU above 90%", "Процессор выше 90%"), who,
                           icon: "flame.fill", color: Theme.coral, seconds: 6)
            }
        } else {
            highSince = nil
            if cpu < 0.6 { alerted = false }
        }
    }

    private func renderTitle() {
        guard let b = item?.button else { return }
        var parts: [String] = []
        if showCPU { parts.append("CPU \(Int(cpu * 100))%") }
        if showRAM { parts.append("RAM \(Int(memUsed / max(1, memTotal) * 100))%") }
        if showNet { parts.append("↓\(Self.rate(netIn))") }
        if showTemp, let t = temp { parts.append("\(Int(t.rounded()))°") }
        if showDisk, let d = disks.first { parts.append(Self.bytes(d.free)) }
        if parts.isEmpty { parts = ["CPU"] }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        b.attributedTitle = NSAttributedString(string: parts.joined(separator: "  "), attributes: [.font: font])
    }

    // MARK: Yordamchilar

    static func sysctlInt(_ name: String) -> Int {
        var v: Int32 = 0; var s = MemoryLayout<Int32>.size
        return sysctlbyname(name, &v, &s, nil, 0) == 0 ? Int(v) : 0
    }

    static func rate(_ bps: Double) -> String {
        if bps >= 1_000_000 { return String(format: "%.1f MB/s", bps / 1_000_000) }
        if bps >= 1_000 { return String(format: "%.0f KB/s", bps / 1_000) }
        return "0 KB/s"
    }

    static func bytes(_ b: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
    }
}

// MARK: - Harorat (Apple Silicon: IOHIDEventSystem orqali)

final class Thermal {
    private typealias CreateFn = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias SetMatchingFn = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias CopyServicesFn = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias CopyPropFn = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?
    private typealias CopyEventFn = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias FloatFn = @convention(c) (AnyObject, Int32) -> Double

    private var client: AnyObject?
    private var copyServices: CopyServicesFn?
    private var copyProp: CopyPropFn?
    private var copyEvent: CopyEventFn?
    private var floatValue: FloatFn?

    init() {
        guard let h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else { return }
        func sym<T>(_ n: String, _ t: T.Type) -> T? { dlsym(h, n).map { unsafeBitCast($0, to: t) } }
        guard let create = sym("IOHIDEventSystemClientCreate", CreateFn.self),
              let setMatching = sym("IOHIDEventSystemClientSetMatching", SetMatchingFn.self) else { return }
        copyServices = sym("IOHIDEventSystemClientCopyServices", CopyServicesFn.self)
        copyProp = sym("IOHIDServiceClientCopyProperty", CopyPropFn.self)
        copyEvent = sym("IOHIDServiceClientCopyEvent", CopyEventFn.self)
        floatValue = sym("IOHIDEventGetFloatValue", FloatFn.self)
        guard let c = create(kCFAllocatorDefault)?.takeRetainedValue() else { return }
        // PrimaryUsagePage 0xff00, PrimaryUsage 5 — harorat datchiklari
        let match = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary
        _ = setMatching(c, match)
        client = c
    }

    /// Protsessor kristalining o'rtacha harorati (°C); topilmasa nil
    func read() -> Double? {
        guard let client, let copyServices, let copyProp, let copyEvent, let floatValue,
              let arr = copyServices(client)?.takeRetainedValue() as? [AnyObject] else { return nil }
        var die: [Double] = [], all: [Double] = []
        for s in arr {
            let name = (copyProp(s, "Product" as CFString)?.takeRetainedValue() as? String) ?? ""
            guard let ev = copyEvent(s, 15, 0, 0)?.takeRetainedValue() else { continue }
            let v = floatValue(ev, 15 << 16)
            guard v > 10, v < 130 else { continue }
            all.append(v)
            if name.contains("tdie") || name.contains("MTR") || name.contains("SOC") { die.append(v) }
        }
        let src = die.isEmpty ? all : die
        guard !src.isEmpty else { return nil }
        return src.reduce(0, +) / Double(src.count)
    }
}

// MARK: - Popover

struct MonitorPopover: View {
    @ObservedObject var m = SystemMonitor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Badge(icon: "cpu", color: Theme.green, size: 30)
                Text(T("Tizim", "System", "Система")).font(.system(size: 17, weight: .bold))
                Spacer()
                Text(MacName.value).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            // Protsessor
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    label(T("PROTSESSOR", "PROCESSOR", "ПРОЦЕССОР"))
                    Spacer()
                    Text("\(Int(m.cpu * 100))%").font(.system(size: 20, weight: .bold)).monospacedDigit()
                }
                Spark(values: m.cpuHistory, color: Color(hex: 0x34D399)).frame(height: 46)
                HStack(spacing: 4) {
                    ForEach(Array(m.cores.enumerated()), id: \.offset) { i, v in
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 3).fill(Theme.cardHi)
                            RoundedRectangle(cornerRadius: 3).fill(i < m.effCores ? Color(hex: 0x60A5FA) : Color(hex: 0x34D399))
                                .frame(height: max(2, 40 * v))
                        }.frame(height: 40)
                    }
                }
                if m.perfCores + m.effCores > 0 {
                    Text(T("\(m.perfCores) unumli · \(m.effCores) tejamkor yadro", "\(m.perfCores) performance · \(m.effCores) efficiency cores",
                           "\(m.perfCores) производительных · \(m.effCores) энергоэффективных ядер"))
                        .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                }
            }.card(14, radius: 18)

            HStack(spacing: 10) {
                stat(T("XOTIRA", "MEMORY", "ПАМЯТЬ"), SystemMonitor.bytes(Int64(m.memUsed)),
                     T("\(SystemMonitor.bytes(Int64(m.memTotal))) dan", "of \(SystemMonitor.bytes(Int64(m.memTotal)))", "из \(SystemMonitor.bytes(Int64(m.memTotal)))")) {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.cardHi)
                            Capsule().fill(Theme.amber).frame(width: g.size.width * min(1, m.memUsed / max(1, m.memTotal)))
                        }
                    }.frame(height: 6)
                }
                stat(T("HARORAT", "TEMPERATURE", "ТЕМПЕРАТУРА"), m.temp.map { "\(Int($0.rounded()))°" } ?? "—",
                     T("protsessor", "processor", "процессор")) { EmptyView() }
            }
            HStack(spacing: 10) {
                stat(T("TARMOQ", "NETWORK", "СЕТЬ"), "↓ " + SystemMonitor.rate(m.netIn), "↑ " + SystemMonitor.rate(m.netOut)) {
                    Spark(values: m.netHistory, color: Color(hex: 0x60A5FA)).frame(height: 26)
                }
                stat(T("DISK", "DISK", "ДИСК"), m.disks.first.map { SystemMonitor.bytes($0.free) } ?? "—",
                     m.disks.dropFirst().map { "\($0.name): \(SystemMonitor.bytes($0.free))" }.joined(separator: " · ")
                        .ifEmpty(T("böş", "free", "свободно"))) { EmptyView() }
            }
            if !m.top.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    label(T("KO'P ISHLATAYOTGANLAR", "TOP PROCESSES", "БОЛЬШЕ ВСЕГО НАГРУЖАЮТ"))
                    ForEach(Array(m.top.enumerated()), id: \.offset) { _, p in
                        HStack(spacing: 10) {
                            AppIconView(bundleID: p.bundle, size: 20)
                            Text(p.name).font(.system(size: 13)).lineLimit(1)
                            Spacer()
                            Text("\(Int(p.pct.rounded()))%").font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.muted)
                        }
                    }
                }.card(14, radius: 18)
            }
        }
        .padding(16)
        .frame(width: 440)
        .background(Color(hex: 0x17191E))
    }

    func label(_ t: String) -> some View {
        Text(t).font(.system(size: 11, weight: .semibold)).tracking(0.4).foregroundStyle(Theme.muted)
    }

    func stat<Extra: View>(_ t: String, _ v: String, _ sub: String, @ViewBuilder extra: () -> Extra) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            label(t)
            Text(v).font(.system(size: 20, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(sub).font(.system(size: 11.5)).foregroundStyle(Theme.muted).lineLimit(1)
            extra()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(14, radius: 18)
    }
}

/// Kichik chiziqli grafik
struct Spark: View {
    let values: [Double]
    let color: Color
    var body: some View {
        GeometryReader { g in
            let vs = values.isEmpty ? [0, 0] : (values.count == 1 ? values + values : values)
            let peak = vs.max() ?? 0
            let mx = peak <= 1 ? 1.0 : peak
            let pts = vs.enumerated().map { i, v in
                CGPoint(x: g.size.width * CGFloat(i) / CGFloat(vs.count - 1), y: g.size.height * (1 - CGFloat(v / max(mx, 0.0001))))
            }
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: g.size.height))
                    pts.forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: g.size.width, y: g.size.height))
                }.fill(color.opacity(0.25))
                Path { p in
                    p.addLines(pts)
                }.stroke(color, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            }
        }
    }
}

extension String {
    func ifEmpty(_ alt: String) -> String { isEmpty ? alt : self }
}

// MARK: - Sozlamalar

struct MonitorSettings: View {
    @ObservedObject var m = SystemMonitor.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(text: T("MENYU PANELIDA", "IN THE MENU BAR", "В СТРОКЕ МЕНЮ"))
            SettingsGroup {
                SettingRow(title: T("Protsessor", "Processor", "Процессор")) { tg($m.showCPU) }
                SettingRow(title: T("Xotira", "Memory", "Память")) { tg($m.showRAM) }
                SettingRow(title: T("Tarmoq tezligi", "Network speed", "Скорость сети")) { tg($m.showNet) }
                SettingRow(title: T("Harorat", "Temperature", "Температура")) { tg($m.showTemp) }
                SettingRow(title: T("Diskdagi böş joy", "Free disk space", "Свободно на диске"), last: true) { tg($m.showDisk) }
            }
            SettingsGroup {
                SettingRow(title: T("Protsessor 90% dan oşsa ogohlantiriş", "Warn when CPU stays above 90%", "Предупреждать, если процессор выше 90%"),
                           sub: T("Qaysi dastur sabab bölganini aytadi", "Tells you which app is the cause", "Покажет, какое приложение виновато"), last: true) {
                    tg($m.alertHighCPU)
                }
            }
        }
    }
    func tg(_ b: Binding<Bool>) -> some View { Toggle("", isOn: b).toggleStyle(.switch).labelsHidden().tint(Theme.toggle) }
}
