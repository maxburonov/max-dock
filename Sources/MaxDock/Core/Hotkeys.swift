import AppKit
import Carbon.HIToolbox

// MARK: - Tugma birikmasi
//
// keyCode — macOS virtual key. Modifikator tugmaning o'zi ham bo'lishi mumkin (Fn, ⌥, Caps Lock…),
// unda mods = 0 va `isModifierKey` true. mods — Carbon bitlari (cmdKey | shiftKey | optionKey | controlKey).

struct Hotkey: Equatable, Codable, Hashable {
    var keyCode: UInt32
    var mods: UInt32

    static let cmd = UInt32(cmdKey), shift = UInt32(shiftKey), opt = UInt32(optionKey), ctrl = UInt32(controlKey)

    init(_ keyCode: Int, _ mods: UInt32) {
        self.keyCode = UInt32(keyCode)
        self.mods = mods
    }

    /// Modifikator tugmaning o'zi (Fn, ⌥, ⌘, ⌃, ⇧, Caps Lock) — bitta tugma sifatida
    var isModifierKey: Bool { Hotkey.modifierKeys[Int(keyCode)] != nil }

    var display: String {
        var s = ""
        if mods & Hotkey.ctrl != 0 { s += "⌃" }
        if mods & Hotkey.opt != 0 { s += "⌥" }
        if mods & Hotkey.shift != 0 { s += "⇧" }
        if mods & Hotkey.cmd != 0 { s += "⌘" }
        return s + Hotkey.keyName(Int(keyCode))
    }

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

    static func carbonMods(_ f: CGEventFlags) -> UInt32 {
        var m: UInt32 = 0
        if f.contains(.maskCommand) { m |= cmd }
        if f.contains(.maskShift) { m |= shift }
        if f.contains(.maskAlternate) { m |= opt }
        if f.contains(.maskControl) { m |= ctrl }
        return m
    }

    var eventFlags: CGEventFlags {
        var f: CGEventFlags = []
        if mods & Hotkey.cmd != 0 { f.insert(.maskCommand) }
        if mods & Hotkey.shift != 0 { f.insert(.maskShift) }
        if mods & Hotkey.opt != 0 { f.insert(.maskAlternate) }
        if mods & Hotkey.ctrl != 0 { f.insert(.maskControl) }
        return f
    }

    /// Yozib olish: oddiy tugma + modifikator (F-tugmalar modifikatorsiz ham bo'ladi)
    static func from(event e: NSEvent) -> Hotkey? {
        let m = carbonMods(e.modifierFlags)
        let code = Int(e.keyCode)
        guard m != 0 || fKeys[code] != nil else { return nil }
        return Hotkey(code, m)
    }

    static let fKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
    ]

    /// Modifikator tugmalar: kod → nom va mos CGEventFlags (flagsChanged orqali aniqlanadi)
    static let modifierKeys: [Int: (name: String, flag: CGEventFlags)] = [
        kVK_Function: ("Fn", .maskSecondaryFn),
        kVK_Option: ("⌥ (çap)", .maskAlternate), kVK_RightOption: ("⌥ (öng)", .maskAlternate),
        kVK_Command: ("⌘ (çap)", .maskCommand), kVK_RightCommand: ("⌘ (öng)", .maskCommand),
        kVK_Control: ("⌃ (çap)", .maskControl), kVK_RightControl: ("⌃ (öng)", .maskControl),
        kVK_Shift: ("⇧ (çap)", .maskShift), kVK_RightShift: ("⇧ (öng)", .maskShift),
        kVK_CapsLock: ("Caps Lock", .maskAlphaShift),
    ]

    static let names: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E", kVK_ANSI_F: "F",
        kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
        kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R",
        kVK_ANSI_S: "S", kVK_ANSI_T: "T", kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
        kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4",
        kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_Space: "Space", kVK_Tab: "⇥", kVK_Return: "↩", kVK_Escape: "⎋", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
        kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".",
        kVK_ANSI_Slash: "/", kVK_ANSI_Backslash: "\\", kVK_ANSI_Grave: "`",
        kVK_ANSI_KeypadEnter: "⌤", kVK_ANSI_Keypad0: "Num0", kVK_ANSI_Keypad1: "Num1", kVK_ANSI_Keypad2: "Num2",
        kVK_ANSI_Keypad3: "Num3", kVK_ANSI_Keypad4: "Num4", kVK_ANSI_Keypad5: "Num5", kVK_ANSI_Keypad6: "Num6",
        kVK_ANSI_Keypad7: "Num7", kVK_ANSI_Keypad8: "Num8", kVK_ANSI_Keypad9: "Num9",
    ]

    static func keyName(_ code: Int) -> String {
        if let m = modifierKeys[code]?.name {
            // "(çap)/(öng)" — ilova tilida
            return m.replacingOccurrences(of: "çap", with: T("çap", "left", "лев."))
                    .replacingOccurrences(of: "öng", with: T("öng", "right", "прав."))
        }
        return names[code] ?? fKeys[code] ?? "#\(code)"
    }
}

