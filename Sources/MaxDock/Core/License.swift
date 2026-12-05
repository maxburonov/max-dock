import SwiftUI
import AppKit
import CryptoKit
import IOKit

// MARK: - Litsenziya: kalit birinchi Mac'ga bog'lanadi, imzo Ed25519 bilan tekshiriladi

enum LicenseConfig {
    static let product = "maxdock"
    // Kodga joylangan — Info.plist'ni o'zgartirib aylanib o'tib bo'lmaydi
    static let server = "https://kalit.maxsoft.workers.dev"
    static let publicKey = "kWVgG3aJeIiGqN+WNHz2C4P9+ZbK5gIn/AqJhy5SLLY="
    static let enabled = true
}

struct LicensePayload: Codable, Equatable {
    let k: String      // kalit
    let p: String      // mahsulot
    let m: String      // Mac raqami (xesh)
    let n: String      // kimga
    let t: Int         // berilgan vaqt
    let e: Int?        // muddat tugashi (sekund), 0 yoki yo'q — muddatsiz

    var isExpired: Bool { (e ?? 0) > 0 && Date().timeIntervalSince1970 > Double(e ?? 0) }
}

enum LicenseCore {
    /// Mac'ning o'zgarmas raqami (IOPlatformUUID) — xeshlangan holda
    static let machineID: String = {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { IOObjectRelease(service) }
        let uuid = (IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String) ?? ""
        let digest = SHA256.hash(data: Data(("max:" + uuid).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }()

    static var fileURL: URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Max Dock", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("license.key")
    }

    static func b64url(_ s: Substring) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        return Data(base64Encoded: t)
    }

    /// Imzo, mahsulot va Mac raqami to'g'ri bo'lsa — payload
    static func verify(_ license: String) -> LicensePayload? {
        let parts = license.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard parts.count == 2, let body = b64url(parts[0]), let sig = b64url(parts[1]),
              let pkData = Data(base64Encoded: LicenseConfig.publicKey),
              let pk = try? Curve25519.Signing.PublicKey(rawRepresentation: pkData),
              pk.isValidSignature(sig, for: body),
              let payload = try? JSONDecoder().decode(LicensePayload.self, from: body),
              payload.p == LicenseConfig.product, payload.m == machineID else { return nil }
        return payload
    }

    static func load() -> String? { try? String(contentsOf: fileURL, encoding: .utf8) }
    static func save(_ s: String) { try? s.write(to: fileURL, atomically: true, encoding: .utf8) }
    static func remove() { try? FileManager.default.removeItem(at: fileURL) }
}

@MainActor
final class LicenseModel: ObservableObject {
    static let shared = LicenseModel()

    @Published private(set) var payload: LicensePayload?
    @Published var busy = false
    @Published var error: String?

    var isValid: Bool { !LicenseConfig.enabled || (Shield.intact && (payload.map { !$0.isExpired } ?? false)) }

    private var timer: Timer?

    private init() {
        if let s = LicenseCore.load() { payload = LicenseCore.verify(s) }
        if !Shield.intact {
            error = LicenseModel.message("tampered")
        } else if payload?.isExpired == true {
            error = LicenseModel.message("expired")
            DispatchQueue.main.async { LicenseModel.shared.recheckIfNeeded(force: true) }
        }
        // Uzoq ochiq turgan ilova ham vaqti-vaqti bilan tekshirsin
        let t = Timer(timeInterval: 12 * 3600, repeats: true) { _ in
            Task { @MainActor in LicenseModel.shared.tick() }
        }
        t.tolerance = 600
        RunLoop.main.add(t, forMode: .common)
        timer = t
        scheduleExpiry()
    }

    private var expiryTimer: Timer?

