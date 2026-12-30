import SwiftUI
import AppKit

struct VoiceSettings: View {
    @ObservedObject var e = VoiceEngine.shared
    @ObservedObject var m = VoiceModels.shared
    @ObservedObject var audio = AudioModel.shared
    @State var mic = Perms.microphone
    let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(text: T("REJIM", "MODE", "РЕЖИМ"))
            SettingsGroup {
                SettingRow(title: T("Qanday yoziladi", "How dictation starts", "Как начинается диктовка"),
                           sub: T("Bosib tur — tugmani uşlab gapirasiz, qöyib yuborsangiz tugaydi. Bos → yoz → bos — bir bosişda boşlanadi, yana bosişda tugaydi (uzoq uşlab tursangiz ham PTT kabi işlaydi).",
                                  "Hold — speak while holding, release to finish. Press → speak → press — one press starts, another ends (a long hold still works as push-to-talk).",
                                  "Удерживать — говорите, пока держите; отпустили — готово. Нажать → сказать → нажать — одно нажатие начинает, второе завершает.")) {
                    Picker("", selection: $e.mode) {
                        Text(T("Bosib tur", "Hold", "Удерживать")).tag(VoiceMode.hold)
                        Text(T("Bos → yoz → bos", "Press → speak → press", "Нажать → сказать → нажать")).tag(VoiceMode.toggle)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 260)
                }
                SettingRow(title: T("Matn qayerga", "Where the text goes", "Куда идёт текст"),
                           sub: T("Kursor turgan joyga — Telegram, Safari, Notes, Logic… Öçirilsa faqat buferga nusxalanadi.",
                                  "At the cursor — Telegram, Safari, Notes, Logic… Off: copied to the clipboard only.",
                                  "В место курсора — Telegram, Safari, Notes, Logic… Выкл: только в буфер обмена.")) {
                    Picker("", selection: $e.typeInto) {
                        Text(T("Kursor joyiga", "At the cursor", "В курсор")).tag(true)
                        Text(T("Buferga", "Clipboard", "В буфер")).tag(false)
                    }.labelsHidden().frame(width: 150)
                }
                SettingRow(title: T("Jonli körsatiş", "Live preview", "Живой просмотр"),
                           sub: T("Gapirayotganda sözlar panelda darhol körinadi", "Words appear on the panel as you speak", "Слова появляются на панели по мере речи")) {
                    Toggle("", isOn: $e.liveHUD).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
                SettingRow(title: T("Tovuş signali (boşlaş / tugaş)", "Sound on start / finish", "Звук при старте / завершении"), last: true) {
                    Toggle("", isOn: $e.sounds).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
            }

            SectionTitle(text: T("TIL VA MODEL", "LANGUAGE & MODEL", "ЯЗЫК И МОДЕЛЬ"))
            SettingsGroup {
                ForEach(Array(VoiceModels.catalog.enumerated()), id: \.element.id) { i, info in
                    modelRow(info, last: i == VoiceModels.catalog.count - 1)
                }
            }
            if !e.modelsLangs.isEmpty, e.modelsLangs.count > 1 {
                SettingsGroup {
                    SettingRow(title: T("Yozuv / til", "Script / language", "Письмо / язык"),
                               sub: T("«Avto» — model özi aniqlaydi", "“Auto” — the model decides", "«Авто» — модель решает сама"), last: true) {
                        Picker("", selection: $e.langCode) {
                            Text(T("Avto", "Auto", "Авто")).tag("")
                            ForEach(e.modelsLangs, id: \.self) { Text(VoiceSettings.langTitle($0)).tag($0) }
                        }.labelsHidden().frame(width: 220)
                    }
                }
            }
            if let err = m.error ?? e.lastError {
                Text(err).font(.system(size: 11.5)).foregroundStyle(Theme.coral)
            }

            SectionTitle(text: T("MIKROFON", "MICROPHONE", "МИКРОФОН"))
            SettingsGroup {
                SettingRow(title: T("Qurilma", "Device", "Устройство"),
                           sub: T("Böş qolsa — tizimdagi joriy kiriş", "Empty — the system's current input", "Пусто — текущий вход системы")) {
                    Picker("", selection: $e.inputUID) {
                        Text(T("Tizim", "System", "Система")).tag("")
                        ForEach(audio.inputs) { Text($0.name).tag($0.uid) }
                    }.labelsHidden().frame(width: 240)
                }
                if let d = e.inputDevice, d.inputs > 1 {
                    SettingRow(title: T("Kanal", "Channel", "Канал"),
                               sub: T("Audio interfeysda mikrofon ulangan kiriş (masalan, TALKBACK 1)", "The interface input your mic is on (e.g. TALKBACK 1)", "Вход интерфейса с микрофоном (например, TALKBACK 1)")) {
                        Picker("", selection: Binding(get: { e.inputChannels[d.uid] ?? 1 }, set: { e.inputChannels[d.uid] = $0 })) {
                            ForEach(Array(1...d.inputs), id: \.self) { n in
                                Text(CA.inputChannelName(d.id, n).map { "\(n) · \($0)" } ?? "\(n)").tag(n)
                            }
                        }.labelsHidden().frame(width: 240)
                    }
                }
                SettingRow(title: T("Mikrofon ruxsati", "Microphone permission", "Доступ к микрофону"), last: true) {
                    if mic { Text(T("Berilgan", "Granted", "Разрешено")).font(.system(size: 12.5)).foregroundStyle(Theme.muted) }
                    else { Button(T("Ruxsat beriş", "Grant", "Разрешить")) { Perms.askMicrophone { _ in mic = Perms.microphone } }.buttonStyle(AccentButtonStyle()) }
                }
            }

            Text(T("Hammasi oflayn — ovoz Macʼdan çiqmaydi. tinyasr (GPL-3.0) kutubxonasi asosida; modellar ~30 MB, birinçi marta yuklanadi.",
                   "Everything runs offline — audio never leaves your Mac. Powered by tinyasr (GPL-3.0); models are ~30 MB, downloaded once.",
                   "Всё офлайн — звук не покидает Mac. На основе tinyasr (GPL-3.0); модели ~30 МБ, загружаются один раз."))
                .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
        }
        .onAppear { audio.refresh(); m.rescan() }
        .onReceive(timer) { _ in mic = Perms.microphone }
    }

