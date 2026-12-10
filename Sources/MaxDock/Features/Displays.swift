import SwiftUI
import AppKit
import IOKit
import CoreGraphics

// MARK: - Ekran yorqinligi (Lunar / MonitorControl o'rniga)
// Apple ekranlari — DisplayServices; boshqa tashqi monitorlar — DDC/CI (IOAVService, Apple Silicon).

@MainActor
final class DisplaysModel: NSObject, ObservableObject, NSPopoverDelegate {
    static let shared = DisplaysModel()

    struct Screen: Identifiable {
        let id: CGDirectDisplayID
        let name: String
        let builtIn: Bool
        let apple: Bool           // DisplayServices bilan boshqariladi
        var ddc: AnyObject?       // IOAVService
        var brightness: Double    // 0…1
        var contrast: Double?
        var volume: Double?
    }

    @Published var screens: [Screen] = []
    @Published var sync: Bool { didSet { d.set(sync, forKey: "disp.sync") } }
    @Published var keys: Bool { didSet { d.set(keys, forKey: "disp.keys"); updateTap() } }
    @Published var sunset: Bool { didSet { d.set(sunset, forKey: "disp.sunset") } }
    @Published var preset: String = ""

    private let d = UserDefaults.standard
    private var item: NSStatusItem?
    private let popover = NSPopover()
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var timer: Timer?
    private var lastAuto = ""
    private var writeWork: [CGDirectDisplayID: DispatchWorkItem] = [:]

    private override init() {
        sync = UserDefaults.standard.object(forKey: "disp.sync") as? Bool ?? true
        keys = UserDefaults.standard.object(forKey: "disp.keys") as? Bool ?? true
        sunset = UserDefaults.standard.object(forKey: "disp.sunset") as? Bool ?? false
        super.init()
    }

    static let presets: [(id: String, value: Double)] = [("day", 0.85), ("evening", 0.45), ("movie", 0.25)]
    static func presetTitle(_ id: String) -> String {
        switch id {
        case "day": return T("Kunduzi", "Day", "День")
        case "evening": return T("Keçqurun", "Evening", "Вечер")
        default: return T("Kino", "Movie", "Кино")
        }
    }

