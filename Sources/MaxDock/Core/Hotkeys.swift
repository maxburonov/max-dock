import AppKit
import Carbon.HIToolbox

// MARK: - Tugma birikmasi

struct Hotkey: Equatable, Codable, Hashable {
    var keyCode: UInt32
    var mods: UInt32   // Carbon: cmdKey | shiftKey | optionKey | controlKey

    static let cmd = UInt32(cmdKey), shift = UInt32(shiftKey), opt = UInt32(optionKey), ctrl = UInt32(controlKey)

    init(_ keyCode: Int, _ mods: UInt32) {
        self.keyCode = UInt32(keyCode)
        self.mods = mods
    }

    var display: String {
        var s = ""
        if mods & Hotkey.ctrl != 0 { s += "⌃" }
        if mods & Hotkey.opt != 0 { s += "⌥" }
        if mods & Hotkey.shift != 0 { s += "⇧" }
        if mods & Hotkey.cmd != 0 { s += "⌘" }
        return s + Hotkey.keyName(Int(keyCode))
    }

    /// Saqlash uchun: "kod,mods"
    var storage: String { "\(keyCode),\(mods)" }

    init?(storage: String) {
        let p = storage.split(separator: ",").compactMap { UInt32($0) }
        guard p.count == 2 else { return nil }
        keyCode = p[0]
        mods = p[1]
    }

    static func carbonMods(_ f: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if f.contains(.command) { m |= cmd }
        if f.contains(.shift) { m |= shift }
        if f.contains(.option) { m |= opt }
        if f.contains(.control) { m |= ctrl }
        return m
    }

    static func from(event e: NSEvent) -> Hotkey? {
        let m = carbonMods(e.modifierFlags)
        let code = Int(e.keyCode)
        // Faqat modifikatorli birikmalar (F-tugmalar bundan mustasno)
        let isF = fKeys[code] != nil
        guard m != 0 || isF else { return nil }
        return Hotkey(code, m)
    }

    static let fKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    static let names: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E", kVK_ANSI_F: "F",
        kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
        kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R",
        kVK_ANSI_S: "S", kVK_ANSI_T: "T", kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
        kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4",
        kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_Space: "Space", kVK_Tab: "⇥", kVK_Return: "↩", kVK_Escape: "⎋", kVK_Delete: "⌫",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
        kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".",
        kVK_ANSI_Slash: "/", kVK_ANSI_Backslash: "\\", kVK_ANSI_Grave: "`",
    ]

    static func keyName(_ code: Int) -> String {
        names[code] ?? fKeys[code] ?? "#\(code)"
    }
}

// MARK: - Ilova bo'ylab tugmalar ro'yxati (standart qiymatlar bilan)

enum HK: String, CaseIterable, Identifiable {
    case launcher, clipCopy, clipHistory, clipPlain, ocr, translate, mic, convert
    case snapLeft, snapRight, snapTop, snapBottom, snapMax, snapCenter
    case snapTL, snapTR, snapBL, snapBR, snapThirdL, snapThirdC, snapThirdR, snapRestore
    case altTab, altTabBack
    case shelf, menuBarShow, files, youtube

    var id: String { rawValue }

