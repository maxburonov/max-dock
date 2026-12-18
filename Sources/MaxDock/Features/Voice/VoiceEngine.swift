import SwiftUI
import AppKit
import AVFoundation

// MARK: - Max Ovoz: mikrofon → tinyasr → kursor joyiga matn
//
// Tugma bosilganda yozish boshlanadi (PTT: qo'yib yuborilganda tugaydi; toggle: qayta bosilganda).
// Tasdiqlangan ("commit") so'zlar darhol Unicode sifatida faol ilovaga kiritiladi — bufer ishlatilmaydi,
// shuning uchun buferdagi narsa buzilmaydi. Hali tasdiqlanmagan so'zlar HUD'da ko'rinib turadi.

enum VoiceMode: String, CaseIterable { case hold, toggle }

@MainActor
final class VoiceEngine: ObservableObject {
    static let shared = VoiceEngine()

    // Sozlamalar
    @Published var modelID: String = UserDefaults.standard.string(forKey: "voice.model") ?? "uz" {
        didSet { UserDefaults.standard.set(modelID, forKey: "voice.model"); reloadModels() }
    }
    @Published var langCode: String = UserDefaults.standard.string(forKey: "voice.lang") ?? "" {
        didSet { UserDefaults.standard.set(langCode, forKey: "voice.lang") }
    }
    @Published var mode: VoiceMode = VoiceMode(rawValue: UserDefaults.standard.string(forKey: "voice.mode") ?? "") ?? .hold {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "voice.mode") }
    }
    @Published var liveHUD: Bool = UserDefaults.standard.object(forKey: "voice.live") as? Bool ?? true {
        didSet { UserDefaults.standard.set(liveHUD, forKey: "voice.live") }
    }
    @Published var sounds: Bool = UserDefaults.standard.bool(forKey: "voice.sounds") {
        didSet { UserDefaults.standard.set(sounds, forKey: "voice.sounds") }
    }
    /// Matnni kursor joyiga yozish (false — faqat buferga)
    @Published var typeInto: Bool = UserDefaults.standard.object(forKey: "voice.type") as? Bool ?? true {
        didSet { UserDefaults.standard.set(typeInto, forKey: "voice.type") }
    }
    @Published var inputUID: String = UserDefaults.standard.string(forKey: "voice.input") ?? "" {
        didSet { UserDefaults.standard.set(inputUID, forKey: "voice.input") }
    }

    // Holat
    @Published private(set) var listening = false
    @Published private(set) var loading = false
    @Published private(set) var level: Float = 0            // 0…1 (HUD to'lqini)
    @Published private(set) var partial = ""                // hali tasdiqlanmagan
    @Published private(set) var committed = ""              // shu sessiyada yozilgan
    @Published private(set) var seconds = 0
    @Published private(set) var currentLang = ""
    @Published private(set) var modelsLangs: [String] = []
    @Published var lastError: String?

    private var models: ASRModels?
    private var loadedID: String?
    private var session: ASRSession? {
        get { sessionBox.value }
        set { sessionBox.value = newValue }
    }
    private let sessionBox = LockedBox<ASRSession?>(nil)
    private let queue = DispatchQueue(label: "uz.max.dock.voice", qos: .userInteractive)
    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private var timer: Timer?
    private var started = Date()
    private var typedAnything = false
    private var running = false
    private var holdStart: Date?
    /// Tugma bosib turilgan paytda yig'ilgan matn — qo'yib yuborilgach bir yo'la kiritiladi
    private var pendingText = ""

    private init() {}

    // MARK: modul

    func start() {
        guard !running else { return }
        running = true
        reloadModels()
    }

    func stop() {
        running = false
        if listening { cancel() }
        queue.async { [models] in _ = models }   // navbatdagi ishlar tugasin
        models = nil
        loadedID = nil
        modelsLangs = []
    }

    var modelInfo: VoiceModelInfo? { VoiceModels.catalog.first { $0.id == modelID } }
    var ready: Bool { models != nil }

    /// Tanlangan modelni fonda yuklaydi (1 soniyagacha); fayl bo'lmasa — hech narsa
    func reloadModels() {
        guard running, let info = modelInfo, VoiceModels.shared.isReady(info.id) else { models = nil; loadedID = nil; modelsLangs = []; return }
        if loadedID == info.id, models != nil { return }
        loading = true
        let asr = VoiceModels.url(info), vad = VoiceModels.vadURL, threads = ASRModels.perfCores
        queue.async { [weak self] in
            do {
                let m = try ASRModels(asr: asr, vad: vad, threads: threads)
                Task { @MainActor in
                    guard let self else { return }
                    self.models = m; self.loadedID = info.id; self.loading = false
                    self.modelsLangs = m.langs
                    if !m.langs.contains(self.langCode) { self.langCode = "" }
                }
            } catch {
                Task { @MainActor in self?.loading = false; self?.lastError = error.localizedDescription }
            }
        }
    }

    // MARK: tugma

    /// Asosiy tugma bosildi
    func keyDown() {
        if listening {
            if mode == .toggle { finish() }
            return
        }
        holdStart = Date()
        begin()
    }

    /// Asosiy tugma qo'yib yuborildi
    func keyUp() {
        guard listening else { return }
        switch mode {
        case .hold: finishSoon()
        case .toggle:
            // Toggle rejimida ham uzoq bosib turilsa (> 0.6 s) — PTT kabi ishlaydi
            if let s = holdStart, Date().timeIntervalSince(s) > 0.6 { finishSoon() }
        }
    }

    /// Tugma qo'yib yuborilgach yana 0.6 s eshitamiz — oxirgi bo'g'in kesilmasin
    private var finishWork: DispatchWorkItem?
    private func finishSoon() {
        guard listening, finishWork == nil else { return }
        VoiceHUD.shared.finishing()
        let w = DispatchWorkItem { Task { @MainActor in self.finishWork = nil; self.finish() } }
        finishWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }

    /// Qo'shimcha tugma: belgilangan matnni almashtirish (toggle rejimida yoziladi, matn tanlangani ustiga tushadi)
    func replaceSelection() {
        if listening { finish(); return }
        holdStart = nil
        begin()
    }

    func toggle() { listening ? finish() : begin() }

    /// Modifikator ushlab turib boshqa tugma bosildi (⌥+harf): yozish 1.5 s ichida boshlangan bo'lsa — bekor, aks holda tugatiladi
    func cancelIfJustStarted() {
        guard listening else { return }
        if let s = holdStart, Date().timeIntervalSince(s) < 1.5 { cancel() } else { finish() }
    }

    // MARK: sessiya

    private func begin() {
        guard !listening else { return }
        guard let info = modelInfo else { return }
        guard VoiceModels.shared.isReady(info.id) else {
            Toast.show(T("Model yuklanmagan", "Model not downloaded", "Модель не загружена"),
                       T("Max Ovoz sozlamalarida «\(info.title)» ni yuklab oling", "Download “\(info.title)” in Max Ovoz settings", "Загрузите «\(info.title)» в настройках Max Ovoz"),
                       icon: "mic.slash", color: Theme.amber,
                       actions: [ToastAction(title: T("Oçiş", "Open", "Открыть")) { SettingsWindow.show(.module(.voice)) }])
            return
        }
        guard Perms.microphone else {
            Perms.askMicrophone { ok in if ok { self.begin() } }
            return
        }
        guard let models else {
            if !loading { reloadModels() }
            Toast.show(T("Model yuklanmoqda…", "Loading model…", "Модель загружается…"), nil, icon: "waveform", color: Theme.coral, seconds: 1.2)
            return
        }
        let langs = langCode.isEmpty ? nil : langCode
        guard let s = ASRSession(models: models, langs: langs) else { return }
        session = s
        partial = ""; committed = ""; seconds = 0; level = 0; typedAnything = false; pendingText = ""; finishWork?.cancel(); finishWork = nil
        currentLang = s.lang ?? ""
        started = Date()
        do { try startAudio() } catch {
            lastError = error.localizedDescription
            session = nil
            Toast.show(T("Mikrofon oçilmadi", "Microphone failed", "Микрофон недоступен"), error.localizedDescription, icon: "mic.slash", color: Theme.amber)
            return
        }
        listening = true
        AppController.shared.updateStatusIcon()
        if sounds { NSSound(named: "Tink")?.play() }
        VoiceHUD.shared.show()
        let t = Timer(timeInterval: 0.5, repeats: true) { _ in
            Task { @MainActor in
                let e = VoiceEngine.shared
                e.seconds = Int(Date().timeIntervalSince(e.started))
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func flushPending() {
        guard !pendingText.isEmpty else { return }
        let t = pendingText
        pendingText = ""
        if typeInto, Perms.accessibility { KeySim.typeUnicode(t) }
    }

    func finish() {
        guard listening else { return }
        finishWork?.cancel(); finishWork = nil
        stopAudio()
        listening = false
        AppController.shared.updateStatusIcon()
        timer?.invalidate(); timer = nil
        let s = session
        session = nil
        guard let s else { VoiceHUD.shared.hide(); return }
        VoiceHUD.shared.finishing()
        queue.async { [weak self] in
            let ev = s.finish()
            Task { @MainActor in
                guard let self else { return }
                self.handle(ev)
                self.flushPending()
                self.partial = ""
                if self.sounds { NSSound(named: "Pop")?.play() }
                VoiceHUD.shared.hide(after: self.typedAnything ? 0.35 : 0.9, empty: !self.typedAnything)
                if !self.typeInto, !self.committed.isEmpty {
                    let pb = NSPasteboard.general
                    pb.clearContents(); pb.setString(self.committed, forType: .string)
                    ClipboardStore.shared.syncChangeCount()
                    Toast.show(T("Buferga nusxalandi", "Copied to clipboard", "Скопировано в буфер"), String(self.committed.prefix(80)), icon: "doc.on.clipboard", color: Theme.coral, seconds: 1.6)
                }
            }
        }
    }

    func cancel() {
        guard listening else { return }
        finishWork?.cancel(); finishWork = nil
        pendingText = ""
        stopAudio()
        listening = false
        AppController.shared.updateStatusIcon()
        timer?.invalidate(); timer = nil
        session = nil
        partial = ""
        VoiceHUD.shared.hide()
    }

    // MARK: hodisalar

    private func handle(_ events: [ASREvent]) {
        for e in events {
            switch e {
            case .commit(let ws):
                let text = ws.joined()
                guard !text.isEmpty else { continue }
                emit(text)
            case .replace:
                break   // paragraf modeli yuklanmagan — kelmaydi
            case .partial(let open, let tail):
                partial = (open + tail).joined()
            case .language(let l):
                currentLang = l
            case .eou:
                break
            }
        }
    }

    /// Tasdiqlangan matnni yozish: oldingi so'z bilan orasiga bo'sh joy
    private func emit(_ text: String) {
        var t = text
        if !committed.isEmpty, !committed.hasSuffix(" "), !committed.hasSuffix("\n"), !t.hasPrefix("\n") { t = " " + t }
        committed += t
        typedAnything = true
        if typeInto {
            // Tugma (ayniqsa ⌥/Fn) hali bosib turilgan bo'lsa — hozir yozmaymiz, ba'zi ilovalar harflarni tushirib yuboradi
            if listening && mode == .hold && finishWork == nil { pendingText += t; return }
            if Perms.accessibility { KeySim.typeUnicode(t) }
            else if !UserDefaults.standard.bool(forKey: "voice.axWarned") {
                UserDefaults.standard.set(true, forKey: "voice.axWarned")
                Toast.show(T("Accessibility ruxsati kerak", "Accessibility permission needed", "Нужен доступ «Универсальный доступ»"),
                           T("Matnni kursor joyiga yoziş uçun", "To type text at the cursor", "Чтобы вводить текст в поле"),
                           icon: "lock", color: Theme.amber, actions: [ToastAction(title: T("Ruxsat beriş", "Grant", "Разрешить")) { Perms.askAccessibility() }])
            }
        }
    }

    // MARK: audio

    private func startAudio() throws {
        let eng = AVAudioEngine()
        if !inputUID.isEmpty, let dev = AudioModel.shared.devices.first(where: { $0.uid == inputUID && $0.inputs > 0 }) {
            var id = dev.id
            if let unit = eng.inputNode.audioUnit {
                AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
            }
        }
        let input = eng.inputNode
        let inFmt = input.outputFormat(forBus: 0)
        guard inFmt.sampleRate > 0, inFmt.channelCount > 0 else { throw NSError(domain: "voice", code: 5, userInfo: [NSLocalizedDescriptionKey: "No input device"]) }
        guard let outFmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
              let conv = AVAudioConverter(from: inFmt, to: outFmt) else { throw NSError(domain: "voice", code: 6, userInfo: [NSLocalizedDescriptionKey: "Audio converter"]) }
        converter = conv
        let q = queue
        input.installTap(onBus: 0, bufferSize: 2048, format: inFmt) { [weak self] buf, _ in
            guard let self else { return }
            // Daraja (HUD uchun)
            var peak: Float = 0
            if let ch = buf.floatChannelData?[0] {
                let n = Int(buf.frameLength)
                var i = 0
                while i < n { let v = abs(ch[i]); if v > peak { peak = v }; i += 16 }
            }
            let ratio = 16000.0 / inFmt.sampleRate
            let cap = AVAudioFrameCount(Double(buf.frameLength) * ratio) + 16
            guard let out = AVAudioPCMBuffer(pcmFormat: outFmt, frameCapacity: cap) else { return }
            var consumed = false
            var err: NSError?
            conv.convert(to: out, error: &err) { _, status in
                if consumed { status.pointee = .noDataNow; return nil }
                consumed = true; status.pointee = .haveData; return buf
            }
            guard err == nil, out.frameLength > 0, let d = out.floatChannelData?[0] else { return }
            let pcm = Array(UnsafeBufferPointer(start: d, count: Int(out.frameLength)))
            let lvl = min(1, peak * 3)
            // Sessiya shu yerda olinadi: finish() navbatga keyin tushadi, shuning uchun oxirgi audio ham yetib boradi
            guard let s = self.sessionBox.value else { return }
            q.async { [weak self] in
                guard let self else { return }
                let ev = s.push(pcm)
                Task { @MainActor in
                    self.level = self.level * 0.6 + lvl * 0.4
                    if !ev.isEmpty { self.handle(ev) }
                }
            }
        }
        eng.prepare()
        try eng.start()
        engine = eng
    }

    private func stopAudio() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        converter = nil
    }
}

/// Oqimlar orasida xavfsiz qiymat
final class LockedBox<T>: @unchecked Sendable {
    private var v: T
    private let lock = NSLock()
    init(_ v: T) { self.v = v }
    var value: T {
        get { lock.lock(); defer { lock.unlock() }; return v }
        set { lock.lock(); v = newValue; lock.unlock() }
    }
}
