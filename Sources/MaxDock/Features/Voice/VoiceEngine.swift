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
    /// Qurilma UID'si → kirish kanali (1 dan). Ko'p kanalli interfeyslarda (Apollo va h.k.) mikrofon 1-kanalda bo'lmasligi mumkin
    @Published var inputChannels: [String: Int] = UserDefaults.standard.dictionary(forKey: "voice.channels") as? [String: Int] ?? [:] {
        didSet { UserDefaults.standard.set(inputChannels, forKey: "voice.channels") }
    }
    /// Yozuv olinadigan qurilma: tanlangani, u ulanmagan bo'lsa — tizimdagi joriy kirish
    var inputDevice: AudioDevice? {
        let all = AudioModel.shared.inputs
        if !inputUID.isEmpty, let d = all.first(where: { $0.uid == inputUID }) { return d }
        let def = CA.defaultDevice(input: true)
        return all.first { $0.id == def }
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
    /// Sessiya avlodi: har yangi yozuv va har bekor qilishda oshadi — eski sessiyaning kechikkan natijasi yangisiga aralashmaydi
    private var gen = 0
    /// Bekor qilingan sessiyalar — ularning kechikkan matni umuman yozilmaydi
    private var dropped = Set<Int>()
    private var loadGen = 0
    private var failedID: String?
    private var tailGen = 0
    private var configToken: NSObjectProtocol?
    /// Eng uzun yozuv (unutilgan mikrofon abadiy yozib turmasin)
    private static let maxSeconds = 600

    private init() {}

    // MARK: modul

    func start() {
        guard !running else { return }
        running = true
        reloadModels()
    }

    func stop() {
        running = false
        loadGen += 1
        loading = false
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
        // Har chaqiruv oldingi (boshqa model uchun) yuklashni bekor qiladi: A → B → A tez almashtirilsa B qolib ketmasin
        loadGen += 1
        let lg = loadGen
        guard running, let info = modelInfo, VoiceModels.shared.isReady(info.id) else { models = nil; loadedID = nil; modelsLangs = []; loading = false; return }
        if loadedID == info.id, models != nil { loading = false; return }
        loading = true
        let asr = VoiceModels.url(info), vad = VoiceModels.vadURL, threads = ASRModels.perfCores
        queue.async { [weak self] in
            do {
                let m = try ASRModels(asr: asr, vad: vad, threads: threads)
                Task { @MainActor in
                    guard let self, lg == self.loadGen, self.running else { return }
                    self.models = m; self.loadedID = info.id; self.loading = false
                    self.failedID = nil; self.lastError = nil
                    self.modelsLangs = m.langs
                    if !m.langs.contains(self.langCode) { self.langCode = "" }
                }
            } catch {
                Task { @MainActor in
                    guard let self, lg == self.loadGen else { return }
                    self.loading = false; self.failedID = info.id; self.lastError = error.localizedDescription
                }
            }
        }
    }

    // MARK: tugma

    /// Asosiy tugma bosildi
    func keyDown() {
        if listening {
            if finishWork != nil {
                // "Yozilmoqda…" (0.6 s) paytida qayta bosildi — o'sha yozuv davom etadi, gap yo'qolmaydi
                finishWork?.cancel(); finishWork = nil; tailGen += 1
                holdStart = Date()
                VoiceHUD.shared.resume()
                return
            }
            // Toggle rejimida ham oxirgi bo'g'in kesilmasin
            if mode == .toggle { finishSoon() }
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
        tailGen += 1
        let tg = tailGen
        let w = DispatchWorkItem { Task { @MainActor in
            let e = VoiceEngine.shared
            guard e.tailGen == tg, e.finishWork != nil else { return }
            e.finishWork = nil; e.finish()
        } }
        finishWork = w
        // Tugma qo'yib yuborildi — yig'ilgan matn hozir yoziladi; keyingi so'zlar undan KEYIN tushadi (tartib buzilmaydi)
        flushPending()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }

    /// Qo'shimcha tugma: belgilangan matnni almashtirish (toggle rejimida yoziladi, matn tanlangani ustiga tushadi)
    func replaceSelection() {
        if listening { finishSoon(); return }
        holdStart = nil
        begin()
    }

    func toggle() { if listening { finishSoon() } else { holdStart = nil; begin() } }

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
            // Ruxsat oynasi yopilganda tugma allaqachon qo'yib yuborilgan — o'zimiz yozishni boshlamaymiz
            Perms.askMicrophone { ok in
                if ok { Toast.show(T("Mikrofon ruxsati berildi", "Microphone access granted", "Доступ к микрофону разрешён"),
                                   T("Gapiriş uçun tugmani yana bosing", "Press the key again to dictate", "Нажмите клавишу ещё раз, чтобы диктовать"),
                                   icon: "mic.fill", color: Theme.coral) }
            }
            return
        }
        guard let models, loadedID == info.id else {
            if failedID == info.id, !loading {
                // Buzilgan/chala fayl — "yuklanmoqda" deb abadiy aylantirmaymiz
                Toast.show(T("Modelni oçib bölmadi", "Couldn’t open the model", "Не удалось открыть модель"),
                           T("Sozlamalarda uni öçirib, qayta yuklab oling", "Delete it in settings and download again", "Удалите её в настройках и загрузите заново"),
                           icon: "exclamationmark.triangle.fill", color: Theme.amber,
                           actions: [ToastAction(title: T("Oçiş", "Open", "Открыть")) { SettingsWindow.show(.module(.voice)) }])
                failedID = nil   // keyingi bosishda yana bir urinib ko'ramiz
                return
            }
            if !loading { reloadModels() }
            Toast.show(T("Model yuklanmoqda…", "Loading model…", "Модель загружается…"), nil, icon: "waveform", color: Theme.coral, seconds: 1.2)
            return
        }
        let langs = langCode.isEmpty ? nil : langCode
        guard let s = ASRSession(models: models, langs: langs) else { return }
        // Oldingi sessiyadan qolgan (hali yozilmagan) matn yo'qolmasin
        flushPending()
        gen += 1
        session = s
        partial = ""; committed = ""; seconds = 0; level = 0; typedAnything = false; pendingText = ""; finishWork?.cancel(); finishWork = nil; tailGen += 1
        currentLang = s.lang ?? ""
        started = Date()
        do { try startAudio() } catch {
            lastError = error.localizedDescription
            session = nil
            VoiceHUD.shared.hide()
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
                guard e.listening else { return }
                e.seconds = Int(Date().timeIntervalSince(e.started))
                if e.seconds >= VoiceEngine.maxSeconds { e.finish() }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func flushPending() {
        guard !pendingText.isEmpty else { return }
        let t = pendingText
        pendingText = ""
        guard typeInto else { return }
        if Perms.accessibility { KeySim.typeUnicode(t) }
        else if !UserDefaults.standard.bool(forKey: "voice.axWarned") {
            UserDefaults.standard.set(true, forKey: "voice.axWarned")
            Toast.show(T("Accessibility ruxsati kerak", "Accessibility permission needed", "Нужно разрешение «Универсальный доступ»"),
                       T("Matnni kursor joyiga yoziş uçun", "To type text at the cursor", "Чтобы вводить текст в поле"),
                       icon: "lock", color: Theme.amber, actions: [ToastAction(title: T("Ruxsat beriş", "Grant", "Разрешить")) { Perms.askAccessibility() }])
        }
    }

    /// Yangi sessiya boshlanib bo'lgach yetib kelgan eski sessiya matni: holatga tegmasdan to'g'ridan-to'g'ri yoziladi
    private func typeStale(_ events: [ASREvent], _ g: Int) {
        guard !dropped.contains(g) else { return }
        var t = ""
        for e in events {
            if case .commit(let ws) = e {
                let s = ws.joined()
                if !s.isEmpty { t += (s.first?.isWhitespace == true ? "" : " ") + s }
            }
        }
        guard !t.isEmpty else { return }
        if typeInto, Perms.accessibility { KeySim.typeUnicode(t) }
        else {
            // Bufer rejimi: kechikkan matn ham yo'qolmaydi
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(t.trimmingCharacters(in: .whitespaces), forType: .string)
        }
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
        let g = gen
        queue.async { [weak self] in
            let ev = s.finish()
            Task { @MainActor in
                guard let self else { return }
                // Bu orada yangi yozuv boshlangan yoki bekor qilingan — uning HUD'i va matniga tegmaymiz
                guard self.gen == g else { self.typeStale(ev, g); return }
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
        finishWork?.cancel(); finishWork = nil; tailGen += 1
        pendingText = ""
        // Navbatda turgan audio bo'laklarining natijasi endi yozilmaydi
        dropped.insert(gen)
        if dropped.count > 64 { dropped = [gen] }
        gen += 1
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
        guard typeInto else { return }
        // Hamma matn bitta navbatdan o'tadi — tartib hech qachon almashmaydi.
        // Tugma (ayniqsa ⌥/Fn) hali bosib turilgan bo'lsa — hozir yozmaymiz, ba'zi ilovalar harflarni tushirib yuboradi.
        pendingText += t
        if !(listening && mode == .hold && finishWork == nil) { flushPending() }
    }

    // MARK: audio

    private func startAudio() throws {
        let eng = AVAudioEngine()
        // Audio moduli o'chiq bo'lsa qurilmalar ro'yxati bo'sh turadi — tanlangan mikrofon jimgina e'tiborsiz qolmasin
        if AudioModel.shared.devices.isEmpty { AudioModel.shared.refresh() }
        if !inputUID.isEmpty, let dev = AudioModel.shared.devices.first(where: { $0.uid == inputUID && $0.inputs > 0 }) {
            var id = dev.id
            if let unit = eng.inputNode.audioUnit {
                AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
            }
        }
        let input = eng.inputNode
        let inFmt = input.outputFormat(forBus: 0)
        guard inFmt.sampleRate > 0, inFmt.channelCount > 0 else { throw NSError(domain: "voice", code: 5, userInfo: [NSLocalizedDescriptionKey: "No input device"]) }
        // Kanalni o'zimiz ajratamiz: konvertor ko'p kanaldan monoga o'tkazganda qaysi kanal olinishini tanlab bo'lmaydi
        let channel = inputDevice.flatMap { inputChannels[$0.uid] } ?? 1
        guard channel >= 1, channel <= Int(inFmt.channelCount) else {
            throw NSError(domain: "voice", code: 7, userInfo: [NSLocalizedDescriptionKey:
                T("\(channel)-kanal mavjud emas — Max Ovoz sozlamalarida boşqa kanalni tanlang",
                  "Channel \(channel) is not available — pick another one in Max Ovoz settings",
                  "Канал \(channel) недоступен — выберите другой в настройках Max Ovoz")])
        }
        guard let monoFmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: inFmt.sampleRate, channels: 1, interleaved: false),
              let outFmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
              let conv = AVAudioConverter(from: monoFmt, to: outFmt) else { throw NSError(domain: "voice", code: 6, userInfo: [NSLocalizedDescriptionKey: "Audio converter"]) }
        converter = conv
        let q = queue
        let g = gen
        input.installTap(onBus: 0, bufferSize: 2048, format: inFmt) { [weak self] buf, _ in
            guard let self else { return }
            guard buf.frameLength > 0, channel <= Int(buf.format.channelCount), let src = buf.floatChannelData?[channel - 1],
                  let mono = AVAudioPCMBuffer(pcmFormat: monoFmt, frameCapacity: buf.frameLength),
                  let dst = mono.floatChannelData?[0] else { return }
            mono.frameLength = buf.frameLength
            let n = Int(buf.frameLength), stride = buf.stride
            // Daraja (HUD uchun) ham shu kanaldan
            var peak: Float = 0
            for i in 0..<n { let v = src[i * stride]; dst[i] = v; peak = max(peak, abs(v)) }
            let ratio = 16000.0 / inFmt.sampleRate
            let cap = AVAudioFrameCount(Double(buf.frameLength) * ratio) + 16
            guard let out = AVAudioPCMBuffer(pcmFormat: outFmt, frameCapacity: cap) else { return }
            var consumed = false
            var err: NSError?
            conv.convert(to: out, error: &err) { _, status in
                if consumed { status.pointee = .noDataNow; return nil }
                consumed = true; status.pointee = .haveData; return mono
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
                    if self.gen == g {
                        self.level = self.level * 0.6 + lvl * 0.4
                        if !ev.isEmpty { self.handle(ev) }
                    } else if !ev.isEmpty { self.typeStale(ev, g) }
                }
            }
        }
        eng.prepare()
        try eng.start()
        engine = eng
        // Qurilma uzilsa / almashsa dvigatel o'zi to'xtaydi — "Eshitmoqda" deb osilib qolmay, bor matn bilan yakunlaymiz
        let eid = ObjectIdentifier(eng)
        configToken = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: eng, queue: .main) { _ in
            Task { @MainActor in
                let e = VoiceEngine.shared
                guard e.listening, let cur = e.engine, ObjectIdentifier(cur) == eid, Date().timeIntervalSince(e.started) > 1 else { return }
                e.finish()
            }
        }
    }

    private func stopAudio() {
        if let t = configToken { NotificationCenter.default.removeObserver(t); configToken = nil }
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
