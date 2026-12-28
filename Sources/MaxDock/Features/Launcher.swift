import SwiftUI
import AppKit

// MARK: - Tezkor ishga tushirgich (⌥Space)

struct LaunchResult: Identifiable {
    enum Kind { case app(URL), file(URL), calc(String), currency(String), command(String, () -> Void), web(String) }
    let id = UUID()
    let kind: Kind
    let title: String
    let subtitle: String
    let score: Int
}

@MainActor
final class AppIndex {
    static let shared = AppIndex()
    private(set) var apps: [(name: String, url: URL)] = []
    private var built = Date.distantPast
    private var building = false

    func refreshIfNeeded() {
        guard !building, Date().timeIntervalSince(built) > 120 else { return }
        building = true
        Task.detached(priority: .utility) {
            let list = AppIndex.scan()
            await MainActor.run {
                AppIndex.shared.apps = list
                AppIndex.shared.built = Date()
                AppIndex.shared.building = false
            }
        }
    }

    nonisolated static func scan() -> [(name: String, url: URL)] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let roots = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
                     "\(home)/Applications", "/System/Library/CoreServices/Applications"]
        var seen = Set<String>()
        var out: [(name: String, url: URL)] = []
        func add(_ u: URL) {
            let key = u.resolvingSymlinksInPath().path
            guard !seen.contains(key) else { return }
            seen.insert(key)
            out.append((name: fm.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: ""), url: u))
        }
        for r in roots {
            guard let items = try? fm.contentsOfDirectory(at: URL(fileURLWithPath: r), includingPropertiesForKeys: nil,
                                                          options: [.skipsHiddenFiles]) else { continue }
            for u in items {
                if u.pathExtension == "app" { add(u) }
                else if (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                        let sub = try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                    for s in sub where s.pathExtension == "app" { add(s) }
                }
            }
        }
        add(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
        return out
    }
}

/// Oddiy va xavfsiz hisob-kitob: + - * / ^ % ( )
enum Calc {
    static func eval(_ s: String) -> Double? {
        let src = s.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/").replacingOccurrences(of: " ", with: "")
        guard !src.isEmpty, src.contains(where: { "+-*/^%".contains($0) }),
              src.allSatisfy({ "0123456789.+-*/^%()".contains($0) }) else { return nil }
        var p = Parser(chars: Array(src))
        guard let v = p.expr(), p.i == p.chars.count, v.isFinite else { return nil }
        return v
    }

    struct Parser {
        let chars: [Character]
        var i = 0

        mutating func peek() -> Character? { i < chars.count ? chars[i] : nil }

        mutating func expr() -> Double? {
            guard var v = term() else { return nil }
            while let c = peek(), c == "+" || c == "-" {
                i += 1
                guard let r = term() else { return nil }
                v = c == "+" ? v + r : v - r
            }
            return v
        }

        mutating func term() -> Double? {
            guard var v = unary() else { return nil }
            while let c = peek(), c == "*" || c == "/" || c == "%" {
                i += 1
                guard let r = unary() else { return nil }
                switch c {
                case "*": v *= r
                case "/": v /= r
                default: v = v.truncatingRemainder(dividingBy: r)
                }
            }
            return v
        }

        mutating func power() -> Double? {
            guard let b = atom() else { return nil }
            if peek() == "^" {
                i += 1
                // Daraja ko'rsatkichi manfiy bo'lishi mumkin (2^-1); o'ngdan chapga: 2^3^2 = 2^9
                guard let e = unary() else { return nil }
                return pow(b, e)
            }
            return b
        }

        /// Unar minus darajadan pastroq: -2^2 = -4 (matematikadagidek)
        mutating func unary() -> Double? {
            if peek() == "-" { i += 1; return unary().map { -$0 } }
            if peek() == "+" { i += 1; return unary() }
            return power()
        }

        mutating func atom() -> Double? {
            if peek() == "(" {
                i += 1
                let v = expr()
                guard peek() == ")" else { return nil }
                i += 1
                return v
            }
            let start = i
            while let c = peek(), c.isNumber || c == "." { i += 1 }
            guard i > start else { return nil }
            return Double(String(chars[start..<i]))
        }
    }

    static func format(_ v: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 8
        f.groupingSeparator = " "
        f.decimalSeparator = "."
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }
}