    func start() {
        // Qayta chaqirilsa (masalan, ruxsat berilgach) — klaviatura kuzatuvini yangilaymiz
        guard item == nil else { if tap == nil { updateTap() }; return }
        MenuBarHider.placeNew("maxdock.displays")
        let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        it.autosaveName = "maxdock.displays"
        let img = NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: nil)
        img?.isTemplate = true
        it.button?.image = img
        it.button?.target = self
        it.button?.action = #selector(toggle)
        item = it
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        refresh()
        updateTap()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let t = Timer(timeInterval: 60, repeats: true) { _ in Task { @MainActor in DisplaysModel.shared.autoSunset() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if let it = item { NSStatusBar.system.removeStatusItem(it) }
        item = nil
        removeTap()
        NotificationCenter.default.removeObserver(self, name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func screensChanged() { refresh() }

    @objc private func toggle() {
        guard let b = item?.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        refresh()
        let hc = NSHostingController(rootView: DisplaysPopover().environment(\.colorScheme, .dark).langDirection())
        hc.sizingOptions = .preferredContentSize
        popover.contentViewController = hc
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
    }

    // MARK: Ekranlar

    private var refreshGen = 0

    /// Avval saqlangan qiymatlar darhol ko'rsatiladi; monitordan haqiqiy qiymat fonda o'qiladi
    func refresh() {
        var services = DDC.externalServices()
        var out: [Screen] = []
        for s in NSScreen.screens {
            guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            let builtIn = CGDisplayIsBuiltin(id) != 0
            let apple = DisplayServicesAPI.canChange(id)
            var sc = Screen(id: id, name: s.localizedName, builtIn: builtIn, apple: apple, ddc: nil,
                            brightness: Double(DisplayServicesAPI.get(id) ?? 0.7), contrast: nil, volume: nil)
            if !apple && !builtIn, let svc = DDC.take(for: id, from: &services) {
                sc.ddc = svc
                sc.brightness = savedLevel(id, "b") ?? 0.6
                sc.contrast = savedLevel(id, "c") ?? 0.75
                sc.volume = savedLevel(id, "v") ?? 0.3
            }
            out.append(sc)
        }
        screens = out
        refreshGen += 1
        let gen = refreshGen
        let targets = out.compactMap { s in s.ddc.map { (s.id, $0) } }
        guard !targets.isEmpty else { return }
        Task.detached(priority: .userInitiated) {
            var vals: [(CGDirectDisplayID, Double?, Double?)] = []
            for (id, svc) in targets {
                let b = DDC.read(svc, vcp: 0x10).flatMap { $0.1 > 0 ? Double($0.0) / Double($0.1) : nil }
                let c = DDC.read(svc, vcp: 0x12).flatMap { $0.1 > 0 ? Double($0.0) / Double($0.1) : nil }
                vals.append((id, b, c))
            }
            await MainActor.run {
                let m = DisplaysModel.shared
                guard m.refreshGen == gen else { return }
                for (id, b, c) in vals {
                    guard let i = m.screens.firstIndex(where: { $0.id == id }) else { continue }
                    if let b { m.screens[i].brightness = b }
                    if let c { m.screens[i].contrast = c }
                }
            }
        }
    }

    private func savedLevel(_ id: CGDirectDisplayID, _ k: String) -> Double? {
        d.object(forKey: "disp.\(id).\(k)") as? Double
    }

    var canControl: Bool { screens.contains { $0.apple || $0.ddc != nil } }

    func setBrightness(_ v: Double, for id: CGDirectDisplayID, propagate: Bool = true) {
        let v = min(1, max(0, v))
        guard let i = screens.firstIndex(where: { $0.id == id }) else { return }
        screens[i].brightness = v
        write(screens[i], vcp: 0x10, value: v)
        if propagate && sync {
            for j in screens.indices where screens[j].id != id && (screens[j].apple || screens[j].ddc != nil) {
                screens[j].brightness = v
                write(screens[j], vcp: 0x10, value: v)
            }
        }
    }

    func setContrast(_ v: Double, for id: CGDirectDisplayID) {
        guard let i = screens.firstIndex(where: { $0.id == id }) else { return }
        screens[i].contrast = v
        write(screens[i], vcp: 0x12, value: v)
    }

    func setVolume(_ v: Double, for id: CGDirectDisplayID) {
        guard let i = screens.firstIndex(where: { $0.id == id }) else { return }
        screens[i].volume = v
        write(screens[i], vcp: 0x62, value: v)
    }

    /// Slayder tez harakatlanganda monitorni bosib yubormaslik uchun — 60 ms kechiktirib yozamiz
    private func write(_ s: Screen, vcp: UInt8, value: Double) {
        let key: String = vcp == 0x10 ? "b" : (vcp == 0x12 ? "c" : "v")
        d.set(value, forKey: "disp.\(s.id).\(key)")
        if s.apple && vcp == 0x10 { DisplayServicesAPI.set(s.id, Float(value)); return }
        guard let svc = s.ddc else { return }
        let wid = s.id &+ CGDirectDisplayID(vcp) &* 1_000_003
        writeWork[wid]?.cancel()
        let w = DispatchWorkItem { DDC.write(svc, vcp: vcp, value: UInt16((value * 100).rounded())) }
        writeWork[wid] = w
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.06, execute: w)
    }

    func apply(preset id: String) {
        guard let v = Self.presets.first(where: { $0.id == id })?.value else { return }
        preset = id
        for s in screens where s.apple || s.ddc != nil { setBrightness(v, for: s.id, propagate: false) }
    }

    func step(_ delta: Double) {
        // Ichki ekran bo'lsa — macOS o'zi boshqaradi; biz faqat tashqilarni
        // Apple ekranlarini macOS o'zi o'zgartiradi — faqat DDC monitorlar
        let targets = screens.filter { !$0.builtIn && !$0.apple && $0.ddc != nil }
        guard !targets.isEmpty else { return }
        for s in targets { setBrightness(s.brightness + delta, for: s.id, propagate: false) }
        if let s = screens.first(where: { $0.id == targets[0].id }) {
            Toast.show(T("Yorqinlik", "Brightness", "Яркость"), "\(s.name) — \(Int((s.brightness * 100).rounded()))%",
                       icon: "sun.max.fill", color: Theme.amber, seconds: 1.2)
        }
    }

    // MARK: Quyosh botishi (Toshkent/Samarqand vaqt mintaqasi bo'yicha)

    private func autoSunset() {
        guard sunset else { return }
        let (rise, set) = Sun.times(for: Date())
        let now = Date()
        let key = (now >= set || now < rise) ? "evening" : "day"
        let stamp = key + DateFormatter.localizedString(from: now, dateStyle: .short, timeStyle: .none)
        guard stamp != lastAuto else { return }
        lastAuto = stamp
        apply(preset: key)
    }

    // MARK: Yorqinlik tugmalari (F1/F2) — tashqi monitorni ham

    private func updateTap() {
        removeTap()
        guard keys, item != nil, Perms.accessibility else { return }
        let mask = CGEventMask(1 << 14)   // NSSystemDefined
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                        eventsOfInterest: mask, callback: { _, type, event, _ in
            if type.rawValue == 0xFFFFFFFE || type.rawValue == 0xFFFFFFFF {
                Task { @MainActor in DisplaysModel.shared.reenableTap() }
                return Unmanaged.passUnretained(event)
            }
            if type.rawValue == 14, let e = NSEvent(cgEvent: event), e.subtype.rawValue == 8 {
                let code = (e.data1 & 0xFFFF0000) >> 16
                let down = ((e.data1 & 0xFF00) >> 8) == 0xA
                if down && (code == 2 || code == 3) {
                    Task { @MainActor in DisplaysModel.shared.step(code == 2 ? 0.0625 : -0.0625) }
                }
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: nil) else { return }
        tap = t
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        tapSource = src
        CGEvent.tapEnable(tap: t, enable: true)
    }

    /// Tizim tapni o'chirib qo'ysa (timeout) — qayta yoqamiz
    func reenableTap() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
    }

    private func removeTap() {
        if let s = tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false); CFMachPortInvalidate(t) }
        tap = nil; tapSource = nil
    }
}

