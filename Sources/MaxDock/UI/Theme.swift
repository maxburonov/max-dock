import SwiftUI
import AppKit

// MARK: - Ranglar: neytral grafit + har bir modulning o'z rangi

enum Theme {
    static func c(_ hex: UInt32) -> Color { Color(nsColor: NSColor(hex: hex)) }

    static let brand = c(0x2DD4BF)        // firuza — Max Dock
    static let sky = c(0x38BDF8)          // Dock ko'rinishlari
    static let amber = c(0xF5B83D)        // Bufer tarixi
    static let blue = c(0x5B9BFF)         // Alt-Tab
    static let green = c(0x34D399)        // Oyna joylash
    static let orange = c(0xFB923C)       // OCR
    static let coral = c(0xFF6B6B)        // Audio
    static let cyan = c(0x22D3EE)         // Shablonlar, konvertor
    static let yellow = c(0xFACC15)       // Uyg'oq rejim
    static let pink = c(0xF472B6)         // Rang olish
    static let lime = c(0xA3E635)         // Yuklanmalar
    static let rose = c(0xFB7185)         // Ish rejimlari
    static let sand = c(0xE7C9A0)         // Ilova tugmalari
    static let lightBlue = c(0x93C5FD)    // Tarjima

    static let panel = c(0x1E1F23)
    static let card = Color.white.opacity(0.06)
    static let stroke = Color.white.opacity(0.10)
    static let muted = Color.white.opacity(0.55)

    /// Rang ustidagi matn uchun to'q rang
    static let onAccent = c(0x0B1A1A)
}

extension Module {
    var color: Color {
        switch self {
        case .launcher: return Theme.brand
        case .appKeys: return Theme.sand
        case .clipboard: return Theme.amber
        case .snippets: return Theme.cyan
        case .snap: return Theme.green
        case .altTab: return Theme.blue
        case .dockPreview: return Theme.sky
        case .ocr: return Theme.orange
        case .translate: return Theme.lightBlue
        case .audio: return Theme.coral
        case .awake: return Theme.yellow
        case .modes: return Theme.rose
        case .converter: return Theme.cyan
        case .downloads: return Theme.lime
        case .color: return Theme.pink
        }
    }

    var icon: String {
        switch self {
        case .launcher: return "magnifyingglass"
        case .appKeys: return "command"
        case .clipboard: return "doc.on.clipboard"
        case .snippets: return "text.badge.plus"
        case .snap: return "rectangle.split.2x1"
        case .altTab: return "rectangle.stack"
        case .dockPreview: return "dock.rectangle"
        case .ocr: return "text.viewfinder"
        case .translate: return "character.bubble"
        case .audio: return "speaker.wave.2"
        case .awake: return "cup.and.saucer"
        case .modes: return "slider.horizontal.3"
        case .converter: return "arrow.triangle.2.circlepath"
        case .downloads: return "arrow.down.doc"
        case .color: return "eyedropper"
        }
    }

    var title: String {
        switch self {
        case .launcher: return T("Ishga tushirgich", "Launcher", "Лаунчер")
        case .appKeys: return T("Ilova tugmalari", "App shortcuts", "Горячие клавиши приложений")
        case .clipboard: return T("Bufer tarixi", "Clipboard history", "История буфера")
        case .snippets: return T("Shablonlar", "Snippets", "Шаблоны")
        case .snap: return T("Oyna joylash", "Window snapping", "Раскладка окон")
        case .altTab: return "Alt-Tab"
        case .dockPreview: return T("Dock ko'rinishlari", "Dock previews", "Превью в Dock")
        case .ocr: return T("Ekrandan matn", "Text from screen", "Текст с экрана")
        case .translate: return T("Tarjima", "Translate", "Перевод")
        case .audio: return T("Audio va mikrofon", "Audio & mic", "Звук и микрофон")
        case .awake: return T("Uyg'oq rejim", "Keep awake", "Не спать")
        case .modes: return T("Ish rejimlari", "Work modes", "Рабочие режимы")
        case .converter: return T("Konvertor", "Converter", "Конвертер")
        case .downloads: return T("Yuklanmalar", "Downloads", "Загрузки")
        case .color: return T("Rang olish", "Color picker", "Пипетка")
        }
    }

