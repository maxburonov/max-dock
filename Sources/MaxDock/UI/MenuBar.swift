import SwiftUI
import AppKit

// MARK: - Menyu paneli (popover) — tizim ko'rinishiga moslashadi, xiralik yo'q

struct MenuBarView: View {
    let close: () -> Void
    @ObservedObject var audio = AudioModel.shared
    @ObservedObject var awake = AwakeModel.shared
    @ObservedObject var clip = ClipboardStore.shared
    @ObservedObject var tidy = TidyModel.shared
    @ObservedObject var voice = VoiceEngine.shared
    @ObservedObject var updater = AppController.shared.updater
    @AppStorage("lang") var lang = Lang.systemDefault.rawValue
    @AppStorage("langAuto") var langAuto = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            tiles
            if Module.audio.isOn { audioCard }
            toggles
            if Module.tidy.isOn { tidyRow }
            footer
        }
        .padding(16)
        .frame(width: 360)
        .id(lang + (langAuto ? "a" : ""))
    }

    var header: some View {
        HStack(spacing: 10) {
            Text("Max Dock").font(.system(size: 17, weight: .bold))
            Spacer()
            Button { close(); SettingsWindow.show() } label: {
                Label(T("Sozlamalar", "Settings", "Настройки"), systemImage: "gearshape.fill").font(.system(size: 11.5, weight: .medium))
            }.buttonStyle(.plain).foregroundStyle(Theme.accent)
        }
    }

    var tiles: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            if Module.clipboard.isOn { tile(.clipboard, T("Bufer", "Clipboard", "Буфер"), HK.clipHistory.key?.display) { ClipboardPanelController.shared.show() } }
            if Module.files.isOn { tile(.files, "Max Finder", HK.files.key?.display) { FinderWindow.show() } }
            if Module.launcher.isOn { tile(.launcher, Module.launcher.title, HK.launcher.key?.display) { LauncherController.shared.show() } }
            if Module.converter.isOn { tile(.converter, Module.converter.title, HK.convert.key?.display) { ConverterWindow.show(files: []) } }
            if Module.voice.isOn {
                tile(.voice, "Max Ovoz", voice.listening ? T("eşitmoqda…", "listening…", "слушает…") : HK.voice.key?.display) { VoiceEngine.shared.toggle() }
            }
            if Module.altTab.isOn { tile(.altTab, "Alt-Tab", HK.altTab.key?.display) { AltTabController.shared.step(1, sticky: true) } }
        }
    }

    func tile(_ m: Module, _ title: String, _ sub: String?, action: @escaping () -> Void) -> some View {
        Button {
            close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { action() }
        } label: {
            HStack(spacing: 10) {
                ModuleBadge(module: m, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                    Text(sub ?? " ").font(.system(size: 11)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    var audioCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(T("AUDIO", "AUDIO", "ЗВУК")).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted)
            VStack(spacing: 8) {
                row(T("Çiqiş", "Output", "Выход")) {
                    Menu {
                        ForEach(audio.outputs) { d in Button((d.id == audio.output ? "✓ " : "") + d.name) { audio.setOutput(d) } }
                        if audio.rates.count > 1 {
                            Divider()
                            ForEach(audio.rates, id: \.self) { r in Button((r == audio.rate ? "✓ " : "") + AudioModel.rateText(r)) { audio.setRate(r) } }
                        }
                    } label: {
                        Text((audio.outputs.first { $0.id == audio.output }?.name ?? "—") + " · " + AudioModel.rateText(audio.rate))
                            .font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden)
                }
                row(T("Kiriş", "Input", "Вход")) {
                    Menu {
                        ForEach(audio.inputs) { d in Button((d.id == audio.input ? "✓ " : "") + d.name) { audio.setInput(d) } }
                    } label: {
                        Text(audio.inputs.first { $0.id == audio.input }?.name ?? "—").font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden)
                }
                row(T("Mikrofon", "Microphone", "Микрофон")) {
                    Button { audio.toggleMic() } label: {
                        Text((audio.micMuted ? T("Öçiq", "Muted", "Выкл") : T("Yoqiq", "On", "Вкл")) + (HK.mic.key.map { " " + $0.display } ?? ""))
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Capsule().fill(audio.micMuted ? Theme.coral.opacity(0.18) : Theme.green.opacity(0.18)))
                            .foregroundStyle(audio.micMuted ? Theme.coral : Theme.green)
                    }.buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
        }
    }

    func row<C: View>(_ label: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.muted).frame(width: 70, alignment: .leading)
            c()
            Spacer(minLength: 0)
        }
    }

    var toggles: some View {
        VStack(spacing: 10) {
            if Module.awake.isOn {
                toggleRow(T("Uyğoq rejim (uxlamasin)", "Keep awake", "Не спать"), awake.subtitle, isOn: Binding(get: { awake.on }, set: { $0 ? awake.start(until: nil) : awake.stop() }))
                    .contextMenu {
                        Button(T("Siz öçirgunça", "Until turned off", "Пока не выключу")) { awake.start(until: nil) }
                        ForEach([30, 60, 120, 300], id: \.self) { m in
                            Button(m < 60 ? T("\(m) daqiqa", "\(m) minutes", "\(m) минут") : T("\(m / 60) soat", "\(m / 60) hours", "\(m / 60) ч")) { awake.start(minutes: m) }
                        }
                    }
            }
            if Module.snap.isOn {
                toggleRow(T("Oyna joylaş — çetga sudraş", "Snap by dragging to edges", "Прилипание окон к краям"), nil,
                          isOn: Binding(get: { SnapController.shared.dragEnabled }, set: { SnapController.shared.dragEnabled = $0; AppController.shared.apply(.snap) }))
            }
            toggleRow(Module.dockPreview.title, nil, isOn: Binding(get: { Module.dockPreview.isOn },
                                                                   set: { Module.dockPreview.set($0); AppController.shared.apply(.dockPreview) }))
        }
    }

    func toggleRow(_ title: String, _ sub: String?, isOn: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium))
                if let sub, !sub.isEmpty { Text(sub).font(.system(size: 11)).foregroundStyle(Theme.muted) }
            }
            Spacer()
            Toggle("", isOn: isOn).toggleStyle(.switch).labelsHidden().tint(Theme.toggle).controlSize(.small)
        }
    }

    var tidyRow: some View {
        HStack {
            ModuleBadge(module: .tidy, size: 22)
            Text(tidy.pendingCount > 0
                 ? T("Tartib: \(tidy.pendingCount) ta kutmoqda", "Tidy: \(tidy.pendingCount) waiting", "Порядок: ожидают \(tidy.pendingCount)")
                 : T("Tartib: hammasi joyida", "Tidy: all in place", "Порядок: всё на местах"))
                .font(.system(size: 12.5))
            Spacer()
            Button(T("Hozir", "Now", "Сейчас")) { tidy.run(manual: true) }.buttonStyle(GhostButtonStyle())
            if !tidy.lastBatch.isEmpty {
                Button { tidy.undo(nil) } label: { Image(systemName: "arrow.uturn.backward") }.buttonStyle(GhostButtonStyle())
                    .help(T("Oxirgi tartiblaşni qaytariş", "Undo the last tidy", "Отменить последнюю раскладку"))
                    .accessibilityLabel(T("Qaytariş", "Undo", "Отменить"))
            }
        }
        .onAppear { tidy.refreshPending() }
    }

    var footer: some View {
        HStack {
            // "Yangilanish yo'q" faqat haqiqatan tekshirilgan bo'lsa yoziladi
            Text(UpdateConfig.currentVersion + (updater.isAvailable ? " · " + T("yangilaniş bor", "update available", "есть обновление")
                                                : updater.state == .upToDate ? " · " + T("eng yangi versiya", "up to date", "последняя версия") : ""))
                .font(.system(size: 11)).foregroundStyle(updater.isAvailable ? Theme.accent : Theme.muted)
                .onTapGesture { if updater.isAvailable { close(); SettingsWindow.show(.general) } }
            Spacer()
            Button(T("Yopiş ⌘Q", "Quit ⌘Q", "Завершить ⌘Q")) { NSApp.terminate(nil) }
                .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Theme.muted)
        }.padding(.top, 2)
    }
}