// MARK: - DisplayServices (Apple ekranlari)

enum DisplayServicesAPI {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CanFn = @convention(c) (CGDirectDisplayID) -> Bool

    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getF: GetFn? = handle.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: GetFn.self) }
    private static let setF: SetFn? = handle.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: SetFn.self) }
    private static let canF: CanFn? = handle.flatMap { dlsym($0, "DisplayServicesCanChangeBrightness") }.map { unsafeBitCast($0, to: CanFn.self) }

    static func canChange(_ id: CGDirectDisplayID) -> Bool { canF?(id) ?? false }
    static func get(_ id: CGDirectDisplayID) -> Float? {
        var v: Float = 0
        guard let g = getF, g(id, &v) == 0 else { return nil }
        return v
    }
    static func set(_ id: CGDirectDisplayID, _ v: Float) { _ = setF?(id, v) }
}

// MARK: - DDC/CI (Apple Silicon, IOAVService)

enum DDC {
    private typealias CreateFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<AnyObject>?
    private typealias I2CFn = @convention(c) (AnyObject, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private static let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
    private static let create: CreateFn? = handle.flatMap { dlsym($0, "IOAVServiceCreateWithService") }.map { unsafeBitCast($0, to: CreateFn.self) }
    private static let writeI2C: I2CFn? = handle.flatMap { dlsym($0, "IOAVServiceWriteI2C") }.map { unsafeBitCast($0, to: I2CFn.self) }
    private static let readI2C: I2CFn? = handle.flatMap { dlsym($0, "IOAVServiceReadI2C") }.map { unsafeBitCast($0, to: I2CFn.self) }
    private static let lock = NSLock()

    struct Service {
        let svc: AnyObject
        let product: Int?       // EDID ProductID
        let serial: Int?        // EDID SerialNumber
    }

    /// Tashqi ekranlarning AV xizmatlari. IORegistry'ni tartib bilan aylanib, har bir
    /// DCPAVServiceProxy'ni o'zidan oldingi ekran ma'lumotiga (DisplayAttributes) bog'laymiz.
    static func externalServices() -> [Service] {
        guard let create else { return [] }
        var it: io_iterator_t = 0
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        guard IORegistryEntryCreateIterator(root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &it) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(it) }
        var out: [Service] = []
        var lastProduct: Int?, lastSerial: Int?
        while case let e = IOIteratorNext(it), e != 0 {
            defer { IOObjectRelease(e) }
            if let attrs = IORegistryEntryCreateCFProperty(e, "DisplayAttributes" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
               let p = attrs["ProductAttributes"] as? [String: Any] {
                lastProduct = p["ProductID"] as? Int
                lastSerial = p["SerialNumber"] as? Int
            }
            var cls = [CChar](repeating: 0, count: 128)
            IOObjectGetClass(e, &cls)
            guard String(cString: cls) == "DCPAVServiceProxy" else { continue }
            let loc = IORegistryEntryCreateCFProperty(e, "Location" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
            if loc == "External", let svc = create(kCFAllocatorDefault, e)?.takeRetainedValue() {
                out.append(Service(svc: svc, product: lastProduct, serial: lastSerial))
            }
        }
        return out
    }

    /// Ekranga mos xizmatni EDID bo'yicha tanlaydi (topilmasa — navbatdagisi)
    static func take(for id: CGDirectDisplayID, from list: inout [Service]) -> AnyObject? {
        let model = Int(CGDisplayModelNumber(id)), serial = Int(CGDisplaySerialNumber(id))
        if let i = list.firstIndex(where: { $0.product == model && ($0.serial == nil || serial == 0 || $0.serial == serial) }) {
            return list.remove(at: i).svc
        }
        if let i = list.firstIndex(where: { $0.product == nil }) { return list.remove(at: i).svc }
        return list.isEmpty ? nil : list.removeFirst().svc
    }

    static func write(_ svc: AnyObject, vcp: UInt8, value: UInt16) {
        guard let writeI2C else { return }
        lock.lock(); defer { lock.unlock() }
        var data: [UInt8] = [0x84, 0x03, vcp, UInt8(value >> 8), UInt8(value & 0xFF), 0]
        data[5] = 0x6E ^ 0x51 ^ data[0] ^ data[1] ^ data[2] ^ data[3] ^ data[4]
        for _ in 0..<2 {   // ba'zi monitorlar birinchisini e'tiborsiz qoldiradi
            _ = data.withUnsafeMutableBytes { writeI2C(svc, 0x37, 0x51, $0.baseAddress!, 6) }
            usleep(10_000)
        }
    }

    /// (joriy, maksimal) yoki nil
    static func read(_ svc: AnyObject, vcp: UInt8) -> (UInt16, UInt16)? {
        guard let writeI2C, let readI2C else { return nil }
        lock.lock(); defer { lock.unlock() }
        var req: [UInt8] = [0x82, 0x01, vcp, 0]
        req[3] = 0x6E ^ 0x51 ^ req[0] ^ req[1] ^ req[2]
        guard req.withUnsafeMutableBytes({ writeI2C(svc, 0x37, 0x51, $0.baseAddress!, 4) }) == kIOReturnSuccess else { return nil }
        usleep(40_000)
        var buf = [UInt8](repeating: 0, count: 12)
        guard buf.withUnsafeMutableBytes({ readI2C(svc, 0x37, 0x51, $0.baseAddress!, 12) }) == kIOReturnSuccess,
              buf[2] == 0x02, buf[4] == vcp else { return nil }
        return (UInt16(buf[8]) << 8 | UInt16(buf[9]), UInt16(buf[6]) << 8 | UInt16(buf[7]))
    }
}

// MARK: - Quyosh chiqishi/botishi (NOAA soddalashtirilgan)

enum Sun {
    static var coords: (Double, Double) {
        switch TimeZone.current.identifier {
        case "Asia/Tashkent": return (41.31, 69.24)
        case "Asia/Samarkand": return (39.65, 66.96)
        case "Asia/Almaty", "Asia/Qostanay": return (43.24, 76.89)
        case "Europe/Moscow": return (55.75, 37.62)
        case "Europe/Istanbul": return (41.01, 28.98)
        default:
            let lon = Double(TimeZone.current.secondsFromGMT()) / 3600 * 15
            return (40, lon)
        }
    }

    static func times(for date: Date) -> (Date, Date) {
        let (lat, lon) = coords
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let n = Double(cal.ordinality(of: .day, in: .year, for: date) ?? 180)
        let decl = 23.44 * sin((360.0 / 365.0 * (n - 81)) * .pi / 180)
        let cosH = (sin(-0.833 * .pi / 180) - sin(lat * .pi / 180) * sin(decl * .pi / 180)) / (cos(lat * .pi / 180) * cos(decl * .pi / 180))
        let h = acos(max(-1, min(1, cosH))) * 180 / .pi
        let b = 360.0 / 365.0 * (n - 81) * .pi / 180
        let eot = 9.87 * sin(2 * b) - 7.53 * cos(b) - 1.5 * sin(b)          // daqiqa
        let noonUTC = 720 - 4 * lon - eot                                     // daqiqa (UTC)
        let day0 = cal.startOfDay(for: date)
        return (day0.addingTimeInterval((noonUTC - 4 * h) * 60), day0.addingTimeInterval((noonUTC + 4 * h) * 60))
    }
}

// MARK: - Popover

struct DisplaysPopover: View {
    @ObservedObject var m = DisplaysModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Badge(icon: "sun.max.fill", color: Theme.amber, size: 30)
                Text(T("Ekranlar", "Displays", "Экраны")).font(.system(size: 17, weight: .bold))
                Spacer()
                Button { m.sync.toggle() } label: { Chip(title: (m.sync ? "✓ " : "") + T("Birga", "Linked", "Вместе"), on: m.sync) }.buttonStyle(.plain)
            }
            if !m.canControl {
                Text(T("Bu ekranlarni boşqarib bölmadi. Monitor menyusida DDC/CI yoqilganini tekşiring.",
                       "Couldn't control these displays. Check that DDC/CI is on in the monitor's menu.",
                       "Не удалось управлять экранами. Проверьте, что в меню монитора включён DDC/CI."))
                    .font(.system(size: 12.5)).card(14, radius: 16)
            }
            ForEach(m.screens) { s in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Image(systemName: s.builtIn ? "laptopcomputer" : "display").font(.system(size: 15))
                        Text(s.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        Spacer()
                        Text(s.builtIn ? T("Içki", "Built-in", "Встроенный") : (s.apple ? "Apple" : (s.ddc != nil ? "DDC" : "—")))
                            .font(.system(size: 12)).foregroundStyle(Theme.muted)
                    }
                    if s.apple || s.ddc != nil {
                        slider("sun.max", T("Yorqinlik", "Brightness", "Яркость"), s.brightness) { m.setBrightness($0, for: s.id) }
                        if let c = s.contrast { slider("circle.lefthalf.filled", T("Kontrast", "Contrast", "Контраст"), c) { m.setContrast($0, for: s.id) } }
                        if let v = s.volume { slider("speaker.wave.2", T("Ovoz", "Volume", "Громкость"), v) { m.setVolume($0, for: s.id) } }
                    } else {
                        Text(T("Boşqarib bölmaydi", "Not controllable", "Не управляется")).font(.system(size: 12)).foregroundStyle(Theme.muted)
                    }
                }.card(14, radius: 16)
            }
            HStack(spacing: 8) {
                ForEach(DisplaysModel.presets, id: \.id) { p in
                    Button { m.apply(preset: p.id) } label: { Chip(title: DisplaysModel.presetTitle(p.id), on: m.preset == p.id) }.buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .frame(width: 420)
        .background(Color(hex: 0x17191E))
    }

    func slider(_ icon: String, _ label: String, _ value: Double, set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 18)
            Text(label).font(.system(size: 13)).frame(width: 92, alignment: .leading)
            Slider(value: Binding(get: { value }, set: set), in: 0...1).tint(.white)
            Text("\(Int((value * 100).rounded()))%").font(.system(size: 12.5)).monospacedDigit().frame(width: 40, alignment: .trailing)
        }
    }
}

struct DisplaysSettings: View {
    @ObservedObject var m = DisplaysModel.shared
    var body: some View {
        SettingsGroup {
            SettingRow(title: T("Klaviatura tugmalari taşqi monitorni ham boşqaradi", "Brightness keys control external monitors too",
                                "Клавиши яркости управляют и внешними мониторами"),
                       sub: T("F1/F2 tugmalari · Accessibility kerak", "F1/F2 keys · needs Accessibility", "Клавиши F1/F2 · нужен Универсальный доступ")) {
                Toggle("", isOn: $m.keys).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
            }
            SettingRow(title: T("Barça ekranlar birga özgaradi", "Change all displays together", "Менять все экраны вместе")) {
                Toggle("", isOn: $m.sync).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
            }
            SettingRow(title: T("Quyoş botişi bilan avtomatik pasaytiriş", "Dim automatically at sunset", "Приглушать на закате"),
                       sub: T("Vaqt mintaqangiz böyiça", "Based on your time zone", "По вашему часовому поясу"), last: true) {
                Toggle("", isOn: $m.sunset).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
            }
        }
    }
}
