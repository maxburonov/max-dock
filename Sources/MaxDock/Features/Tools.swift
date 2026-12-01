import SwiftUI
import AppKit
import Vision

// MARK: - Ekrandan matn olish (OCR)

@MainActor
enum OCR {
    private static var running = false

    static func capture() {
        guard !running else { return }
        if !Perms.screen {
            Toast.show(T("Screen Recording ruxsati kerak", "Screen Recording permission needed", "Нужен доступ к записи экрана"),
                       T("Aks holda faqat ish stoli foni ko'rinadi", "Otherwise only the wallpaper is captured",
                         "Иначе снимается только обои"),
                       icon: "lock", color: Theme.orange,
                       actions: [ToastAction(title: T("Ruxsat berish", "Grant", "Разрешить")) { Perms.askScreen() }])
            return
        }
        running = true
        let file = Paths.caches.appendingPathComponent("ocr-\(UUID().uuidString).png")
        Task.detached(priority: .userInitiated) {
            // -i: tanlash, -x: ovozsiz
            Shell.run("/usr/sbin/screencapture", ["-i", "-x", file.path])
            let text = OCR.recognize(file)
            try? FileManager.default.removeItem(at: file)
            await MainActor.run {
                running = false
                OCR.finish(text)
            }
        }
    }

    nonisolated static func recognize(_ file: URL) -> String? {
        guard let img = NSImage(contentsOf: file),
              let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        req.automaticallyDetectsLanguage = true
        req.recognitionLanguages = ["en-US", "ru-RU", "uk-UA", "tr-TR", "de-DE"]
        let h = VNImageRequestHandler(cgImage: cg, options: [:])
        try? h.perform([req])
        let lines = (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        let t = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    private static func finish(_ text: String?) {
        guard let text else { return }   // bekor qilingan yoki matn yo'q
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        Toast.show(T("Matn nusxalandi", "Text copied", "Текст скопирован"), String(text.prefix(160)),
                   icon: "text.viewfinder", color: Theme.orange,
                   actions: [
                       ToastAction(title: T("Tarjima", "Translate", "Перевести")) { TranslateController.shared.show(text: text) },
                       ToastAction(title: T("Bufer tarixi", "History", "История")) { ClipboardPanelController.shared.show() },
                   ])
    }
}

// MARK: - Rang olish

@MainActor
final class ColorPick: ObservableObject {
    static let shared = ColorPick()
    @Published var recent: [String] = UserDefaults.standard.stringArray(forKey: "color.recent") ?? []
    @AppStorageCompat("color.format") var format: String = "hex"

    static func pick() { shared.pick() }

    func pick() {
        NSColorSampler().show { color in
            guard let color else { return }
            Task { @MainActor in ColorPick.shared.got(color) }
        }
    }

    private func got(_ c: NSColor) {
        let hex = c.hexString
        let out = text(for: c)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(out, forType: .string)
        recent.removeAll { $0 == hex }
        recent.insert(hex, at: 0)
        recent = Array(recent.prefix(8))
        UserDefaults.standard.set(recent, forKey: "color.recent")
        Toast.show(T("\(out) nusxalandi", "\(out) copied", "\(out) скопирован"), nil, icon: "eyedropper",
                   color: Color(nsColor: c), seconds: 1.8)
    }

    func text(for c: NSColor) -> String {
        guard format == "rgb", let s = c.usingColorSpace(.sRGB) else { return c.hexString }
        return "rgb(\(Int(s.redComponent * 255)), \(Int(s.greenComponent * 255)), \(Int(s.blueComponent * 255)))"
    }

    func copy(_ hex: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hex, forType: .string)
        Toast.show(T("\(hex) nusxalandi", "\(hex) copied", "\(hex) скопирован"), nil, icon: "eyedropper",
                   color: Color(nsColor: NSColor(hex: UInt32(hex.dropFirst(), radix: 16) ?? 0)), seconds: 1.4)
    }
}

// MARK: - Tarjima

@MainActor
final class TranslateModel: ObservableObject {
    @Published var source = ""
    @Published var result = ""
    @Published var detected = ""
    @Published var busy = false
    @Published var error: String?
    @Published var target: String = UserDefaults.standard.string(forKey: "tr.target") ?? Lang.current.rawValue {
        didSet { UserDefaults.standard.set(target, forKey: "tr.target"); run() }
    }
    private var task: Task<Void, Never>?

    static let langs: [(String, String)] = [("uz", "O'zbekcha"), ("ru", "Русский"), ("en", "English"), ("tr", "Türkçe"),
                                            ("kk", "Қазақша"), ("tg", "Тоҷикӣ"), ("ar", "العربية"), ("de", "Deutsch")]

