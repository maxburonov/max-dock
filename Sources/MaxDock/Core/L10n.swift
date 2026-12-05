import Foundation
import SwiftUI

// MARK: - Tillar
//
// Kodda matn uch tilda yoziladi: T("özbekça", "English", "Русский").
// Qolgan tillar Translations.swift'dagi jadvaldan inglizcha matn bo'yicha olinadi
// ({0}, {1} — o'zgaruvchan qismlar). Tarjima topilmasa — inglizcha ko'rsatiladi.

enum Lang: String, CaseIterable, Identifiable {
    case uz, en, ru, tr, kk, de, es, fr, pt, zh, ja, ko, ar, hi
    var id: String { rawValue }

    /// Tilning o'z nomi
    var title: String {
        switch self {
        case .uz: return "Özbekça"
        case .en: return "English"
        case .ru: return "Русский"
        case .tr: return "Türkçe"
        case .kk: return "Қазақша"
        case .de: return "Deutsch"
        case .es: return "Español"
        case .fr: return "Français"
        case .pt: return "Português"
        case .zh: return "简体中文"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .ar: return "العربية"
        case .hi: return "हिन्दी"
        }
    }

    /// Inglizcha nomi (tanlash oynasida ikkinchi qator)
    var englishName: String {
        switch self {
        case .uz: return "Uzbek · new alphabet"
        case .en: return "English"
        case .ru: return "Russian"
        case .tr: return "Turkish"
        case .kk: return "Kazakh"
        case .de: return "German"
        case .es: return "Spanish"
        case .fr: return "French"
        case .pt: return "Portuguese"
        case .zh: return "Chinese (Simplified)"
        case .ja: return "Japanese"
        case .ko: return "Korean"
        case .ar: return "Arabic"
        case .hi: return "Hindi"
        }
    }

    var code: String { rawValue.uppercased() }

    var localeID: String {
        switch self {
        case .uz: return "uz_Latn_UZ"
        case .en: return "en_US"
        case .ru: return "ru_RU"
        case .tr: return "tr_TR"
        case .kk: return "kk_KZ"
        case .de: return "de_DE"
        case .es: return "es_ES"
        case .fr: return "fr_FR"
        case .pt: return "pt_BR"
        case .zh: return "zh_Hans_CN"
        case .ja: return "ja_JP"
        case .ko: return "ko_KR"
        case .ar: return "ar"
        case .hi: return "hi_IN"
        }
    }

    var locale: Locale { Locale(identifier: localeID) }
    var isRTL: Bool { self == .ar }

    static var systemDefault: Lang {
        for id in Locale.preferredLanguages {
            let code = String(id.prefix(2)).lowercased()
            if let l = Lang(rawValue: code) { return l }
            if ["be", "uk", "ky", "tg"].contains(code) { return .ru }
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

/// Matn: T("özbekça", "English", "Русский") — qolgan tillar jadvaldan
func T(_ uz: String, _ en: String, _ ru: String) -> String {
    switch Lang.current {
    case .uz: return uz
    case .en: return en
    case .ru: return ru
    case let l: return Translations.lookup(en, l) ?? en
    }
}

extension View {
    /// Arab tilida o'ngdan chapga
    func langDirection() -> some View {
        environment(\.layoutDirection, Lang.current.isRTL ? .rightToLeft : .leftToRight)
            .environment(\.locale, Lang.current.locale)
    }
}

enum Translations {
    private static var tables: [Lang: [String: String]] = [:]
    private static var patterns: [Lang: [(NSRegularExpression, String)]] = [:]
    private static var cache: [String: String] = [:]
    private static let lock = NSLock()

    private static func load(_ l: Lang) {
        guard tables[l] == nil else { return }
        var t: [String: String] = [:]
        if let json = TranslationData.json[l.rawValue],
           let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: String] {
            t = obj
        }
        tables[l] = t
        // {0} bor andozalar — muntazam ifodaga aylantiramiz
        var pats: [(NSRegularExpression, String)] = []
        for (k, v) in t where k.contains("{0}") {
            var re = NSRegularExpression.escapedPattern(for: k)
            for i in 0..<6 { re = re.replacingOccurrences(of: "\\{\(i)\\}", with: "(.+?)") }
            if let r = try? NSRegularExpression(pattern: "^" + re + "$", options: [.dotMatchesLineSeparators]) {
                pats.append((r, v))
            }
        }
        // Uzunroq andozalar birinchi tekshiriladi
        patterns[l] = pats.sorted { $0.0.pattern.count > $1.0.pattern.count }
    }

    static func lookup(_ en: String, _ l: Lang) -> String? {
        lock.lock(); defer { lock.unlock() }
        let key = l.rawValue + "\u{1}" + en
        if let c = cache[key] { return c }
        load(l)
        var out: String? = tables[l]?[en]
        if out == nil, en.count < 600 {
            let ns = en as NSString
            for (re, tpl) in patterns[l] ?? [] {
                guard let m = re.firstMatch(in: en, range: NSRange(location: 0, length: ns.length)) else { continue }
                var s = tpl
                for i in 1..<m.numberOfRanges where m.range(at: i).location != NSNotFound {
                    s = s.replacingOccurrences(of: "{\(i - 1)}", with: ns.substring(with: m.range(at: i)))
                }
                out = s
                break
            }
        }
        if cache.count > 4000 { cache.removeAll() }
        cache[key] = out ?? en
        return out
    }
}
