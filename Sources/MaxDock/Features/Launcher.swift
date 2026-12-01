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
            guard var v = power() else { return nil }
            while let c = peek(), c == "*" || c == "/" || c == "%" {
                i += 1
                guard let r = power() else { return nil }
                switch c {
                case "*": v *= r
                case "/": v /= r
                default: v = v.truncatingRemainder(dividingBy: r)
                }
            }
            return v
        }

        mutating func power() -> Double? {
            guard let b = unary() else { return nil }
            if peek() == "^" {
                i += 1
                guard let e = power() else { return nil }
                return pow(b, e)
            }
            return b
        }

        mutating func unary() -> Double? {
            if peek() == "-" { i += 1; return unary().map { -$0 } }
            if peek() == "+" { i += 1; return unary() }
            return atom()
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

    private static func loadCached() -> [String: Double] {
        (UserDefaults.standard.dictionary(forKey: "cur.rates") as? [String: Double]) ?? [:]
    }

    static func refreshIfNeeded() {
        let last = UserDefaults.standard.double(forKey: "cur.date")
        guard !fetching, Date().timeIntervalSince1970 - last > 6 * 3600 else { return }
        fetching = true
        Task {
            defer { fetching = false }
            guard let url = URL(string: "https://cbu.uz/uz/arkhiv-kursov-valyut/json/"),
                  let (data, _) = try? await URLSession.shared.data(from: url),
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

    /// "100 usd", "100$", "5000 rub to usd", "1 000 000 so'm"
    static func convert(_ q: String) -> String? {
        let s = q.lowercased().trimmingCharacters(in: .whitespaces)
        let pattern = #"^([\d\s.,]+)\s*([^\d\s]+)(?:\s*(?:to|in|>|->|da|в)\s*([^\d\s]+))?$"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges >= 3,
              let r1 = Range(m.range(at: 1), in: s), let r2 = Range(m.range(at: 2), in: s) else { return nil }
        let numStr = s[r1].replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".")
        guard let amount = Double(numStr), let from = aliases[String(s[r2])] else { return nil }
        var to = from == "UZS" ? "USD" : "UZS"
        if m.numberOfRanges >= 4, let r3 = Range(m.range(at: 3), in: s), let t = aliases[String(s[r3])] { to = t }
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
                                  subtitle: T("↩ nusxalash", "↩ copy", "↩ скопировать"), score: 10_000))
        }
        if let c = Currency.convert(q) {
            r.append(LaunchResult(kind: .currency(c), title: "≈ " + c,
                                  subtitle: T("Markaziy bank kursi · ↩ nusxalash", "Central Bank rate · ↩ copy",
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
        results = Array(r.prefix(9)) + [LaunchResult(kind: .web(q), title: T("«\(q)» — Google'da qidirish", "Search Google for “\(q)”",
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
        var list: [(String, String, () -> Void)] = [
            (T("Max Dock sozlamalari", "Max Dock settings", "Настройки Max Dock"), "Max Dock", { SettingsWindow.show() }),
            (T("Uyg'oq rejim", "Keep awake", "Не спать"), T("Mac uxlamasin — yoqish/o'chirish", "Toggle keep awake", "Вкл/выкл"),
             { AwakeModel.shared.toggle() }),
            (T("Ekrandan matn olish", "Capture text", "Текст с экрана"), "OCR", { OCR.capture() }),
            (T("Rang olish", "Pick color", "Пипетка"), "HEX", { ColorPick.pick() }),
            (T("Konvertor", "Converter", "Конвертер"), "MP3 · WAV · MP4 · JPG", { ConverterWindow.show(files: []) }),
            (T("Mac'ni uxlatish", "Sleep Mac", "Сон"), "pmset sleepnow", { Shell.run("/usr/bin/pmset", ["sleepnow"]) }),
            (T("Ekranni o'chirish", "Turn display off", "Выключить экран"), "pmset displaysleepnow",
             { Shell.run("/usr/bin/pmset", ["displaysleepnow"]) }),
        ]
        for m in ModesStore.shared.modes {
            let title: String = T("Rejim: \(m.name)", "Mode: \(m.name)", "Режим: \(m.name)")
            let sub: String = T("Ish rejimini yoqish", "Activate work mode", "Включить режим")
            list.append((title, sub, { ModesStore.shared.activate(m) }))
        }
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
        r.insert(contentsOf: files, at: webIdx)
        results = r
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
            if reveal { NSWorkspace.shared.activateFileViewerSelecting([u]) }
            else { NSWorkspace.shared.openApplication(at: u, configuration: NSWorkspace.OpenConfiguration()) }
        case .file(let u):
            if reveal { NSWorkspace.shared.activateFileViewerSelecting([u]) } else { NSWorkspace.shared.open(u) }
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
        p.setFrame(NSRect(origin: .zero, size: NSSize(width: 680, height: 470)), display: false)
        p.setFrameOrigin(ScreenGeo.centerTop(NSSize(width: 680, height: 470)))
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
            if e.modifierFlags.contains(.command), let ch = e.charactersIgnoringModifiers, let d = Int(ch), (1...9).contains(d),
               model.results.indices.contains(d - 1) {
                let r = model.results[d - 1]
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

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 20)).foregroundStyle(Theme.brand)
                TextField(T("Ilova, fayl, 25*4, 100 usd…", "Apps, files, 25*4, 100 usd…", "Приложения, файлы, 25*4, 100 usd…"),
                          text: $model.query)
                    .textFieldStyle(.plain).font(.system(size: 22, weight: .regular)).focused($focused)
                Kbd(text: HK.launcher.key?.display ?? "")
            }
            .padding(.horizontal, 18).frame(height: 62)
            if !model.results.isEmpty {
                Rectangle().fill(Theme.stroke).frame(height: 1)
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(model.results.enumerated()), id: \.element.id) { i, r in
                            LaunchRow(r: r, index: i, selected: i == model.selected)
                                .onTapGesture {
                                    LauncherController.shared.close()
                                    model.run(r)
                                }
                        }
                    }.padding(8)
                }
                .frame(maxHeight: 400)
            }
            Spacer(minLength: 0)
        }
        .frame(width: 680, height: 470, alignment: .top)
        .mask(alignment: .top) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .frame(height: model.results.isEmpty ? 62 : min(470, 63 + CGFloat(model.results.count) * 50 + 16))
        }
        .background(alignment: .top) {
            ZStack { VisualEffect(); Theme.panel.opacity(0.72) }
                .frame(height: model.results.isEmpty ? 62 : min(470, 63 + CGFloat(model.results.count) * 50 + 16))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.stroke))
        }
        .onAppear { focused = true }
    }
}

struct LaunchRow: View {
    let r: LaunchResult
    let index: Int
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            icon.frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(r.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Text(r.subtitle).font(.system(size: 11)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if index < 9 { Kbd(text: "⌘\(index + 1)") }
        }
        .padding(.horizontal, 10).frame(height: 48)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? Theme.brand.opacity(0.18) : .clear))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(selected ? Theme.brand.opacity(0.5) : .clear))
        .contentShape(Rectangle())
    }

    @ViewBuilder var icon: some View {
        switch r.kind {
        case .app(let u), .file(let u):
            Image(nsImage: IconCache.icon(u.path)).resizable()
        case .calc:
            sym("equal", Theme.brand)
        case .currency:
            sym("banknote", Theme.green)
        case .command:
            sym("bolt.fill", Theme.yellow)
        case .web:
            sym("globe", Theme.sky)
        }
    }

    func sym(_ name: String, _ c: Color) -> some View {
        RoundedRectangle(cornerRadius: 8).fill(c).overlay(Image(systemName: name).foregroundStyle(Theme.onAccent).font(.system(size: 14, weight: .bold)))
    }
}