    func modelRow(_ info: VoiceModelInfo, last: Bool) -> some View {
        let on = e.modelID == info.id
        let ready = m.isReady(info.id)
        return HStack(spacing: 12) {
            Button { if ready { e.modelID = info.id } } label: {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").font(.system(size: 16)).foregroundStyle(on ? Theme.coral : Theme.muted)
            }.buttonStyle(.plain).disabled(!ready)
            VStack(alignment: .leading, spacing: 2) {
                Text(info.title).font(.system(size: 14, weight: on ? .semibold : .regular)).lineLimit(1)
                Text(ready ? T("\(info.mb) MB · yuklangan", "\(info.mb) MB · downloaded", "\(info.mb) МБ · загружена") : T("\(info.mb) MB", "\(info.mb) MB", "\(info.mb) МБ"))
                    .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            // Butun qatorni bosib tanlash mumkin (faqat kichik doirachani emas)
            .onTapGesture { if ready { e.modelID = info.id } }
            if let p = m.progress[info.id] {
                ProgressView(value: p).frame(width: 120).tint(Theme.coral)
            } else if ready {
                if on && e.loading { ProgressView().controlSize(.small) }
                Button { m.delete(info) } label: { Image(systemName: "trash").frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(Theme.muted)
                    .help(T("Modelni öçiriş", "Delete the model", "Удалить модель"))
                    .accessibilityLabel(T("Modelni öçiriş", "Delete the model", "Удалить модель"))
            } else {
                Button(T("Yuklab oliş", "Download", "Загрузить")) { m.download(info) }.buttonStyle(GhostButtonStyle())
            }
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(Theme.stroke).frame(height: 0.5) } }
    }

    static func langTitle(_ code: String) -> String {
        switch code.lowercased() {
        case "uz": return "Oʻzbek (lotin)"
        case "uz_mixed": return "Oʻzbek (aralaş)"
        case "uz_cyrillic": return "Ўзбек (кирилл)"
        case "en": return "English"
        case "ru": return "Русский"
        case "uk": return "Українська"
        case "tr": return "Türkçe"
        case "az": return "Azərbaycan"
        case "kk": return "Қазақша"
        case "ky": return "Кыргызча"
        default: return code
        }
    }
}