// MARK: - Ilova bo'ylab tugmalar ro'yxati (standart qiymatlar bilan)

enum HK: String, CaseIterable, Identifiable {
    case launcher, clipCopy, clipHistory, clipPlain, mic, convert, files, voice, voiceReplace
    case snapLeft, snapRight, snapTop, snapBottom, snapMax, snapCenter
    case snapTL, snapTR, snapBL, snapBR, snapThirdL, snapThirdC, snapThirdR, snapRestore
    case altTab, altTabBack

    var id: String { rawValue }

    var defaultKey: Hotkey? {
        let c = Hotkey.cmd, s = Hotkey.shift, o = Hotkey.opt, k = Hotkey.ctrl
        switch self {
        case .launcher: return Hotkey(kVK_Space, o)
        case .clipCopy: return Hotkey(kVK_ANSI_C, c | s)
        case .clipHistory: return Hotkey(kVK_ANSI_V, c | s)
        case .clipPlain: return Hotkey(kVK_ANSI_V, c | o | s)
        case .mic: return Hotkey(kVK_ANSI_M, c | s)
        case .convert: return Hotkey(kVK_ANSI_K, c | s)
        case .files: return Hotkey(kVK_ANSI_E, k | o)
        case .voice: return Hotkey(kVK_RightOption, 0)
        case .voiceReplace: return Hotkey(kVK_ANSI_V, k | o)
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
        }
    }

    var title: String {
        switch self {
        case .launcher: return T("Işga tuşirgiçni oçiş", "Open launcher", "Открыть лаунчер")
        case .clipCopy: return T("Nusxalaş va eslab qoliş", "Copy and remember", "Копировать и запомнить")
        case .clipHistory: return T("Bufer tarixini oçiş", "Open clipboard history", "Открыть историю буфера")
        case .clipPlain: return T("Oxirgisini formatsiz joylaş", "Paste last as plain text", "Вставить последнее без формата")
        case .mic: return T("Mikrofonni öçiriş / yoqiş", "Mute / unmute microphone", "Выкл/вкл микрофон")
        case .convert: return T("Konvertorni oçiş", "Open converter", "Открыть конвертер")
        case .files: return T("Max Finderni oçiş", "Open Max Finder", "Открыть Max Finder")
        case .voice: return T("Gapiriş (uşlab turiladi yoki bosiladi)", "Dictate (hold or press)", "Диктовка (удерживать или нажать)")
        case .voiceReplace: return T("Belgilangan matnni ovoz bilan almaştiriş", "Replace selection by voice", "Заменить выделенное голосом")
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
        }
    }