    func run() {
        task?.cancel()
        let text = source
        guard !text.isEmpty else { return }
        busy = true
        error = nil
        var tl = target
        task = Task {
            do {
                var (r, det) = try await Translator.translate(text, to: tl)
                // Matn allaqachon shu tilda bo'lsa — inglizchaga (yoki o'zbekchaga)
                if det == tl {
                    tl = tl == "en" ? "uz" : "en"
                    (r, det) = try await Translator.translate(text, to: tl)
                }
                guard !Task.isCancelled else { return }
                result = r
                detected = det
            } catch {
                if !Task.isCancelled {
                    self.error = T("Tarjima qilinmadi — internetni tekshiring", "Translation failed — check internet",
                                   "Не удалось перевести — проверьте интернет")
                }
            }
            busy = false
        }
    }
}

enum Translator {
    static func translate(_ text: String, to tl: String) async throws -> (String, String) {
        var c = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        c.queryItems = [URLQueryItem(name: "client", value: "gtx"), URLQueryItem(name: "sl", value: "auto"),
                        URLQueryItem(name: "tl", value: tl), URLQueryItem(name: "dt", value: "t"),
                        URLQueryItem(name: "q", value: String(text.prefix(4500)))]
        guard let url = c.url else { throw URLError(.badURL) }
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [Any],
              let parts = json.first as? [Any] else { throw URLError(.cannotParseResponse) }
        let out = parts.compactMap { ($0 as? [Any])?.first as? String }.joined()
        let det = (json.count > 2 ? json[2] as? String : nil) ?? ""
        return (out, det)
    }
}

@MainActor
final class TranslateController {
    static let shared = TranslateController()
    let model = TranslateModel()
    private var panel: FloatingPanel?
    private let keys = KeyMonitor()

    /// ⌃⌥T — belgilangan matnni oladi
    func translateSelection() {
        guard Perms.accessibility else {
            Toast.show(T("Accessibility ruxsati kerak", "Accessibility permission needed", "Нужен Универсальный доступ"),
                       icon: "lock", color: Theme.lightBlue,
                       actions: [ToastAction(title: T("Ruxsat berish", "Grant", "Разрешить")) { Perms.askAccessibility() }])
            return
        }
        Task { @MainActor in
            guard let t = await Selection.copySelectedText() else {
                Toast.show(T("Avval matnni belgilang", "Select some text first", "Сначала выделите текст"),
                           icon: "character.bubble", color: Theme.lightBlue, seconds: 1.6)
                return
            }
            show(text: t)
        }
    }

    func show(text: String) {
        model.source = text
        model.result = ""
        model.run()
        let p = panel ?? FloatingPanel()
        panel = p
        p.setRoot(TranslateView(model: model, close: { [weak self] in self?.close() }))
        let m = NSEvent.mouseLocation
        let s = ScreenGeo.mouseScreen.visibleFrame
        let size = p.frame.size
        p.setFrameOrigin(NSPoint(x: min(max(m.x - size.width / 2, s.minX + 8), s.maxX - size.width - 8),
                                 y: min(max(m.y - size.height - 16, s.minY + 8), s.maxY - size.height - 8)))
        p.onResignKey = { [weak self] in self?.close() }
        p.makeKeyAndOrderFront(nil)
        keys.start { [weak self] e in
            if e.keyCode == 53 { self?.close(); return true }
            return false
        }
    }

    func close() {
        keys.stop()
        panel?.onResignKey = nil
        panel?.orderOut(nil)
    }

    func replace() {
        let r = model.result
        close()
        guard !r.isEmpty else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)
            await Selection.type(r)
        }
    }
}

struct TranslateView: View {
    @ObservedObject var model: TranslateModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ModuleBadge(module: .translate, size: 22)
                Text(T("Tarjima", "Translate", "Перевод")).font(.system(size: 14, weight: .bold))
                if !model.detected.isEmpty {
                    Text("\(model.detected.uppercased()) →").font(.system(size: 11)).foregroundStyle(Theme.muted)
                }
                Spacer()
                Picker("", selection: $model.target) {
                    ForEach(TranslateModel.langs, id: \.0) { l in Text(l.1).tag(l.0) }
                }.labelsHidden().frame(width: 130)
            }
            Text(model.source).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(3)
            Divider().overlay(Theme.stroke)
            ScrollView {
                Group {
                    if model.busy { ProgressView().controlSize(.small) }
                    else if let e = model.error { Text(e).foregroundStyle(Theme.coral) }
                    else { Text(model.result).textSelection(.enabled) }
                }
                .font(.system(size: 15))
                .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(minHeight: 60, maxHeight: 220)
            HStack {
                Button(T("Nusxalash", "Copy", "Копировать")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.result, forType: .string)
                    close()
                }.buttonStyle(AccentButtonStyle(color: Theme.lightBlue))
                Button(T("O'rniga qo'yish", "Replace", "Заменить")) { TranslateController.shared.replace() }
                    .buttonStyle(GhostButtonStyle())
                Spacer()
                Kbd(text: "⎋")
            }
        }
        .padding(14)
        .frame(width: 420)
        .glass(16)
    }
}