/// O'zbekiston Markaziy banki kurslari (kuniga bir marta yangilanadi)
@MainActor
enum Currency {
    private static var rates: [String: Double] = loadCached()
    private static var fetching = false
    private static var lastAttempt = 0.0

    private static func loadCached() -> [String: Double] {
        (UserDefaults.standard.dictionary(forKey: "cur.rates") as? [String: Double]) ?? [:]
    }

    static func refreshIfNeeded() {
        let last = UserDefaults.standard.double(forKey: "cur.date")
        let now = Date().timeIntervalSince1970
        // Internet yo'q paytda har ochishda qayta so'ramaymiz — 10 daqiqa tanaffus
        guard !fetching, now - last > 6 * 3600, now - lastAttempt > 600,
              let url = URL(string: "https://cbu.uz/uz/arkhiv-kursov-valyut/json/") else { return }
        fetching = true
        lastAttempt = now
        let req = URLRequest(url: url, timeoutInterval: 10)
        Task {
            defer { fetching = false }
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
            var r: [String: Double] = ["UZS": 1]
            for x in arr {
                guard let ccy = x["Ccy"] as? String, let rate = Double("\(x["Rate"] ?? "")"),
                      let nom = Double("\(x["Nominal"] ?? "1")"), nom > 0 else { continue }
                r[ccy.uppercased()] = rate / nom
            }
            guard r.count > 5 else { return }
            rates = r
            UserDefaults.standard.set(r, forKey: "cur.rates")
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "cur.date")
        }
    }

    static let aliases: [String: String] = [
        "$": "USD", "usd": "USD", "dollar": "USD", "dollar.": "USD", "доллар": "USD",
        "€": "EUR", "eur": "EUR", "euro": "EUR", "евро": "EUR",
        "₽": "RUB", "rub": "RUB", "rubl": "RUB", "руб": "RUB", "рубль": "RUB",
        "uzs": "UZS", "so'm": "UZS", "som": "UZS", "sum": "UZS", "сум": "UZS",
        "kzt": "KZT", "tenge": "KZT", "gbp": "GBP", "cny": "CNY", "yuan": "CNY", "try": "TRY", "aed": "AED",
        "jpy": "JPY", "krw": "KRW",
    ]

    /// "1 000 000", "1,000.50", "1.000.000", "12,5" — guruhlash belgilarini tashlab, sonni o'qiydi
    static func number(_ raw: String) -> Double? {
        var t = String(raw.filter { !$0.isWhitespace })   // uzilmas bo'sh joy ham
        let commas = t.filter { $0 == "," }.count, dots = t.filter { $0 == "." }.count
        if commas > 0 && dots > 0 {
            // Oxirgi kelgani — kasr belgisi, ikkinchisi — guruhlash
            let dec: Character = (t.lastIndex(of: ",") ?? t.startIndex) > (t.lastIndex(of: ".") ?? t.startIndex) ? "," : "."
            t = String(t.filter { $0 == dec || $0.isNumber }).replacingOccurrences(of: String(dec), with: ".")
        } else if commas > 1 || dots > 1 {
            t = String(t.filter { $0.isNumber })
        } else {
            t = t.replacingOccurrences(of: ",", with: ".")
        }
        return Double(t)
    }

    /// "100 usd", "100$", "5000 rub to usd", "1 000 000 so'm"
    static func convert(_ q: String) -> String? {
        let s = q.lowercased().trimmingCharacters(in: .whitespaces)
        let pattern = #"^([\d\s.,]+)\s*([^\d\s]+)(?:\s*(?:to|in|>|->|da|в)\s*([^\d\s]+))?$"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges >= 3,
              let r1 = Range(m.range(at: 1), in: s), let r2 = Range(m.range(at: 2), in: s) else { return nil }
        func code(_ t: String) -> String? { aliases[t] ?? (rates[t.uppercased()] != nil ? t.uppercased() : nil) }
        guard let amount = number(String(s[r1])), let from = code(String(s[r2])) else { return nil }
        var to = from == "UZS" ? "USD" : "UZS"
        if m.numberOfRanges >= 4, let r3 = Range(m.range(at: 3), in: s) {
            // Noma'lum valyuta so'ralsa — jimgina so'mga o'girib, noto'g'ri javob ko'rsatmaymiz
            guard let t = code(String(s[r3])) else { return nil }
            to = t
        }
        guard let rf = rates[from], let rt = rates[to], rt > 0 else {
            refreshIfNeeded()
            return nil
        }
        let v = amount * rf / rt
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = " "
        f.maximumFractionDigits = to == "UZS" ? 0 : 2
        return "\(f.string(from: NSNumber(value: v)) ?? "\(v)") \(to)"
    }
}