    var module: Module {
        switch self {
        case .launcher: return .launcher
        case .clipCopy, .clipHistory, .clipPlain: return .clipboard
        case .mic: return .audio
        case .convert: return .converter
        case .files: return .files
        case .voice, .voiceReplace: return .voice
        case .altTab, .altTabBack: return .altTab
        default: return .snap
        }
    }

    /// Bu tugma bitta modifikator bo'lishi mumkinmi (Max Ovoz uchun)
    var allowsModifierOnly: Bool { self == .voice }

    /// Foydalanuvchi o'zgartirgan yoki standart. nil — o'chirilgan.
    var key: Hotkey? {
        get {
            guard let s = UserDefaults.standard.string(forKey: "hk.\(rawValue)") else { return defaultKey }
            if s == "none" { return nil }
            return Hotkey(storage: s) ?? defaultKey
        }
        nonmutating set { UserDefaults.standard.set(newValue?.storage ?? "none", forKey: "hk.\(rawValue)") }
    }

    func reset() { UserDefaults.standard.removeObject(forKey: "hk.\(rawValue)") }
}

// MARK: - Global tugmalar dvigateli
//
// Asosiy yo'l: CGEvent tap (Accessibility ruxsati bilan) — har qanday tugma, Fn/Caps/⌥ ning o'zi ham,
// bosib turish (down/up) ham ishlaydi, boshqa ilova band qilgan birikmani ham ushlaydi.
// Zaxira yo'l: Carbon RegisterEventHotKey — ruxsat berilmaguncha oddiy birikmalar shu orqali ishlaydi.

@MainActor
final class HotkeyCenter {
    static let shared = HotkeyCenter()

    struct Binding {
        let key: Hotkey
        let down: () -> Void
        let up: (() -> Void)?
        /// Modifikator-tugma ushlab turilganda boshqa tugma bosilsa (⌥+harf kabi oddiy birikma) — bekor
        let cancel: (() -> Void)?
    }

    private var bindings: [String: Binding] = [:]
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var carbonRefs: [String: EventHotKeyRef] = [:]
    private var carbonIDs: [UInt32: String] = [:]
    private var nextID: UInt32 = 1
    private var carbonInstalled = false
    private var heldModifier: Int?       // hozir bosib turilgan modifikator tugma
    /// Hozir jismonan bosib turilgan (biriktirilgan) modifikator tugmalar — qo'yib yuborishni bosishdan ajratish uchun
    private var modsDown = Set<Int>()
    private var pressedKeys = Set<UInt32>()
    /// Tugma yozib olinayotganda hammasi vaqtincha o'chiriladi
    private(set) var suspended = false
    /// Tap ishlayaptimi (Accessibility bor)
    private(set) var tapActive = false

    private init() {}

    // MARK: ro'yxat

    /// name bo'yicha ro'yxatdan o'tkazadi (oldingisi bo'lsa almashtiradi). `up` berilsa — qo'yib yuborilganda chaqiriladi.
    @discardableResult
    func register(_ name: String, _ key: Hotkey?, up: (() -> Void)? = nil, cancel: (() -> Void)? = nil, action: @escaping () -> Void) -> Bool {
        unregister(name)
        guard let key else { return false }
        bindings[name] = Binding(key: key, down: action, up: up, cancel: cancel)
        ensureTap()
        if !tapActive && !suspended {
            let ok = registerCarbon(name, key)
            // Modifikator-tugma (⌥, Fn…) Carbon'da yo'q — bu "band" degani emas, Accessibility berilgach ishlaydi
            return key.isModifierKey ? true : ok
        }
        return true
    }

    func unregister(_ name: String) {
        bindings.removeValue(forKey: name)
        unregisterCarbon(name)
    }

    func unregisterAll(prefix: String) {
        for n in Array(bindings.keys) where n.hasPrefix(prefix) { unregister(n) }
    }

    func isRegistered(_ name: String) -> Bool { bindings[name] != nil }

