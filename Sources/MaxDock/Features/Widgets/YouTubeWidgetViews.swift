import SwiftUI
import AppKit

// MARK: - Kichik bo'laklar

struct YTAvatar: View {
    let channel: YTChannel
    let size: CGFloat
    @ObservedObject private var store = YouTubeStore.shared

    private var tint: Color {
        let palette: [Color] = [Color(nsColor: NSColor(hex: 0x0A84FF)), Color(nsColor: NSColor(hex: 0xFF453A)),
                                Color(nsColor: NSColor(hex: 0x30D158)), Color(nsColor: NSColor(hex: 0xFF9F0A)),
                                Color(nsColor: NSColor(hex: 0xBF5AF2))]
        let h = channel.id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[h % palette.count]
    }

    var body: some View {
        Group {
            if let img = store.avatars[channel.id] {
                Image(nsImage: img).resizable().scaledToFill()
            } else {
                ZStack {
                    tint
                    Text(String(channel.title.prefix(1)).uppercased())
                        .font(.system(size: size * 0.5, weight: .bold)).foregroundColor(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

struct YTBars: View {
    let values: [Int64]
    var body: some View {
        let mx = max(1, values.max() ?? 1)
        GeometryReader { g in
            HStack(alignment: .bottom, spacing: 1) {
                ForEach(0..<values.count, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                        .fill(i == values.count - 1 ? Color.accentColor : Color.accentColor.opacity(0.7))
                        .frame(maxWidth: .infinity)
                        .frame(height: max(2, CGFloat(values[i]) / CGFloat(mx) * g.size.height))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}

private struct YTNum: View {
    let caption: String
    let value: (value: Int64, partial: Bool)?
    let size: CGFloat
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value.map { YTFmt.grouped($0.value) } ?? "—")
                .font(.system(size: size, weight: .bold)).monospacedDigit()
                .opacity((value?.partial ?? false) ? 0.55 : 1)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(caption).font(.system(size: 10.5)).foregroundColor(.secondary).lineLimit(1)
        }
    }
}

private struct YTNewBadge: View {
    let subs: YTNewSubs
    var body: some View {
        Text(T("+\(subs.count) yangi obunaçi", "+\(subs.count) new subscriber", "+\(subs.count) новый подписчик"))
            .font(.system(size: 10.5, weight: .semibold)).foregroundColor(.white)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(Theme.green))
    }
}

// MARK: - Vidjet ko'rinishlari

struct YTSmallView: View {
    let ch: YTChannel
    @ObservedObject var store: YouTubeStore
    var body: some View {
        let d60 = store.delta(ch.id, hours: 1), d48 = store.delta(ch.id, hours: 48)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                YTAvatar(channel: ch, size: 20)
                Text(ch.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(d60.map { YTFmt.grouped($0.value) } ?? "—")
                .font(.system(size: 38, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                .opacity((d60?.partial ?? false) ? 0.55 : 1)
            Text(T("körişlar · 60 daqiqa", "views · 60 min", "просмотры · 60 мин")).font(.system(size: 10)).foregroundColor(.secondary)
            Spacer(minLength: 4)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(d48.map { YTFmt.grouped($0.value) } ?? "—").font(.system(size: 16, weight: .semibold)).monospacedDigit()
                Text("· " + T("48 soat", "48 h", "48 ч")).font(.system(size: 10)).foregroundColor(.secondary)
            }
            if let n = store.freshSubs(ch.id) {
                Text("+\(n.count) " + T("obunaçi", "subs", "подп.")).font(.system(size: 10, weight: .semibold)).foregroundColor(Theme.green)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct YTMediumView: View {
    let ch: YTChannel
    @ObservedObject var store: YouTubeStore
    var body: some View {
        let d60 = store.delta(ch.id, hours: 1), d48 = store.delta(ch.id, hours: 48)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                YTAvatar(channel: ch, size: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(ch.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(YTFmt.subs(store.latest(ch.id).map { $0.s }) + " " + T("obunaçi", "subscribers", "подписчиков"))
                        .font(.system(size: 10.5)).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(T("Jami", "Total", "Всего")).font(.system(size: 10.5)).foregroundColor(.secondary)
                    Text(store.latest(ch.id).map { YTFmt.compact($0.v) } ?? "—").font(.system(size: 13, weight: .semibold))
                }
            }
            Spacer(minLength: 4)
            HStack(alignment: .bottom, spacing: 14) {
                YTNum(caption: T("60 daqiqa", "60 min", "60 мин"), value: d60, size: 28)
                YTNum(caption: T("48 soat", "48 hours", "48 часов"), value: d48, size: 28)
                VStack(alignment: .leading, spacing: 3) {
                    YTBars(values: store.hourly(ch.id)).frame(height: 44)
                    HStack {
                        Text(T("48 soat", "48 h", "48 ч")); Spacer(); Text(T("hozir", "now", "сейчас"))
                    }.font(.system(size: 9.5)).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
            if let n = store.freshSubs(ch.id) {
                YTNewBadge(subs: n).padding(.top, 6)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct YTLargeView: View {
    @ObservedObject var store: YouTubeStore
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("YouTube").font(.system(size: 15, weight: .semibold))
                Spacer()
                if let e = store.error {
                    Text(e).font(.system(size: 10.5, weight: .medium)).foregroundColor(Theme.amber).lineLimit(1)
                } else if let u = store.updated {
                    Text(T("yangilandi", "updated", "обновлено") + " " + Self.time.string(from: u))
                        .font(.system(size: 10.5, weight: .medium)).foregroundColor(Theme.green)
                }
            }
            ForEach(store.channels.prefix(3)) { ch in
                row(ch)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    static let time: DateFormatter = { let f = DateFormatter(); f.timeStyle = .short; f.dateStyle = .none; return f }()

    private func row(_ ch: YTChannel) -> some View {
        let d60 = store.delta(ch.id, hours: 1), d48 = store.delta(ch.id, hours: 48)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                YTAvatar(channel: ch, size: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(ch.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    Text(YTFmt.subs(store.latest(ch.id).map { $0.s }) + " " + T("obunaçi", "subscribers", "подписчиков"))
                        .font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if let n = store.freshSubs(ch.id) {
                    Text("+\(n.count)").font(.system(size: 10.5, weight: .bold)).foregroundColor(.white)
                        .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(Theme.green))
                }
                VStack(alignment: .trailing, spacing: 1) {
                    Text(store.latest(ch.id).map { YTFmt.compact($0.v) } ?? "—").font(.system(size: 12.5, weight: .semibold))
                    Text(T("jami", "total", "всего")).font(.system(size: 10)).foregroundColor(.secondary)
                }
            }
            HStack(alignment: .bottom, spacing: 12) {
                YTNum(caption: T("60 daqiqa", "60 min", "60 мин"), value: d60, size: 22)
                YTNum(caption: T("48 soat", "48 hours", "48 часов"), value: d48, size: 22)
                YTBars(values: store.hourly(ch.id)).frame(height: 30).frame(maxWidth: .infinity)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.06)))
    }
}

// MARK: - Bitta panelning ichi

struct YTWidgetHost: View {
    let id: String
    @ObservedObject private var store = YouTubeStore.shared
    @ObservedObject private var mgr = YouTubeWidgets.shared

    private var spec: YTWidgetSpec? { mgr.specs.first { $0.id == id } }

    private var channel: YTChannel? {
        if let c = spec?.channel, let ch = store.channels.first(where: { $0.id == c }) { return ch }
        return store.channels.first
    }

    var body: some View {
        Group {
            if !store.hasKey || store.channels.isEmpty {
                placeholder
            } else if spec?.kind == "l" {
                YTLargeView(store: store)
            } else if let ch = channel {
                if spec?.kind == "s" { YTSmallView(ch: ch, store: store) } else { YTMediumView(ch: ch, store: store) }
            } else {
                placeholder
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        .contextMenu { menu }
    }

    private var placeholder: some View {
        VStack(spacing: 6) {
            Image(systemName: "play.rectangle.fill").font(.system(size: 22)).foregroundColor(.secondary)
            Text(store.hasKey ? T("Kanal qöşing", "Add a channel", "Добавьте канал") : T("API kalitni kiriting", "Enter the API key", "Введите API-ключ"))
                .font(.system(size: 12, weight: .semibold))
            Text(T("Sozlamalar → YouTube", "Settings → YouTube", "Настройки → YouTube")).font(.system(size: 10.5)).foregroundColor(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var menu: some View {
        Menu(T("Ölçam", "Size", "Размер")) {
            Button(T("Kiçik", "Small", "Малый")) { mgr.setKind(id, "s") }
            Button(T("Örta", "Medium", "Средний")) { mgr.setKind(id, "m") }
            Button(T("Katta", "Large", "Большой")) { mgr.setKind(id, "l") }
        }
        if spec?.kind != "l", store.channels.count > 1 {
            Menu(T("Kanal", "Channel", "Канал")) {
                ForEach(store.channels) { c in Button(c.title) { mgr.setChannel(id, c.id) } }
            }
        }
        Button(T("Yangilaş", "Refresh", "Обновить")) { store.refresh() }
        Divider()
        Button(T("Vidjetni yopiş", "Remove widget", "Убрать виджет")) { mgr.remove(id) }
    }
}