@MainActor
final class LauncherModel: ObservableObject {
    @Published var query = "" { didSet { search() } }
    @Published var results: [LaunchResult] = []
    @Published var selected = 0
    private var fileQuery: NSMetadataQuery?
    private var fileWork: DispatchWorkItem?
    private var obs: NSObjectProtocol?
    private var usage: [String: Int] = UserDefaults.standard.dictionary(forKey: "launch.usage") as? [String: Int] ?? [:]

    func reset() {
        query = ""
        selected = 0
        AppIndex.shared.refreshIfNeeded()
        Currency.refreshIfNeeded()
    }

    func search() {
        selected = 0
        let q = query.trimmingCharacters(in: .whitespaces)
        stopFileQuery()
        guard !q.isEmpty else { results = []; return }
        var r: [LaunchResult] = []
        if let v = Calc.eval(q) {
            r.append(LaunchResult(kind: .calc(Calc.format(v)), title: "= " + Calc.format(v),
                                  subtitle: T("↩ nusxalaş", "↩ copy", "↩ скопировать"), score: 10_000))
        }
        if let c = Currency.convert(q) {
            r.append(LaunchResult(kind: .currency(c), title: "≈ " + c,
                                  subtitle: T("Markaziy bank kursi · ↩ nusxalaş", "Central Bank rate · ↩ copy",
                                              "Курс ЦБ · ↩ скопировать"), score: 9_000))
        }
        let ql = q.lowercased()
        for a in AppIndex.shared.apps {
            let s = LauncherModel.score(a.name.lowercased(), ql)
            if s > 0 {
                r.append(LaunchResult(kind: .app(a.url), title: a.name, subtitle: a.url.deletingLastPathComponent().path,
                                      score: s + min(400, (usage[a.url.path] ?? 0) * 40)))
            }
        }
        for (name, sub, run) in commands() where LauncherModel.score(name.lowercased(), ql) > 0 {
            r.append(LaunchResult(kind: .command(name, run), title: name, subtitle: sub,
                                  score: LauncherModel.score(name.lowercased(), ql) - 50))
        }
        r.sort { $0.score > $1.score }
        results = Array(r.prefix(9)) + [LaunchResult(kind: .web(q), title: T("«\(q)» — Googleʼda qidiriş", "Search Google for “\(q)”",
                                                                              "Искать «\(q)» в Google"),
                                                     subtitle: "google.com", score: 0)]
        if q.count >= 2 { scheduleFileQuery(q) }
    }