    /// Tugma yozib olish paytida: hamma global tugmalar vaqtincha jim
    func suspend(_ on: Bool) {
        guard on != suspended else { return }
        suspended = on
        heldModifier = nil
        modsDown.removeAll()
        pressedKeys.removeAll()
        if on { for n in Array(carbonRefs.keys) { unregisterCarbon(n) } }
        else if !tapActive { for (n, b) in bindings { registerCarbon(n, b.key) } }
    }

    /// Ruxsat o'zgarganda chaqiriladi: tap ochiladi, Carbon zaxirasi yopiladi (yoki aksincha)
    func refresh() {
        ensureTap()
        if tapActive {
            for n in Array(carbonRefs.keys) { unregisterCarbon(n) }
        } else if !suspended {
            for (n, b) in bindings where carbonRefs[n] == nil { registerCarbon(n, b.key) }
        }
    }

    // MARK: CGEvent tap

    private func ensureTap() {
        // Ruxsat olib tashlangan — tapni yopamiz, aks holda Carbon zaxirasi ham yoqilmay hamma tugma o'lik qoladi
        if let t = tap, !Perms.accessibility {
            CGEvent.tapEnable(tap: t, enable: false)
            if let s = tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
            CFMachPortInvalidate(t)
            tap = nil; tapSource = nil; tapActive = false
            heldModifier = nil; pressedKeys.removeAll()
            return
        }
        if tap != nil { if let t = tap, !CGEvent.tapIsEnabled(tap: t) { CGEvent.tapEnable(tap: t, enable: true) }; return }
        guard Perms.accessibility else { tapActive = false; return }
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: { _, type, event, _ in
            // Tizim tapni o'chirib qo'ysa (sekinlik) — qayta yoqamiz
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                Task { @MainActor in HotkeyCenter.shared.reenable() }
                return Unmanaged.passUnretained(event)
            }
            return HotkeyCenter.handle(type: type, event: event)
        }, userInfo: nil) else { tapActive = false; return }
        tap = t
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        tapSource = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        tapActive = true
    }

    private func reenable() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
        // Tap o'chiq turgan paytda "qo'yib yuborildi" hodisalari o'tib ketgan bo'lishi mumkin — holatni tiklaymiz
        pressedKeys.removeAll()
        modsDown.removeAll()
        if let held = heldModifier, held != kVK_CapsLock, let info = Hotkey.modifierKeys[held],
           !CGEventSource.flagsState(.combinedSessionState).contains(info.flag) {
            heldModifier = nil
            for (_, b) in bindings where b.key.isModifierKey && Int(b.key.keyCode) == held { if let u = b.up { fire(u) } }
        }
    }

    /// Amallar tap callback'idan tashqarida bajariladi: sekin amal (oynalar ro'yxati va h.k.) klaviaturani
    /// ushlab qolmaydi va tizim tapni "javob bermayapti" deb o'chirib qo'ymaydi. Tartib saqlanadi.
    private func fire(_ f: @escaping () -> Void) { DispatchQueue.main.async(execute: f) }

    /// Tap callback'idan (asosiy oqimda, run loop ichida) chaqiriladi. nil qaytsa — tugma "yeyiladi".
    nonisolated private static func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // Tap asosiy run loop'da — MainActor'ga xavfsiz o'tamiz
        let eat = MainActor.assumeIsolated { HotkeyCenter.shared.process(type: type, event: event) }
        return eat ? nil : Unmanaged.passUnretained(event)
    }

    /// true — hodisa yutildi
    private func process(type: CGEventType, event: CGEvent) -> Bool {
        guard !suspended else { return false }
        // O'zimiz yuborgan sun'iy tugmalar (matn kiritish, ⌘C/⌘V) — tugma sifatida qaralmaydi,
        // aks holda yozilayotgan matnning o'zi Max Ovozni to'xtatib qo'yardi
        if event.getIntegerValueField(.eventSourceUserData) == KeySim.marker { return false }
        let code = UInt32(event.getIntegerValueField(.keyboardEventKeycode))
        let mods = Hotkey.carbonMods(event.flags)

        switch type {
        case .keyDown:
            // Modifikator-tugma ushlab turilgan paytda boshqa tugma bosildi — bu oddiy birikma (⌥+harf), bizniki emas
            // Esc — Max Ovoz yozuvini bekor qiladi (HUD'da ko'rsatilgandek)
            if code == UInt32(kVK_Escape), VoiceEngine.shared.listening {
                heldModifier = nil
                fire { VoiceEngine.shared.cancel() }
                return true
            }
            if let held = heldModifier {
                heldModifier = nil
                for (_, b) in bindings where b.key.isModifierKey && Int(b.key.keyCode) == held { if let c = b.cancel ?? b.up { fire(c) } }
                // Qaytib ketmaymiz: o'ng ⌥+Space kabi birikma o'z ishini (ishga tushirgich) bajarishi kerak
            }
            let repeatPress = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            var hit = false
            for (_, b) in bindings where !b.key.isModifierKey && b.key.keyCode == code && b.key.mods == mods {
                hit = true
                if repeatPress { continue }
                pressedKeys.insert(code)
                fire(b.down)
            }
            return hit
        case .keyUp:
            guard pressedKeys.remove(code) != nil else { return false }
            var hit = false
            for (_, b) in bindings where !b.key.isModifierKey && b.key.keyCode == code {
                hit = true
                if let u = b.up { fire(u) }
            }
            return hit
        case .flagsChanged:
            guard let info = Hotkey.modifierKeys[Int(code)] else { return false }
            let isCaps = code == UInt32(kVK_CapsLock)
            let hasBinding = bindings.values.contains { $0.key.isModifierKey && $0.key.keyCode == code }
            guard hasBinding else { return false }
            let mine = bindings.values.filter { $0.key.isModifierKey && $0.key.keyCode == code }
            if !isCaps {
                // Chap/o'ng juft bitta bayroqni bo'lishadi, shuning uchun qo'yib yuborishni bayroqdan emas,
                // aynan shu tugmaning hodisasidan bilamiz (o'ng ⌥ ushlab chap ⌥ bosilsa ham adashmaydi)
                let wasDown = modsDown.contains(Int(code))
                if wasDown || !event.flags.contains(info.flag) { modsDown.remove(Int(code)) } else { modsDown.insert(Int(code)) }
                if heldModifier == Int(code) {
                    heldModifier = nil
                    for b in mine { if let u = b.up { fire(u) } }
                } else if !wasDown, heldModifier == nil, event.flags.contains(info.flag),
                          mods & ~Hotkey.carbonMods(info.flag) == 0 {
                    // Boshqa modifikator allaqachon bosilgan bo'lsa (⌃+⌥+→ kabi) — bu birikma, yozuv boshlanmaydi
                    heldModifier = Int(code)
                    for b in mine { fire(b.down) }
                }
                return false
            }
            let pressed = event.flags.contains(info.flag) && heldModifier == nil
            if pressed && heldModifier == nil {
                heldModifier = Int(code)
                for b in mine { fire(b.down) }
            } else if !pressed && heldModifier == Int(code) {
                heldModifier = nil
                for b in mine { if let u = b.up { fire(u) } }
            } else {
                // Caps Lock: bosilganda down, qayta bosilganda up (holat almashadi)
                if heldModifier == nil { heldModifier = Int(code); for b in mine { fire(b.down) } }
                else { heldModifier = nil; for b in mine { if let u = b.up { fire(u) } } }
            }
            // Caps Lock bog'langan bo'lsa — chiroq yonib qolmasin
            return code == UInt32(kVK_CapsLock)
        default:
            return false
        }
    }

    // MARK: Carbon zaxira

    private func installCarbon() {
        guard !carbonInstalled else { return }
        carbonInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hk = EventHotKeyID()
            let st = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                       nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard st == noErr else { return st }
            let id = hk.id
            Task { @MainActor in HotkeyCenter.shared.fireCarbon(id) }
            return noErr
        }, 1, &spec, nil, nil)
    }

    private func fireCarbon(_ id: UInt32) {
        guard !suspended, let name = carbonIDs[id], let b = bindings[name] else { return }
        b.down()
        // Carbon'da keyUp yo'q — bosib turish rejimi uchun qisqa vaqtdan keyin up
        if let up = b.up { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { up() } }
    }

    @discardableResult
    private func registerCarbon(_ name: String, _ key: Hotkey) -> Bool {
        guard !key.isModifierKey else { return false }   // Carbon modifikator-tugmani bilmaydi
        installCarbon()
        unregisterCarbon(name)
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x4D584443), id: id) // 'MXDC'
        guard RegisterEventHotKey(key.keyCode, key.mods, hkID, GetApplicationEventTarget(), 0, &ref) == noErr, let ref else { return false }
        carbonRefs[name] = ref
        carbonIDs[id] = name
        return true
    }

    private func unregisterCarbon(_ name: String) {
        if let r = carbonRefs.removeValue(forKey: name) { UnregisterEventHotKey(r) }
        if let id = carbonIDs.first(where: { $0.value == name })?.key { carbonIDs.removeValue(forKey: id) }
    }
}