    var defaultKey: Hotkey? {
        let c = Hotkey.cmd, s = Hotkey.shift, o = Hotkey.opt, k = Hotkey.ctrl
        switch self {
        case .launcher: return Hotkey(kVK_Space, o)
        case .clipCopy: return Hotkey(kVK_ANSI_C, c | s)
        case .clipHistory: return Hotkey(kVK_ANSI_V, c | s)
        case .clipPlain: return Hotkey(kVK_ANSI_V, c | o | s)
        case .ocr: return Hotkey(kVK_ANSI_2, c | s)
        case .translate: return Hotkey(kVK_ANSI_T, k | o)
        case .mic: return Hotkey(kVK_ANSI_M, c | s)
        case .convert: return Hotkey(kVK_ANSI_K, c | s)
        case .snapLeft: return Hotkey(kVK_LeftArrow, k | o)
        case .snapRight: return Hotkey(kVK_RightArrow, k | o)
        case .snapTop: return Hotkey(kVK_UpArrow, k | o)
        case .snapBottom: return Hotkey(kVK_DownArrow, k | o)
        case .snapMax: return Hotkey(kVK_Return, k | o)
        case .snapCenter: return Hotkey(kVK_ANSI_C, k | o)
        case .snapTL: return Hotkey(kVK_ANSI_U, k | o)
        case .snapTR: return Hotkey(kVK_ANSI_I, k | o)
        case .snapBL: return Hotkey(kVK_ANSI_J, k | o)
        case .snapBR: return Hotkey(kVK_ANSI_K, k | o)
        case .snapThirdL: return Hotkey(kVK_ANSI_D, k | o)
        case .snapThirdC: return Hotkey(kVK_ANSI_F, k | o)
        case .snapThirdR: return Hotkey(kVK_ANSI_G, k | o)
        case .snapRestore: return Hotkey(kVK_Delete, k | o)
        case .altTab: return Hotkey(kVK_Tab, o)
        case .altTabBack: return Hotkey(kVK_Tab, o | s)
        case .shelf: return Hotkey(kVK_ANSI_S, k | o)
        case .menuBarShow: return Hotkey(kVK_ANSI_B, k | o)
        case .files: return Hotkey(kVK_ANSI_E, k | o)
        case .youtube: return Hotkey(kVK_ANSI_W, k | o)
        }
    }

    var title: String {
        switch self {
        case .launcher: return T("Işga tuşirgiçni oçiş", "Open launcher", "Открыть лаунчер")
        case .clipCopy: return T("Nusxalaş va eslab qoliş", "Copy and remember", "Копировать и запомнить")
        case .clipHistory: return T("Bufer tarixini oçiş", "Open clipboard history", "Открыть историю буфера")
        case .clipPlain: return T("Oxirgisini formatsiz joylaş", "Paste last as plain text", "Вставить последнее без формата")
        case .ocr: return T("Ekrandan matn oliş", "Capture text from screen", "Текст с экрана")
        case .translate: return T("Belgilangan matnni tarjima qiliş", "Translate selection", "Перевести выделенное")
        case .mic: return T("Mikrofonni öçiriş / yoqiş", "Mute / unmute microphone", "Выкл/вкл микрофон")
        case .convert: return T("Konvertorni oçiş", "Open converter", "Открыть конвертер")
        case .snapLeft: return T("Çap yarim", "Left half", "Левая половина")
        case .snapRight: return T("Öng yarim", "Right half", "Правая половина")
        case .snapTop: return T("Yuqori yarim", "Top half", "Верхняя половина")
        case .snapBottom: return T("Pastki yarim", "Bottom half", "Нижняя половина")
        case .snapMax: return T("Töliq ekran", "Maximize", "Развернуть")
        case .snapCenter: return T("Markazga", "Center", "По центру")
        case .snapTL: return T("Yuqori çap çorak", "Top-left quarter", "Верхняя левая четверть")
        case .snapTR: return T("Yuqori öng çorak", "Top-right quarter", "Верхняя правая четверть")
        case .snapBL: return T("Pastki çap çorak", "Bottom-left quarter", "Нижняя левая четверть")
        case .snapBR: return T("Pastki öng çorak", "Bottom-right quarter", "Нижняя правая четверть")
        case .snapThirdL: return T("Çap uçdan bir", "Left third", "Левая треть")
        case .snapThirdC: return T("Örta uçdan bir", "Center third", "Средняя треть")
        case .snapThirdR: return T("Öng uçdan bir", "Right third", "Правая треть")
        case .snapRestore: return T("Oldingi ölçamga qaytariş", "Restore previous size", "Вернуть прежний размер")
        case .altTab: return T("Keyingi oyna", "Next window", "Следующее окно")
        case .altTabBack: return T("Oldingi oyna", "Previous window", "Предыдущее окно")
        case .shelf: return T("Fayl javonini oçiş", "Open the file shelf", "Открыть полку файлов")
        case .menuBarShow: return T("Barça yaşirin belgilarni körsatiş", "Show all hidden icons", "Показать все скрытые значки")
        case .files: return T("Max Finderni oçiş", "Open Max Finder", "Открыть Max Finder")
        case .youtube: return T("YouTube vidjetlarini körsatiş / yaşirish", "Show / hide YouTube widgets", "Показать / скрыть виджеты YouTube")
        }
    }