    /// Muddat tugaganda ekran darhol yangilansin
    private func scheduleExpiry() {
        expiryTimer?.invalidate()
        guard let e = payload?.e, e > 0 else { return }
        let at = Date(timeIntervalSince1970: Double(e) + 1)
        guard at > Date() else { return }
        let t = Timer(fire: at, interval: 0, repeats: false) { _ in
            Task { @MainActor in LicenseModel.shared.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        expiryTimer = t
    }

    func tick() {
        if payload?.isExpired == true {
            objectWillChange.send()
            error = LicenseModel.message("expired")
            AppController.shared.licenseChanged()
            recheckIfNeeded(force: true)   // balki muddat uzaytirilgan
        } else {
            recheckIfNeeded()
        }
    }

    func activate(_ key: String, silent: Bool = false) {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty, let url = URL(string: LicenseConfig.server + "/v1/activate") else { return }
        if !silent { busy = true; error = nil }
        Task {
            defer { if !silent { busy = false } }
            var req = URLRequest(url: url, timeoutInterval: 20)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            let body: [String: String] = ["key": k, "product": LicenseConfig.product, "machine": LicenseCore.machineID,
                                          "host": MacName.value]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            do {
                let (data, _) = try await URLSession.shared.data(for: req)
                let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                if let lic = obj["license"] as? String, let p = LicenseCore.verify(lic), !p.isExpired {
                    let wasValid = isValid
                    LicenseCore.save(lic)
                    withAnimation(.spring()) { payload = p }
                    error = Shield.intact ? nil : LicenseModel.message("tampered")
                    scheduleExpiry()
                    if !wasValid { AppController.shared.licenseChanged() }
                } else if !silent {
                    error = LicenseModel.message(obj["error"] as? String)
                }
            } catch where silent {
            } catch {
                self.error = T("Internetga ulanib bölmadi. Ulanişni tekşirib, qayta urinib köring.",
                               "Couldn't reach the server. Check your internet and try again.",
                               "Нет связи с сервером. Проверьте интернет и попробуйте снова.")
            }
        }
    }

    /// Har 3 kunda bir marta: kalit bekor qilinganmi? (Internet yo'q bo'lsa — ishlashda davom etadi)
    func recheckIfNeeded(force: Bool = false) {
        guard LicenseConfig.enabled, let p = payload,
              force || Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: "licenseChecked") > 3 * 86400,
              let url = URL(string: LicenseConfig.server + "/v1/check") else { return }
        Task {
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["key": p.k, "machine": p.m])
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "licenseChecked")
            if obj["revoked"] as? Bool == true && obj["missing"] as? Bool != true {
                LicenseCore.remove()
                withAnimation(.spring()) { payload = nil }
                error = LicenseModel.message((obj["expired"] as? Bool) == true ? "expired" : "revoked")
            } else if obj["ok"] as? Bool == true, let ms = obj["expires"] as? Double,
                      Int(ms / 1000) != (p.e ?? 0) {
                // Muddat o'zgartirilgan — yangi imzolangan kalitni jimgina olamiz
                activate(p.k, silent: true)
            }
        }
    }

    static func message(_ code: String?) -> String {
        switch code {
        case "not-found": return T("Bunday kalit topilmadi. Kalitni töğri kiritganingizni tekşiring.",
                                   "Key not found. Please check it.", "Ключ не найден. Проверьте его.")
        case "used": return T("Bu kalit boşqa kompyuterda faollaştirilgan.", "This key is already activated on another Mac.",
                              "Этот ключ уже активирован на другом Mac.")
        case "tampered": return T("Dastur fayli özgartirilgan. Max Dockʼni rasmiy havoladan qayta yuklab örnating.",
                                  "The app file has been modified. Please reinstall Max Dock from the official link.",
                                  "Файл приложения изменён. Переустановите Max Dock с официальной ссылки.")
        case "expired": return T("Bu kalitning muddati tugagan. Yangi kalit oling.", "This key has expired. Please get a new key.",
                                 "Срок действия ключа истёк. Получите новый ключ.")
        case "revoked": return T("Bu kalit bekor qilingan.", "This key has been revoked.", "Этот ключ отозван.")
        case "wrong-product": return T("Bu kalit boşqa Max dasturi uçun.", "This key is for another Max app.",
                                       "Этот ключ для другого приложения Max.")
        default: return T("Faollaştirib bölmadi. Keyinroq urinib köring.", "Activation failed. Try again later.",
                          "Не удалось активировать. Попробуйте позже.")
        }
    }
}

// MARK: - Faollashtirish oynasi

