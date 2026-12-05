import SwiftUI
import AppKit

struct YouTubeSettings: View {
    @ObservedObject private var store = YouTubeStore.shared
    @ObservedObject private var mgr = YouTubeWidgets.shared
    @State private var key = ""
    @State private var keySaved = YTKeychain.get().isEmpty == false
    @State private var handle = ""
    @State private var message: String?
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsGroup {
                SettingRow(title: T("API kalit", "API key", "API-ключ"),
                           sub: keySaved ? T("Saqlangan (Keyçainʼda)", "Saved (in the Keychain)", "Сохранён (в Связке ключей)")
                                         : T("Hali kiritilmagan", "Not entered yet", "Ещё не введён")) {
                    HStack(spacing: 8) {
                        SecureField(T("Kalitni qöying", "Paste the key", "Вставьте ключ"), text: $key)
                            .textFieldStyle(.roundedBorder).frame(width: 190)
                        Button(T("Saqlaş", "Save", "Сохранить")) { saveKey() }
                            .buttonStyle(AccentButtonStyle()).disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                SettingRow(title: T("Vidjetlarni körsatiş", "Show the widgets", "Показывать виджеты"),
                           sub: T("Iş stolida turadi, siçqonça bilan suriladi", "They sit on the desktop and can be dragged", "Лежат на рабочем столе, их можно двигать"),
                           last: true) {
                    Toggle("", isOn: Binding(get: { !mgr.hidden }, set: { _ in mgr.toggle() }))
                        .toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(T("API kalitni qanday olinadi", "How to get an API key", "Как получить API-ключ")).font(.system(size: 12, weight: .semibold))
                Text(T("1) Google Cloudʼda loyiha oçing va «YouTube Data API v3» ni yoqing.\n2) Credentials → Create credentials → API key.\n3) Kalitni yuqoriga qöying. Bepul, kuniga 10 000 sörovgaça.",
                       "1) Create a project in Google Cloud and enable “YouTube Data API v3”.\n2) Credentials → Create credentials → API key.\n3) Paste the key above. It’s free, up to 10,000 requests a day.",
                       "1) Создайте проект в Google Cloud и включите «YouTube Data API v3».\n2) Credentials → Create credentials → API key.\n3) Вставьте ключ выше. Бесплатно, до 10 000 запросов в день."))
                    .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                Button(T("Google Cloudʼni oçiş", "Open Google Cloud", "Открыть Google Cloud")) {
                    if let u = URL(string: "https://console.cloud.google.com/apis/library/youtube.googleapis.com") { NSWorkspace.shared.open(u) }
                }.buttonStyle(GhostButtonStyle())
            }
            .padding(.horizontal, 4)

            SettingsGroup {
                ForEach(Array(store.channels.enumerated()), id: \.element.id) { i, ch in
                    SettingRow(title: ch.title, sub: ch.handle.isEmpty ? ch.id : ch.handle, last: false) {
                        Button(T("Olib taşlaş", "Remove", "Убрать")) { store.removeChannel(ch.id) }.buttonStyle(GhostButtonStyle())
                    }
                }
                SettingRow(title: T("Kanal qöşiş", "Add a channel", "Добавить канал"),
                           sub: message ?? T("Masalan @maxbro yoki kanal havolasi", "E.g. @maxbro or the channel link", "Например @maxbro или ссылка на канал"),
                           last: true) {
                    HStack(spacing: 8) {
                        TextField("@maxbro", text: $handle).textFieldStyle(.roundedBorder).frame(width: 150)
                            .onSubmit { addChannel() }
                        Button(T("Qöşiş", "Add", "Добавить")) { addChannel() }
                            .buttonStyle(AccentButtonStyle()).disabled(handle.trimmingCharacters(in: .whitespaces).isEmpty || adding)
                    }
                }
            }

            Text(T("Vidjet qöşiş", "Add a widget", "Добавить виджет")).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 4)
            HStack(spacing: 10) {
                Button(T("Kiçik", "Small", "Малый")) { mgr.add(kind: "s") }.buttonStyle(GhostButtonStyle())
                Button(T("Örta", "Medium", "Средний")) { mgr.add(kind: "m") }.buttonStyle(GhostButtonStyle())
                Button(T("Katta", "Large", "Большой")) { mgr.add(kind: "l") }.buttonStyle(GhostButtonStyle())
            }

            Text(T("60 daqiqa va 48 soatlik körişlar Max Dock yoqilgan paytdan boşlab töplanadi, şuning uçun birinçi ikki kun grafik tölmay turadi. Obunaçi sonini YouTube 3 raqamgaça yaxlitlaydi, yangi obunaçi şu çegara ötganda körinadi.",
                   "Views for the last 60 minutes and 48 hours are collected from the moment Max Dock starts, so the chart fills up over the first two days. YouTube rounds subscriber counts to three digits, so a new subscriber shows up when that step is crossed.",
                   "Просмотры за 60 минут и 48 часов копятся с момента запуска Max Dock, поэтому график заполнится за первые два дня. YouTube округляет число подписчиков до трёх цифр, поэтому новый подписчик виден, когда число переходит эту границу."))
                .font(.system(size: 11)).foregroundStyle(Theme.muted).padding(.horizontal, 4)
        }
    }

    private func saveKey() {
        YTKeychain.set(key.trimmingCharacters(in: .whitespacesAndNewlines))
        key = ""
        keySaved = YTKeychain.get().isEmpty == false
        store.error = nil
        store.refresh()
        Toast.show(T("Kalit saqlandi", "Key saved", "Ключ сохранён"), nil, icon: "checkmark.circle.fill", color: Theme.green)
    }

    private func addChannel() {
        let text = handle
        adding = true
        message = nil
        Task {
            let err = await store.addChannel(text)
            adding = false
            if let err { message = err } else { handle = ""; message = T("Qöşildi", "Added", "Добавлено") }
        }
    }
}
