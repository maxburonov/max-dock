import SwiftUI
import AppKit

// MARK: - Menyu paneli (popover)

struct MenuBarView: View {
    let close: () -> Void
    @ObservedObject var audio = AudioModel.shared
    @ObservedObject var awake = AwakeModel.shared
    @ObservedObject var modes = ModesStore.shared
    @ObservedObject var colors = ColorPick.shared
    @ObservedObject var clip = ClipboardStore.shared
    @AppStorage("lang") var lang = Lang.systemDefault.rawValue

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if Module.audio.isOn { audioCard }
            if Module.awake.isOn { awakeRow }
            if Module.modes.isOn && !modes.modes.isEmpty { modesRow }
            if Module.color.isOn { colorRow }
            tiles
            footer
        }
        .padding(14)
        .frame(width: 380)
        .id(lang)
    }

    var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 28, height: 28)
            Text("Max Dock").font(.system(size: 16, weight: .bold))
            Spacer()
            Button { close(); SettingsWindow.show() } label: {
                Image(systemName: "gearshape").font(.system(size: 14))
            }.buttonStyle(.plain).foregroundStyle(Theme.muted).help(T("Sozlamalar", "Settings", "Настройки"))
        }
    }

    var audioCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(T("AUDIO CHIQISHI", "OUTPUT", "ВЫХОД")).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.muted)
                .padding(.bottom, 2)
            ForEach(audio.outputs) { d in
                Button { audio.setOutput(d) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: d.icon).frame(width: 18).foregroundStyle(d.id == audio.output ? Theme.coral : Theme.muted)
                        Text(d.name).font(.system(size: 13)).lineLimit(1)
                        Spacer()
                        Text(AudioModel.rateText(CA.sampleRate(d.id))).font(.system(size: 11)).foregroundStyle(Theme.muted)
                        if d.id == audio.output { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.coral) }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9).fill(d.id == audio.output ? Theme.coral.opacity(0.16) : .clear))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                Menu {
                    ForEach(audio.inputs) { d in
                        Button { audio.setInput(d) } label: {
                            Text((d.id == audio.input ? "✓ " : "") + d.name)
                        }
                    }
                } label: {
                    Text(T("Kirish: ", "Input: ", "Вход: ") + (audio.inputs.first { $0.id == audio.input }?.name ?? "—"))
                        .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                }.menuStyle(.borderlessButton).fixedSize()
                Spacer()
                if audio.rates.count > 1 {
                    Menu {
                        ForEach(audio.rates, id: \.self) { r in
                            Button((r == audio.rate ? "✓ " : "") + AudioModel.rateText(r)) { audio.setRate(r) }
                        }
                    } label: {
                        Text("Sample rate: " + AudioModel.rateText(audio.rate)).font(.system(size: 11))
                    }.menuStyle(.borderlessButton).fixedSize()
                }
            }.padding(.top, 4).padding(.horizontal, 4)
            Divider().overlay(Theme.stroke).padding(.vertical, 4)
            HStack(spacing: 10) {
                Image(systemName: audio.micMuted ? "mic.slash.fill" : "mic.fill")
                    .foregroundStyle(audio.micMuted ? Theme.coral : Theme.green).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(audio.micMuted ? T("Mikrofon o'chiq", "Mic muted", "Микрофон выключен") : T("Mikrofon yoniq", "Mic on", "Микрофон включён"))
                        .font(.system(size: 13, weight: .semibold))
                    Text(HK.mic.key?.display ?? "").font(.system(size: 11)).foregroundStyle(Theme.muted)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { !audio.micMuted }, set: { audio.setMic(muted: !$0) }))
                    .toggleStyle(.switch).labelsHidden().tint(Theme.green)
            }.padding(.horizontal, 6)
        }
        .card(10)
    }

    var awakeRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "cup.and.saucer.fill").foregroundStyle(awake.on ? Theme.yellow : Theme.muted).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(T("Mac uxlamasin", "Keep Mac awake", "Не давать Mac уснуть")).font(.system(size: 13, weight: .semibold))
                Text(awake.subtitle).font(.system(size: 11)).foregroundStyle(Theme.muted)
            }
            Spacer()
            Menu {
                Button(T("Siz o'chirguncha", "Until turned off", "Пока не выключу")) { awake.start(until: nil) }
                ForEach([30, 60, 120, 300], id: \.self) { m in
                    Button(m < 60 ? T("\(m) daqiqa", "\(m) minutes", "\(m) минут") : T("\(m / 60) soat", "\(m / 60) hours", "\(m / 60) ч")) {
                        awake.start(minutes: m)
                    }
                }
                if awake.on { Divider(); Button(T("O'chirish", "Turn off", "Выключить")) { awake.stop() } }
            } label: { Image(systemName: "clock") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            Toggle("", isOn: Binding(get: { awake.on }, set: { $0 ? awake.start(until: nil) : awake.stop() }))
                .toggleStyle(.switch).labelsHidden().tint(Theme.green)
        }
        .card(10)
    }

    var modesRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(T("ISH REJIMLARI", "WORK MODES", "РЕЖИМЫ")).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.muted)
            HStack(spacing: 6) {
                ForEach(modes.modes.prefix(4)) { m in
                    let on = modes.active == m.id
                    Button { on ? modes.deactivate() : modes.activate(m) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: m.icon).font(.system(size: 11))
                            Text(m.name).font(.system(size: 12, weight: on ? .semibold : .regular)).lineLimit(1)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Capsule().fill(on ? Theme.rose : Color.white.opacity(0.08)))
                        .foregroundStyle(on ? Theme.onAccent : .white.opacity(0.9))
                    }.buttonStyle(.plain)
                }
            }
        }
        .card(10)
    }

    var colorRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "eyedropper").foregroundStyle(Theme.pink)
                Text(T("Rang olish", "Pick color", "Пипетка")).font(.system(size: 13, weight: .semibold))
                Spacer()
                Kbd(text: HK.color.key?.display ?? "")
                Button(T("Olish", "Pick", "Взять")) { close(); ColorPick.pick() }.buttonStyle(GhostButtonStyle())
            }
            if !colors.recent.isEmpty {
                HStack(spacing: 8) {
                    ForEach(colors.recent.prefix(8), id: \.self) { hex in
                        RoundedRectangle(cornerRadius: 7)
                            .fill(Color(nsColor: NSColor(hex: UInt32(hex.dropFirst(), radix: 16) ?? 0)))
                            .frame(width: 28, height: 28)
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.2)))
                            .onTapGesture { colors.copy(hex) }
                            .help(hex)
                    }
                }
            }
        }
        .card(10)
    }

    var tiles: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            if Module.clipboard.isOn {
                tile(.clipboard, T("\(clip.items.count) ta", "\(clip.items.count) items", "\(clip.items.count) шт."), HK.clipHistory) {
                    ClipboardPanelController.shared.show()
                }
            }
            if Module.ocr.isOn { tile(.ocr, nil, HK.ocr) { OCR.capture() } }
            if Module.launcher.isOn { tile(.launcher, nil, HK.launcher) { LauncherController.shared.show() } }
            if Module.converter.isOn { tile(.converter, nil, HK.convert) { ConverterWindow.show(files: []) } }
            if Module.downloads.isOn {
                tile(.downloads, T("Hozir tartiblash", "Sort now", "Разложить"), nil) { DownloadsSorter.shared.sort(manual: true) }
            }
            if Module.snippets.isOn { tile(.snippets, SnippetStore.shared.snippets.prefix(3).map(\.abbr).joined(separator: " · "), nil) {
                SettingsWindow.show(.snippets)
            } }
        }
    }

    func tile(_ m: Module, _ sub: String?, _ hk: HK?, action: @escaping () -> Void) -> some View {
        Button {
            close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { action() }
        } label: {
            Tile(accent: m.color) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: m.icon).font(.system(size: 11)).foregroundStyle(m.color)
                        Text(m.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                    }
                    HStack(spacing: 4) {
                        if let sub { Text(sub).font(.system(size: 10.5)).foregroundStyle(Theme.muted).lineLimit(1) }
                        if let k = hk?.key { Kbd(text: k.display) }
                    }
                }.padding(.leading, 4)
            }
        }.buttonStyle(.plain)
    }

    var footer: some View {
        HStack {
            Text("v\(UpdateConfig.currentVersion)").font(.system(size: 11)).foregroundStyle(Theme.muted)
            if AppController.shared.updater.isAvailable {
                Button(T("Yangilash bor", "Update available", "Есть обновление")) { close(); SettingsWindow.show(.general) }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.brand)
            }
            Spacer()
            Button(T("Chiqish", "Quit", "Выход")) { NSApp.terminate(nil) }
                .buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(Theme.muted)
        }.padding(.horizontal, 4)
    }
}