    var module: Module {
        switch self {
        case .launcher: return .launcher
        case .clipCopy, .clipHistory, .clipPlain: return .clipboard
        case .ocr: return .ocr
        case .translate: return .translate
        case .mic: return .audio
        case .convert: return .converter
        case .altTab, .altTabBack: return .altTab
        case .shelf: return .shelf
        case .menuBarShow: return .menuBar
        case .files: return .files
        case .youtube: return .youtube
        default: return .snap
        }
    }

    /// Foydalanuvchi o'zgartirgan yoki standart. nil — o'chirilgan.
    var key: Hotkey? {
        get {
            guard let s = UserDefaults.standard.string(forKey: "hk.\(rawValue)") else { return defaultKey }
            if s == "none" { return nil }
            return Hotkey(storage: s) ?? defaultKey
        }
        nonmutating set {
            UserDefaults.standard.set(newValue?.storage ?? "none", forKey: "hk.\(rawValue)")
        }
    }
}

// MARK: - Carbon global tugmalar (Accessibility ruxsatisiz ishlaydi)

@MainActor
final class HotkeyCenter {
    static let shared = HotkeyCenter()

    private var refs: [String: EventHotKeyRef] = [:]
    private var actions: [UInt32: () -> Void] = [:]
    private var ids: [String: UInt32] = [:]
    private var keys: [String: Hotkey] = [:]
    private var nextID: UInt32 = 1
    private var installed = false
    /// Tugma yozib olinayotganda hammasi vaqtincha o'chiriladi
    private(set) var suspended = false

    private func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hk = EventHotKeyID()
            let st = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                       nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard st == noErr else { return st }
            let id = hk.id
            Task { @MainActor in HotkeyCenter.shared.fire(id) }
            return noErr
        }, 1, &spec, nil, nil)
    }

    private func fire(_ id: UInt32) {
        guard !suspended else { return }
        actions[id]?()
    }

    /// name bo'yicha ro'yxatdan o'tkazadi (oldingisi bo'lsa almashtiradi). Muvaffaqiyatli bo'lsa true.
    @discardableResult
    func register(_ name: String, _ key: Hotkey?, action: @escaping () -> Void) -> Bool {
        install()
        unregister(name)
        guard let key else { return false }
        let id = nextID
        nextID += 1
        if suspended {
            ids[name] = id
            keys[name] = key
            actions[id] = action
            return true
        }
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x4D584443), id: id) // 'MXDC'
        let st = RegisterEventHotKey(key.keyCode, key.mods, hkID, GetApplicationEventTarget(), 0, &ref)
        guard st == noErr, let ref else { return false }
        refs[name] = ref
        ids[name] = id
        keys[name] = key
        actions[id] = action
        return true
    }

    func unregister(_ name: String) {
        if let r = refs.removeValue(forKey: name) { UnregisterEventHotKey(r) }
        if let id = ids.removeValue(forKey: name) { actions.removeValue(forKey: id) }
        keys.removeValue(forKey: name)
    }

    func unregisterAll(prefix: String) {
        for n in Set(refs.keys).union(keys.keys) where n.hasPrefix(prefix) { unregister(n) }
    }

    func isRegistered(_ name: String) -> Bool { refs[name] != nil }

    /// Tugma yozib olish paytida: barcha global tugmalarni vaqtincha bo'shatamiz,
    /// aks holda yangi birikma tizimga yetib bormaydi.
    func suspend(_ on: Bool) {
        guard on != suspended else { return }
        suspended = on
        if on {
            for (_, r) in refs { UnregisterEventHotKey(r) }
            refs.removeAll()
        } else {
            for (name, key) in keys {
                guard let id = ids[name] else { continue }
                var ref: EventHotKeyRef?
                let hkID = EventHotKeyID(signature: OSType(0x4D584443), id: id)
                if RegisterEventHotKey(key.keyCode, key.mods, hkID, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                    refs[name] = ref
                }
            }
        }
    }
}