    static func score(_ name: String, _ q: String) -> Int {
        if name == q { return 1000 }
        if name.hasPrefix(q) { return 800 - min(200, name.count) }
        let words = name.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "." })
        if words.contains(where: { $0.hasPrefix(q) }) { return 600 }
        // Bosh harflar: "lp" → "Logic Pro"
        let initials = String(words.compactMap(\.first))
        if initials.hasPrefix(q) { return 550 }
        if name.contains(q) { return 400 }
        // Ketma-ket harflar
        var it = name.makeIterator()
        var matched = 0
        for c in q {
            while let n = it.next() { if n == c { matched += 1; break } }
        }
        return matched == q.count && q.count >= 3 ? 150 : 0
    }

    func commands() -> [(String, String, () -> Void)] {
        let list: [(String, String, () -> Void)] = [
            (T("Max Dock sozlamalari", "Max Dock settings", "Настройки Max Dock"), "Max Dock", { SettingsWindow.show() }),
            (T("Uyğoq rejim", "Keep awake", "Не спать"), T("Mac uxlamasin — yoqiş/öçiriş", "Toggle keep awake", "Вкл/выкл"),
             { AwakeModel.shared.toggle() }),
            (T("Max Finder", "Max Finder", "Max Finder"), T("Fayl menejerini oçiş", "Open the file manager", "Открыть файловый менеджер"), { FinderWindow.show() }),
            (T("Bufer tarixi", "Clipboard history", "История буфера"), HK.clipHistory.key?.display ?? "", { ClipboardPanelController.shared.toggle() }),
            (T("Hozir tartiblaş", "Tidy now", "Разложить сейчас"), T("Yuklanmalar va Iş stoli", "Downloads and Desktop", "Загрузки и Рабочий стол"), { TidyModel.shared.run(manual: true) }),
            (T("Konvertor", "Converter", "Конвертер"), "MP3 · WAV · MP4 · JPG", { ConverterWindow.show(files: []) }),
            (T("Macʼni uxlatiş", "Sleep Mac", "Сон"), "pmset sleepnow", { Shell.run("/usr/bin/pmset", ["sleepnow"]) }),
            (T("Ekranni öçiriş", "Turn display off", "Выключить экран"), "pmset displaysleepnow",
             { Shell.run("/usr/bin/pmset", ["displaysleepnow"]) }),
        ]
        return list
    }

    // Fayllar — Spotlight orqali
    private func scheduleFileQuery(_ q: String) {
        fileWork?.cancel()
        let w = DispatchWorkItem { Task { @MainActor [weak self] in self?.runFileQuery(q) } }
        fileWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }

    private func runFileQuery(_ q: String) {
        guard q == query.trimmingCharacters(in: .whitespaces) else { return }
        let mq = NSMetadataQuery()
        mq.predicate = NSPredicate(format: "%K CONTAINS[cd] %@", NSMetadataItemFSNameKey, q)
        mq.searchScopes = [NSMetadataQueryUserHomeScope]
        mq.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemFSContentChangeDateKey, ascending: false)]
        obs = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: mq, queue: .main) { _ in
            Task { @MainActor [weak self] in self?.collectFiles(q) }
        }
        fileQuery = mq
        mq.start()
    }

    private func collectFiles(_ q: String) {
        guard let mq = fileQuery else { return }
        mq.disableUpdates()
        var files: [LaunchResult] = []
        let n = min(mq.resultCount, 200)
        for i in 0..<n {
            guard files.count < 6, let item = mq.result(at: i) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { continue }
            if path.contains("/Library/") || path.hasSuffix(".app") || path.contains("/.") { continue }
            let u = URL(fileURLWithPath: path)
            files.append(LaunchResult(kind: .file(u), title: u.lastPathComponent,
                                      subtitle: (u.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath, score: 100))
        }
        stopFileQuery()
        guard q == query.trimmingCharacters(in: .whitespaces), !files.isEmpty else { return }
        var r = results
        let webIdx = r.lastIndex(where: { if case .web = $0.kind { return true } else { return false } }) ?? r.count
        // Kech kelgan fayllar tanlovni surib yubormasin: Enter foydalanuvchi ko'rib turgan qatorni ochishi kerak
        let selID = r.indices.contains(selected) ? r[selected].id : nil
        r.insert(contentsOf: files, at: webIdx)
        results = r
        if let selID, let i = r.firstIndex(where: { $0.id == selID }) { selected = i }
    }

    private func stopFileQuery() {
        fileQuery?.stop()
        fileQuery = nil
        if let o = obs { NotificationCenter.default.removeObserver(o) }
        obs = nil
    }

    func run(_ r: LaunchResult, reveal: Bool = false) {
        switch r.kind {
        case .app(let u):
            usage[u.path, default: 0] += 1
            UserDefaults.standard.set(usage, forKey: "launch.usage")
            if reveal { RevealInFinder.show([u]) }
            else { NSWorkspace.shared.openApplication(at: u, configuration: NSWorkspace.OpenConfiguration()) }
        case .file(let u):
            if reveal { RevealInFinder.show([u]) } else { NSWorkspace.shared.open(u) }
        case .calc(let v), .currency(let v):
            let num = v.components(separatedBy: " ").filter { Double($0.replacingOccurrences(of: " ", with: "")) != nil }.joined()
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(num.isEmpty ? v : num, forType: .string)
            Toast.show(T("Nusxalandi", "Copied", "Скопировано"), v, icon: "number", color: Theme.brand, seconds: 1.4)
        case .command(_, let run):
            run()
        case .web(let q):
            var c = URLComponents(string: "https://www.google.com/search")!
            c.queryItems = [URLQueryItem(name: "q", value: q)]
            if let u = c.url { NSWorkspace.shared.open(u) }
        }
    }
}

@MainActor
final class LauncherController {
    static let shared = LauncherController()
    private var panel: FloatingPanel?
    private let keys = KeyMonitor()
    let model = LauncherModel()

    func toggle() {
        if let p = panel, p.isVisible { close() } else { show() }
    }

