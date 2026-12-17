import AppKit

/// Fayllarni bir bosishda yuborish: Telegram, AirDrop, boshqa ulashish xizmatlari
@MainActor
enum Share {
    static let telegramIDs = ["ru.keepcoder.Telegram", "org.telegram.desktop", "com.tdesktop.Telegram"]

    static var telegramURL: URL? {
        for id in telegramIDs { if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return u } }
        return nil
    }

    /// Telegram'ga: fayllar Telegram'ning "kimga yuborish" oynasida ochiladi
    static func telegram(_ files: [URL]) {
        guard !files.isEmpty else { return }
        guard let app = telegramURL else {
            Toast.show(T("Telegram topilmadi", "Telegram not found", "Telegram не найден"),
                       T("Mac uçun Telegram örnatilgan bölişi kerak", "Install Telegram for Mac first", "Установите Telegram для Mac"),
                       icon: "exclamationmark.triangle.fill", color: Theme.amber)
            return
        }
        // Telegram'ning o'z ulashish kengaytmasi bo'lsa — chat tanlash oynasi joyida ochiladi
        if let svc = NSSharingService.sharingServices(forItems: files).first(where: { $0.title.localizedCaseInsensitiveContains("telegram") }) {
            svc.perform(withItems: files)
            return
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.open(files, withApplicationAt: app, configuration: cfg)
    }

    static func airDrop(_ files: [URL]) {
        guard !files.isEmpty, let svc = NSSharingService(named: .sendViaAirDrop) else { return }
        svc.perform(withItems: files)
    }

    /// Tizimdagi barcha ulashish xizmatlari (Mail, Messages, Notes, Telegram…)
    static func menu(_ files: [URL]) -> NSMenu {
        let m = NSMenu()
        for svc in NSSharingService.sharingServices(forItems: files) {
            let it = BlockItem(svc.title) { svc.perform(withItems: files) }
            let img = svc.image
            img.size = NSSize(width: 16, height: 16)
            it.image = img
            m.addItem(it)
        }
        if m.items.isEmpty { m.addItem(NSMenuItem(title: T("Xizmat yöq", "No services", "Нет сервисов"), action: nil, keyEquivalent: "")) }
        return m
    }
}