    var subtitle: String {
        switch self {
        case .launcher: return T("Ilova, fayl, hisob-kitob va valyuta — bitta qatordan",
                                 "Apps, files, math and currency from one bar", "Приложения, файлы, расчёты и валюта в одной строке")
        case .appKeys: return T("Ilovani bitta tugma bilan ochish", "Open an app with one key", "Открывать приложение одной клавишей")
        case .clipboard: return T("Nusxa olingan matn, havola va rasmlarni eslab qoladi",
                                  "Remembers copied text, links and images", "Запоминает скопированный текст, ссылки и картинки")
        case .snippets: return T("Qisqa so'z yozilsa — to'liq matnga aylanadi",
                                 "Type a short word, get the full text", "Короткое слово превращается в полный текст")
        case .snap: return T("Oynani yarim, chorak yoki uchdan birga joylash",
                             "Halves, quarters and thirds", "Половины, четверти и трети")
        case .altTab: return T("Barcha oynalar rasm bilan", "Every window, with previews", "Все окна с превью")
        case .dockPreview: return T("Belgiga sichqoncha olib borilsa oynalar ko'rinadi",
                                    "Hover an icon to see its windows", "Наведите на значок — увидите окна")
        case .ocr: return T("Rasm, video, PDF'dagi matnni nusxalash", "Copy text from images, video, PDFs",
                            "Копировать текст с картинок, видео, PDF")
        case .translate: return T("Belgilangan matn o'sha joyda tarjima bo'ladi", "Translate the selection in place",
                                  "Перевод выделенного на месте")
        case .audio: return T("Qurilma, sample rate va mikrofon", "Device, sample rate and mic", "Устройство, частота и микрофон")
        case .awake: return T("Render tugaguncha Mac uxlamaydi", "Mac stays awake until your render ends",
                              "Mac не уснёт, пока идёт рендер")
        case .modes: return T("Bir bosishda studiya sozlamalari", "Studio setup in one click", "Настройка студии в один клик")
        case .converter: return T("Audio, video va rasmlarni o'girish", "Convert audio, video and images",
                                  "Конвертация аудио, видео и картинок")
        case .downloads: return T("Yangi fayllar o'z papkasiga ko'chadi", "New files go to their folders",
                                  "Новые файлы раскладываются по папкам")
        case .color: return T("Ekrandagi istalgan rang — HEX", "Any color on screen as HEX", "Любой цвет экрана в HEX")
        }
    }
}

// MARK: - Shisha fon

struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

struct Glass: ViewModifier {
    var radius: CGFloat = 18
    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    VisualEffect()
                    Theme.panel.opacity(0.72)
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
    }
}

extension View {
    func glass(_ radius: CGFloat = 18) -> some View { modifier(Glass(radius: radius)) }

    func card(_ pad: CGFloat = 12) -> some View {
        padding(pad)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
    }
}

// MARK: - Kichik komponentlar

struct ModuleBadge: View {
    let module: Module
    var size: CGFloat = 24
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            .fill(module.color)
            .frame(width: size, height: size)
            .overlay(Image(systemName: module.icon)
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(Theme.onAccent))
    }
}

struct Kbd: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(0.12)))
            .foregroundStyle(.white.opacity(0.8))
    }
}

struct AccentButtonStyle: ButtonStyle {
    var color: Color = Theme.brand
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 16).padding(.vertical, 7)
            .background(Capsule().fill(color.opacity(configuration.isPressed ? 0.75 : 1)))
            .foregroundStyle(Theme.onAccent)
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.14 : 0.08)))
            .foregroundStyle(.white.opacity(0.9))
    }
}

struct Tile<Content: View>: View {
    var accent: Color? = nil
    @ViewBuilder var content: () -> Content
    var body: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
            .overlay(alignment: .leading) {
                if let accent {
                    RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: 3).padding(.vertical, 8)
                }
            }
    }
}