    func show() {
        let p = panel ?? FloatingPanel()
        panel = p
        model.reset()
        p.setRoot(LauncherView(model: model))
        p.setFrame(NSRect(origin: .zero, size: NSSize(width: 700, height: 470)), display: false)
        p.setFrameOrigin(ScreenGeo.centerTop(NSSize(width: 700, height: 470)))
        p.onResignKey = { [weak self] in self?.close() }
        p.makeKeyAndOrderFront(nil)
        keys.start { [weak self] e in self?.handle(e) ?? false }
    }

    func close() {
        keys.stop()
        panel?.onResignKey = nil
        panel?.orderOut(nil)
    }

    private func handle(_ e: NSEvent) -> Bool {
        let n = model.results.count
        switch Int(e.keyCode) {
        case 53: close(); return true
        case 125: if n > 0 { model.selected = min(n - 1, model.selected + 1) }; return true
        case 126: model.selected = max(0, model.selected - 1); return true
        case 36, 76:
            guard model.results.indices.contains(model.selected) else { return true }
            let r = model.results[model.selected]
            close()
            model.run(r, reveal: e.modifierFlags.contains(.command))
            return true
        default:
            if e.modifierFlags.contains(.command), let d = ClipboardPanelController.digitKeys.firstIndex(of: Int(e.keyCode)),
               model.results.indices.contains(d) {
                let r = model.results[d]
                close()
                model.run(r)
                return true
            }
            return false
        }
    }
}

struct LauncherView: View {
    @ObservedObject var model: LauncherModel
    @FocusState private var focused: Bool

    var height: CGFloat {
        model.results.isEmpty ? 68 : min(470, 69 + CGFloat(model.results.count) * 54 + 18)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Image(systemName: "magnifyingglass").font(.system(size: 21, weight: .medium)).foregroundStyle(Theme.brand)
                    TextField(T("Ilova, fayl, 25*4, 100 usd…", "Apps, files, 25*4, 100 usd…", "Приложения, файлы, 25*4, 100 usd…"),
                              text: $model.query)
                        .textFieldStyle(.plain).font(.system(size: 23, weight: .regular)).focused($focused)
                    if let k = HK.launcher.key?.display { Kbd(text: k) }
                }
                .padding(.horizontal, 22).frame(height: 68)
                if !model.results.isEmpty {
                    Rectangle().fill(Theme.stroke).frame(height: 0.5).padding(.horizontal, 14)
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 2) {
                                ForEach(Array(model.results.enumerated()), id: \.element.id) { i, r in
                                    LaunchRow(r: r, index: i, selected: i == model.selected)
                                        .id(r.id)
                                        .onTapGesture {
                                            LauncherController.shared.close()
                                            model.run(r)
                                        }
                                }
                            }.padding(10)
                        }
                        // ↓/↑ bilan tanlangan qator doim ko'rinib turadi
                        .onChange(of: model.selected) { i in
                            if model.results.indices.contains(i) { proxy.scrollTo(model.results[i].id) }
                        }
                    }
                }
            }
            .frame(height: height, alignment: .top)
            .glass(28)
            Spacer(minLength: 0)
        }
        .frame(width: 700, height: 470, alignment: .top)
        .onAppear { focused = true }
    }
}

struct LaunchRow: View {
    let r: LaunchResult
    let index: Int
    let selected: Bool

    var body: some View {
        HStack(spacing: 14) {
            icon.frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.title).font(.system(size: 14.5, weight: selected ? .semibold : .medium)).lineLimit(1)
                Text(r.subtitle).font(.system(size: 11.5)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if index < 9 { Kbd(text: "⌘\(index + 1)") }
        }
        .padding(.horizontal, 12).frame(height: 52)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(selected ? Color.white.opacity(0.16) : .clear))
        .contentShape(Rectangle())
    }

    @ViewBuilder var icon: some View {
        switch r.kind {
        case .app(let u), .file(let u):
            Image(nsImage: IconCache.icon(u.path)).resizable()
        case .calc:
            Badge(icon: "equal", color: Theme.brand, size: 34)
        case .currency:
            Badge(icon: "banknote", color: Theme.green, size: 34)
        case .command:
            Badge(icon: "bolt.fill", color: Theme.orange, size: 34)
        case .web:
            Badge(icon: "globe", color: Theme.blue, size: 34)
        }
    }
}
