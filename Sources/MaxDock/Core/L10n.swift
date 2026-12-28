import Foundation
import SwiftUI

// MARK: - Tillar: o'zbek (yangi lotin), ingliz, rus
//
// Kodda matn uch tilda yoziladi: T("özbekça", "English", "Русский").

enum Lang: String, CaseIterable, Identifiable {
    case uz, en, ru
    var id: String { rawValue }

    var title: String {
        switch self {
        case .uz: return "Oʻzbek"
        case .en: return "English"
        case .ru: return "Русский"
        }
    }

    var localeID: String {
        switch self {
        case .uz: return "uz_Latn_UZ"
        case .en: return "en_US"
        case .ru: return "ru_RU"
        }
    }

    var locale: Locale { Locale(identifier: localeID) }

    static var systemDefault: Lang {
        for id in Locale.preferredLanguages {
            let code = String(id.prefix(2)).lowercased()
            if let l = Lang(rawValue: code) { return l }
            if ["be", "uk", "ky", "tg", "kk"].contains(code) { return .ru }
        }
        return .en
    }

    /// Tanlangan til ("Tizim tiliga moslash" yoqilgan bo'lsa — Mac tili)
    static var current: Lang {
        let d = UserDefaults.standard
        if d.bool(forKey: "langAuto") { return systemDefault }
        return Lang(rawValue: d.string(forKey: "lang") ?? "") ?? systemDefault
    }
}

/// Matn: T("özbekça", "English", "Русский")
func T(_ uz: String, _ en: String, _ ru: String) -> String {
    switch Lang.current {
    case .uz: return uz
    case .en: return en
    case .ru: return ru
    }
}

extension View {
    func langDirection() -> some View {
        environment(\.locale, Lang.current.locale)
    }
}

/// Rus tilida son bilan kelishik: 1 объект, 2 объекта, 5 объектов
func RuPlural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
    let a = abs(n) % 100, b = a % 10
    if a >= 11 && a <= 14 { return many }
    if b == 1 { return one }
    if b >= 2 && b <= 4 { return few }
    return many
}

/// "5 ta element" / "1 item", "5 items" / "5 объектов"
func ItemsText(_ n: Int) -> String {
    switch Lang.current {
    case .uz: return "\(n) ta element"
    case .en: return n == 1 ? "1 item" : "\(n) items"
    case .ru: return "\(n) " + RuPlural(n, "объект", "объекта", "объектов")
    }
}
