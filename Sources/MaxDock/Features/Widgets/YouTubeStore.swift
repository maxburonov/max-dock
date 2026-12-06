import AppKit
import Security

// MARK: - Kalit
// Kalit Keychain'da emas, faqat sizga ochiq faylda (0600) turadi: Keychain har safar Mac yoqilganda
// parol so'rar edi. Kalit YouTube Data API v3 bilan cheklangan va faqat ochiq statistikani o'qiydi.

enum YTKeychain {
    private static let service = "uz.max.dock.youtube"
    private static let account = "apikey"

    private static var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Max Dock/youtube.key")
    }

    static func get() -> String {
        if let s = try? String(contentsOf: fileURL, encoding: .utf8) {
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return migrate()
    }

    /// Eski versiyada Keychain'ga yozilgan kalit bo'lsa, so'rovsiz (jim) ko'chiradi
    private static func migrate() -> String {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne,
                                kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data,
              let v = String(data: d, encoding: .utf8), !v.isEmpty else { return "" }
        write(v)
        let del: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                  kSecAttrAccount as String: account,
                                  kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail]
        SecItemDelete(del as CFDictionary)
        return v
    }

    private static func write(_ v: String) {
        let fm = FileManager.default
        try? fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? v.data(using: .utf8)?.write(to: fileURL, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    static func set(_ v: String) {
        if v.isEmpty { try? FileManager.default.removeItem(at: fileURL) } else { write(v) }
    }
}

// MARK: - Modellar

struct YTChannel: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var handle: String
    var thumb: String?
}

struct YTSnap: Codable {
    var t: Double      // sekund (1970 dan)
    var v: Int64       // jami ko'rishlar
    var s: Int64       // obunachi (yaxlitlangan), -1 — yashirin
}

struct YTWidgetSpec: Codable, Identifiable, Equatable {
    var id: String
    var kind: String   // "s" kichik, "m" o'rta, "l" katta
    var channel: String?
}

struct YTNewSubs: Equatable {
    var count: Int64
    var at: Date
}

struct YTChannelInfo {
    var id: String
    var title: String
    var thumb: String?
    var views: Int64
    var subs: Int64
}

// MARK: - Raqamlarni chiroyli yozish

enum YTFmt {
    private static func dec(_ s: String) -> String {
        s.replacingOccurrences(of: ".", with: Locale.current.decimalSeparator ?? ".")
    }

    /// 2 604 · 48,2 ming · 1,24 mln
    static func compact(_ n: Int64) -> String {
        let k = T("ming", "K", "тыс.")
        let m = T("mln", "M", "млн")
        if n >= 1_000_000 { return dec(String(format: "%.2f", Double(n) / 1_000_000)) + " " + m }
        if n >= 100_000 { return "\(n / 1000) " + k }
        if n >= 10_000 { return dec(String(format: "%.1f", Double(n) / 1000)) + " " + k }
        return grouped(n)
    }

    static func grouped(_ n: Int64) -> String {
        let s = String(n)
        var out = ""
        for (i, ch) in s.reversed().enumerated() {
            if i > 0 && i % 3 == 0 { out.append("\u{2009}") }
            out.append(ch)
        }
        return String(out.reversed())
    }

    static func subs(_ n: Int64?) -> String {
        guard let n, n >= 0 else { return "—" }
        return "≈ " + compact(n)
    }
}

// MARK: - Ma'lumot ombori

@MainActor
final class YouTubeStore: ObservableObject {
    static let shared = YouTubeStore()

    @Published var channels: [YTChannel] = []
    @Published private(set) var snaps: [String: [YTSnap]] = [:]
    @Published var avatars: [String: NSImage] = [:]
    @Published var updated: Date?
    @Published var error: String?
    @Published var newSubs: [String: YTNewSubs] = [:]
    @Published var busy = false

    @Published private(set) var hasKey = false
    private var cachedKey = ""
    private var blockedUntil: Date?
    private var lastFetch = Date.distantPast
    private var timer: Timer?
    private var started = false