@MainActor
enum ActivationWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 520),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = NSColor(hex: 0x15171C)
            w.isMovableByWindowBackground = true
            w.contentView = NSHostingView(rootView: ActivationView().environment(\.colorScheme, .dark).langDirection())
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    static func close() { window?.close() }
}

struct ActivationView: View {
    @ObservedObject var license = LicenseModel.shared
    @State private var key = ""

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 104, height: 104)
            Text(T("Max Dockʼni faollaştiring", "Activate Max Dock", "Активируйте Max Dock"))
                .font(.system(size: 30, weight: .bold)).tracking(-0.5).padding(.top, 14)
            Text(T("Kalit faqat bitta Macʼga boğlanadi. Uni Telegram orqali olgansiz.",
                   "The key is tied to this Mac only. You received it via Telegram.",
                   "Ключ привязывается только к этому Mac. Вы получили его в Telegram."))
                .font(.system(size: 14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).padding(.top, 8)
                .fixedSize(horizontal: false, vertical: true)
            TextField("MAX-XXXX-XXXX-XXXX", text: $key)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .font(.system(size: 20, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 18).padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                .padding(.top, 26)
                .onSubmit { license.activate(key) }
            if let e = license.error {
                Label(e, systemImage: "exclamationmark.circle.fill")
                    .font(.system(size: 13)).foregroundStyle(Theme.coral).padding(.top, 10)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                license.activate(key)
            } label: {
                HStack(spacing: 8) {
                    if license.busy { ProgressView().controlSize(.small) }
                    Text(license.busy ? T("Tekşirilmoqda…", "Checking…", "Проверка…") : T("Faollaştiriş", "Activate", "Активировать"))
                }
                .font(.system(size: 15, weight: .semibold))
                .frame(maxWidth: .infinity).padding(.vertical, 13)
                .background(Capsule().fill(Color.white))
                .foregroundStyle(Theme.ink)
            }
            .buttonStyle(.plain)
            .disabled(license.busy || key.trimmingCharacters(in: .whitespaces).count < 10)
            .padding(.top, 16)
            Text(T("Bir marta internet kerak. Keyin internetsiz ham işlaydi.",
                   "Needs internet once. Works offline afterwards.",
                   "Интернет нужен один раз. Дальше работает офлайн."))
                .font(.system(size: 12.5)).foregroundStyle(Theme.muted).padding(.top, 16)
            Button(T("Max Dockʼdan çiqiş", "Quit Max Dock", "Выйти из Max Dock")) { NSApp.terminate(nil) }
                .buttonStyle(GhostButtonStyle()).padding(.top, 14)
        }
        .padding(44)
        .frame(width: 560)
        .background(LinearGradient(colors: [Color(hex: 0x1A1C22), Color(hex: 0x131418)], startPoint: .top, endPoint: .bottom))
    }
}

/// Umumiy sahifadagi litsenziya holati
struct LicenseCard: View {
    @ObservedObject var license = LicenseModel.shared
    var body: some View {
        HStack(spacing: 14) {
            Badge(icon: "key.fill", color: Theme.violet, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(license.isValid ? T("Litsenziya faol", "License active", "Лицензия активна") : T("Litsenziya yöq", "No license", "Нет лицензии"))
                    .font(.system(size: 14, weight: .semibold))
                if let p = license.payload {
                    Text("\(p.k) · " + T("bu Macʼga boğlangan", "tied to this Mac", "привязана к этому Mac") + " · " + expiry(p))
                        .font(.system(size: 12)).foregroundStyle(Theme.muted)
                }
            }
            Spacer()
            if !license.isValid {
                Button(T("Faollaştiriş", "Activate", "Активировать")) { ActivationWindow.show() }.buttonStyle(AccentButtonStyle())
            }
        }
        .card(16)
    }

    func expiry(_ p: LicensePayload) -> String {
        guard let e = p.e, e > 0 else { return T("muddatsiz", "no expiry", "бессрочно") }
        let f = DateFormatter(); f.locale = Lang.current.locale; f.dateStyle = .medium
        return T("\(f.string(from: Date(timeIntervalSince1970: Double(e)))) gaça", "until \(f.string(from: Date(timeIntervalSince1970: Double(e))))",
                 "до \(f.string(from: Date(timeIntervalSince1970: Double(e))))")
    }
}