// MARK: - Klaviatura simulyatsiyasi (Accessibility kerak)

enum KeySim {
    /// O'zimiz yuborgan hodisalar belgisi ('MXD') — tugmalar dvigateli ularni o'tkazib yuboradi
    static let marker: Int64 = 0x4D5844
    /// Matn kiritish navbati: asosiy oqimni (u tapga ham xizmat qiladi) band qilmaydi, tartib saqlanadi
    private static let typeQueue = DispatchQueue(label: "uz.max.dock.keysim", qos: .userInteractive)

    static func press(_ code: Int, _ flags: CGEventFlags = []) {
        let src = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(code), keyDown: true)
        down?.flags = flags
        down?.setIntegerValueField(.eventSourceUserData, value: marker)
        let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(code), keyDown: false)
        up?.flags = flags
        up?.setIntegerValueField(.eventSourceUserData, value: marker)
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    static func copy() { press(kVK_ANSI_C, .maskCommand) }
    static func paste() { press(kVK_ANSI_V, .maskCommand) }

    static func backspace(_ n: Int) {
        for _ in 0..<max(0, n) { press(kVK_Delete) }
    }

    /// Matnni to'g'ridan-to'g'ri Unicode sifatida kiritadi (bufersiz). Har qanday ilovada ishlaydi.
    static func typeUnicode(_ text: String) {
        guard !text.isEmpty else { return }
        typeQueue.async { typeNow(text) }
    }

    private static func typeNow(_ text: String) {
        let src = CGEventSource(stateID: .hidSystemState)
        let units = Array(text.utf16)
        var i = 0
        while i < units.count {
            var end = min(i + 8, units.count)
            // Surrogat juftlik (emoji va h.k.) ikki bo'lakka bo'linib ketmasin
            if end < units.count, (0xD800...0xDBFF).contains(units[end - 1]) { end += 1 }
            let chunk = Array(units[i..<end])
            i += chunk.count
            guard let down = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: false) else { continue }
            // Bosib turilgan modifikator (PTT) matnga ta'sir qilmasin
            down.flags = []; up.flags = []
            down.setIntegerValueField(.eventSourceUserData, value: marker)
            up.setIntegerValueField(.eventSourceUserData, value: marker)
            chunk.withUnsafeBufferPointer { p in
                down.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: p.baseAddress)
                up.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: p.baseAddress)
            }
            down.post(tap: .cgSessionEventTap)
            up.post(tap: .cgSessionEventTap)
            usleep(6000)
        }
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