    private init() {
        if let d = UserDefaults.standard.data(forKey: "yt.channels"),
           let c = try? JSONDecoder().decode([YTChannel].self, from: d) { channels = c }
        snaps = Self.loadSnaps()
        cachedKey = YTKeychain.get()
        hasKey = !cachedKey.isEmpty
    }

    /// Kalitni Keychain'ga yozadi; keyin xotirada saqlanadi (har safar Keychain'ga murojaat qilinmaydi)
    func setKey(_ k: String) {
        cachedKey = k
        YTKeychain.set(k)
        hasKey = !k.isEmpty
        blockedUntil = nil
        error = nil
    }

    // MARK: Ishga tushirish

    func start() {
        guard !started else { return }
        started = true
        for c in channels { loadAvatar(c) }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            Task { @MainActor in YouTubeStore.shared.refresh() }
        }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        started = false
    }

    // MARK: Saqlash

    private nonisolated static let ioQueue = DispatchQueue(label: "uz.max.dock.youtube.io", qos: .utility)

    private nonisolated static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Max Dock")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("youtube.json")
    }

    private nonisolated static func loadSnaps() -> [String: [YTSnap]] {
        guard let d = try? Data(contentsOf: fileURL), let s = try? JSONDecoder().decode([String: [YTSnap]].self, from: d) else { return [:] }
        return s
    }

    private func saveSnaps() {
        let copy = snaps
        Self.ioQueue.async {
            if let d = try? JSONEncoder().encode(copy) { try? d.write(to: YouTubeStore.fileURL, options: .atomic) }
        }
    }

    private func saveChannels() {
        if let d = try? JSONEncoder().encode(channels) { UserDefaults.standard.set(d, forKey: "yt.channels") }
    }

    // MARK: Tarmoq

    /// Kesh va diskka yozishsiz sessiya: API kalit hech qayerda qolmaydi
    private nonisolated static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    private nonisolated static func request(_ items: [URLQueryItem], key: String) -> URLRequest? {
        var c = URLComponents(string: "https://www.googleapis.com/youtube/v3/channels")
        c?.queryItems = items
        guard let url = c?.url else { return nil }
        var r = URLRequest(url: url)
        r.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        return r
    }

    private nonisolated static func message(_ data: Data, _ code: Int) -> String {
        if let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let e = o["error"] as? [String: Any] {
            let reason = ((e["errors"] as? [[String: Any]])?.first?["reason"] as? String) ?? ""
            if reason == "quotaExceeded" { return T("Bugungi limit tugadi. Ertaga davom etadi.", "Today’s quota is used up. It resumes tomorrow.", "Дневной лимит исчерпан. Продолжится завтра.") }
            if reason == "keyInvalid" || code == 400 { return T("API kalit notöğri", "The API key is not valid", "API-ключ неверный") }
            if code == 403 { return T("Kalitga YouTube Data API ruxsat berilmagan", "The key isn’t allowed to use the YouTube Data API", "У ключа нет доступа к YouTube Data API") }
            if let m = e["message"] as? String { return m }
        }
        return T("Xato (\(code))", "Error (\(code))", "Ошибка (\(code))")
    }

    private nonisolated static func parse(_ data: Data) -> [YTChannelInfo] {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = o["items"] as? [[String: Any]] else { return [] }
        var out: [YTChannelInfo] = []
        for it in items {
            guard let id = it["id"] as? String else { continue }
            let st = it["statistics"] as? [String: Any] ?? [:]
            let sn = it["snippet"] as? [String: Any] ?? [:]
            guard let views = Int64(st["viewCount"] as? String ?? "") else { continue }
            let hidden = st["hiddenSubscriberCount"] as? Bool ?? false
            let subs = hidden ? -1 : (Int64(st["subscriberCount"] as? String ?? "") ?? -1)
            let thumbs = sn["thumbnails"] as? [String: Any]
            let thumb = ((thumbs?["default"] as? [String: Any])?["url"] as? String)
            out.append(YTChannelInfo(id: id, title: sn["title"] as? String ?? "", thumb: thumb, views: views, subs: subs))
        }
        return out
    }

    func refresh() {
        let key = cachedKey
        guard !channels.isEmpty, !key.isEmpty, !busy else { return }
        if let b = blockedUntil, b > Date() { return }
        guard Date().timeIntervalSince(lastFetch) >= 20 else { return }
        let ids = channels.prefix(50).map(\.id).joined(separator: ",")
        guard let req = Self.request([URLQueryItem(name: "part", value: "statistics"), URLQueryItem(name: "id", value: ids)], key: key) else { return }
        busy = true
        lastFetch = Date()
        Task {
            defer { self.busy = false }
            do {
                let (data, resp) = try await Self.session.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                guard code == 200 else {
                    self.error = Self.message(data, code)
                    // kalit noto'g'ri yoki limit tugagan bo'lsa, har daqiqa urinmaymiz
                    if code == 400 || code == 403 { self.blockedUntil = Date().addingTimeInterval(1800) }
                    return
                }
                self.apply(Self.parse(data))
            } catch {
                self.error = T("Internetga ulanib bölmadi", "Couldn’t reach the internet", "Нет подключения к интернету")
            }
        }
    }

    private func apply(_ infos: [YTChannelInfo]) {
        let now = Date().timeIntervalSince1970
        var gained: Int64 = 0
        var names: [String] = []
        for info in infos {
            var arr = snaps[info.id] ?? []
            // Faqat oldingi o'lchovdan 3 daqiqa ichida, va oxirgi 24 soatdagi eng yuqori sondan oshsagina
            if let prev = arr.last(where: { $0.s >= 0 }), now - prev.t < 180, info.subs > prev.s {
                let peak = arr.filter { now - $0.t < 86_400 && $0.s >= 0 }.map(\.s).max() ?? prev.s
                if info.subs > peak {
                    let diff = info.subs - prev.s
                    newSubs[info.id] = YTNewSubs(count: diff, at: Date())
                    gained += diff
                    names.append(channels.first(where: { $0.id == info.id })?.title ?? info.title)
                }
            }
            arr.append(YTSnap(t: now, v: info.views, s: info.subs))
            // Kesim chegarasidan oldingi eng yangi o'lchovni saqlaymiz: 48 soatlik asos yo'qolmasin
            let cutoff = now - 49 * 3600
            if let i = arr.lastIndex(where: { $0.t < cutoff }), i > 0 { arr.removeFirst(i) }
            snaps[info.id] = arr
        }
        if gained > 0 {
            Toast.show(T("+\(gained) yangi obunaçi", "+\(gained) new subscriber", "+\(gained) новый подписчик"), names.joined(separator: ", "),
                       icon: "person.crop.circle.badge.plus", color: Theme.green)
        }
        updated = Date()
        error = nil
        saveSnaps()
    }

    // MARK: Kanal qo'shish

    /// Kiritilgan matndan: @handle, havola yoki UC… identifikator
    private static func normalize(_ input: String) -> (id: String?, handle: String?) {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = s.range(of: "youtube.com/") { s = String(s[r.upperBound...]) }
        if let q = s.firstIndex(where: { $0 == "?" || $0 == "#" }) { s = String(s[..<q]) }
        if s.hasPrefix("c/") || s.hasPrefix("user/") { return (nil, nil) }
        if s.hasPrefix("channel/") { s = String(s.dropFirst(8)) }
        if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
        if s.hasPrefix("UC"), s.count == 24 { return (s, nil) }
        if s.isEmpty { return (nil, nil) }
        return (nil, s.hasPrefix("@") ? s : "@" + s)
    }

    /// Xato matnini qaytaradi, muvaffaqiyatda nil
    func addChannel(_ input: String) async -> String? {
        let key = cachedKey
        guard !key.isEmpty else { return T("Avval API kalitni kiriting", "Enter the API key first", "Сначала введите API-ключ") }
        let n = Self.normalize(input)
        var q = [URLQueryItem(name: "part", value: "snippet,statistics")]
        if let id = n.id { q.append(URLQueryItem(name: "id", value: id)) }
        else if let h = n.handle { q.append(URLQueryItem(name: "forHandle", value: h)) }
        else { return T("Kanal nomini yozing, masalan @maxbro", "Type a channel name, e.g. @maxbro", "Введите имя канала, например @maxbro") }
        guard let req = Self.request(q, key: key) else { return T("Notöğri nom", "Invalid name", "Неверное имя") }
        do {
            let (data, resp) = try await Self.session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else { return Self.message(data, code) }
            guard let info = Self.parse(data).first else { return T("Bunday kanal topilmadi", "No such channel found", "Такой канал не найден") }
            if channels.contains(where: { $0.id == info.id }) { return T("Bu kanal allaqaçon qöşilgan", "This channel is already added", "Этот канал уже добавлен") }
            let ch = YTChannel(id: info.id, title: info.title, handle: n.handle ?? "", thumb: info.thumb)
            channels.append(ch)
            saveChannels()
            loadAvatar(ch)
            apply([info])
            return nil
        } catch {
            return T("Internetga ulanib bölmadi", "Couldn’t reach the internet", "Нет подключения к интернету")
        }
    }

    func removeChannel(_ id: String) {
        channels.removeAll { $0.id == id }
        snaps[id] = nil
        newSubs[id] = nil
        saveChannels(); saveSnaps()
        YouTubeWidgets.shared.channelRemoved(id)
    }

    private func loadAvatar(_ c: YTChannel) {
        guard avatars[c.id] == nil, let t = c.thumb, let url = URL(string: t) else { return }
        Task {
            if let (d, _) = try? await Self.session.data(from: url), let img = NSImage(data: d) { self.avatars[c.id] = img }
        }
    }

    // MARK: Hisob-kitob

    func latest(_ id: String) -> YTSnap? { snaps[id]?.last }

    /// t paytdagi ko'rishlar: 5 daqiqa ichida o'lchov bo'lsa o'sha, bo'lmasa (uyqu, o'chiq turgan payt) ikki qo'shni o'lchov orasida tekis taqsimlanadi
    private static func value(_ arr: [YTSnap], at t: Double) -> Int64? {
        guard let i = arr.lastIndex(where: { $0.t <= t }) else { return nil }
        let a = arr[i]
        if t - a.t <= 300 { return a.v }
        guard i + 1 < arr.count else { return nil }
        let b = arr[i + 1]
        let f = (t - a.t) / max(1, b.t - a.t)
        return a.v + Int64(Double(b.v - a.v) * f)
    }

    /// Oxirgi `hours` soatdagi ko'rishlar. partial — ma'lumot hali to'liq yig'ilmagan
    func delta(_ id: String, hours: Double) -> (value: Int64, partial: Bool)? {
        guard let arr = snaps[id], let last = arr.last else { return nil }
        let target = last.t - hours * 3600
        if let base = Self.value(arr, at: target) { return (max(0, last.v - base), false) }
        guard let first = arr.first, first.t < last.t else { return (0, true) }
        return (max(0, last.v - first.v), true)
    }

    /// 48 ta soatlik ustun
    func hourly(_ id: String) -> [Int64] {
        var out = [Int64](repeating: 0, count: 48)
        guard let arr = snaps[id], let last = arr.last else { return out }
        for k in 0..<48 {
            let end = last.t - Double(47 - k) * 3600
            if let e = Self.value(arr, at: end), let s = Self.value(arr, at: end - 3600) { out[k] = max(0, e - s) }
        }
        return out
    }

    /// Yangi obunachi belgisi 6 soat turadi
    func freshSubs(_ id: String) -> YTNewSubs? {
        guard let n = newSubs[id], Date().timeIntervalSince(n.at) < 6 * 3600 else { return nil }
        return n
    }
}