// MARK: - Klaviatura simulyatsiyasi (Accessibility kerak)

enum KeySim {
    static func press(_ code: Int, _ flags: CGEventFlags = []) {
        let src = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(code), keyDown: true)
        down?.flags = flags
        let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(code), keyDown: false)
        up?.flags = flags
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    static func copy() { press(kVK_ANSI_C, .maskCommand) }
    static func paste() { press(kVK_ANSI_V, .maskCommand) }

    static func backspace(_ n: Int) {
        for _ in 0..<max(0, n) { press(kVK_Delete) }
    }
}

// MARK: - Buferni vaqtincha saqlab, qaytarish

struct PasteboardSnapshot {
    private var items: [[NSPasteboard.PasteboardType: Data]] = []

    static func take() -> PasteboardSnapshot {
        var s = PasteboardSnapshot()
        for item in NSPasteboard.general.pasteboardItems ?? [] {
            var d: [NSPasteboard.PasteboardType: Data] = [:]
            for t in item.types {
                if let data = item.data(forType: t) { d[t] = data }
            }
            s.items.append(d)
        }
        return s
    }

    func restore() {
        let pb = NSPasteboard.general
        pb.clearContents()
        let objs: [NSPasteboardItem] = items.map { dict in
            let it = NSPasteboardItem()
            for (t, d) in dict { it.setData(d, forType: t) }
            return it
        }
        if !objs.isEmpty { pb.writeObjects(objs) }
    }
}

enum Selection {
    /// Faol ilovadagi belgilangan matnni ⌘C orqali oladi va buferni avvalgi holatiga qaytaradi.
    @MainActor
    static func copySelectedText() async -> String? {
        guard Perms.accessibility else { return nil }
        let pb = NSPasteboard.general
        let snapshot = PasteboardSnapshot.take()
        let before = pb.changeCount
        ClipboardStore.shared.ignoreUntil = Date().addingTimeInterval(1.0)
        KeySim.copy()
        var text: String?
        for _ in 0..<12 {
            try? await Task.sleep(nanoseconds: 40_000_000)
            if pb.changeCount != before {
                text = pb.string(forType: .string)
                break
            }
        }
        if pb.changeCount != before {
            snapshot.restore()
            ClipboardStore.shared.syncChangeCount()
        }
        let t = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (t?.isEmpty ?? true) ? nil : t
    }

    /// Matnni bufer orqali joylaydi va keyin buferni qaytaradi.
    @MainActor
    static func type(_ text: String, restore: Bool = true) async {
        let pb = NSPasteboard.general
        let snapshot = PasteboardSnapshot.take()
        ClipboardStore.shared.ignoreUntil = Date().addingTimeInterval(1.5)
        pb.clearContents()
        pb.setString(text, forType: .string)
        ClipboardStore.shared.syncChangeCount()
        try? await Task.sleep(nanoseconds: 30_000_000)
        KeySim.paste()
        if restore {
            try? await Task.sleep(nanoseconds: 700_000_000)
            snapshot.restore()
            ClipboardStore.shared.syncChangeCount()
        }
    }
}
