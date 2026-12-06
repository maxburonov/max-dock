import SwiftUI
import AppKit

// MARK: - Menyu paneli (popover) — Liquid Glass

struct MenuBarView: View {
    let close: () -> Void
    @ObservedObject var audio = AudioModel.shared
    @ObservedObject var awake = AwakeModel.shared
    @ObservedObject var modes = ModesStore.shared
    @ObservedObject var clip = ClipboardStore.shared
    @ObservedObject var ntfs = NTFSManager.shared
    @AppStorage("lang") var lang = Lang.systemDefault.rawValue
    @AppStorage("langAuto") var langAuto = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if Module.audio.isOn || Module.awake.isOn { bigTiles }
            if Module.audio.isOn { outputCard }
            if Module.modes.isOn && !modes.modes.isEmpty { modesRow }
            tiles
            footer
        }
        .padding(16)
        .frame(width: 392)
        .background(GlassTint())
        .id(lang + (langAuto ? "a" : ""))
    }

    var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 32, height: 32)
            Text("Max Dock").font(.system(size: 18, weight: .semibold))
            Spacer()
            Button { close(); SettingsWindow.show() } label: {
                Image(systemName: "gearshape").font(.system(size: 15, weight: .medium))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.white.opacity(0.20)))
            }.buttonStyle(.plain).foregroundStyle(.white).help(T("Sozlamalar", "Settings", "Настройки"))
        }
    }

    // Mikrofon va uyg'oq rejim — katta kartalar
    var bigTiles: some View {
        HStack(spacing: 10) {
            if Module.audio.isOn {
                Button { audio.toggleMic() } label: {
                    Tile(tint: audio.micMuted ? Theme.coral : nil) {
                        HStack(spacing: 12) {
                            Badge(icon: audio.micMuted ? "mic.slash.fill" : "mic.fill", color: audio.micMuted ? Theme.coral : Theme.green, size: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(audio.micMuted ? T("Mikrofon öçiq", "Mic muted", "Микрофон выкл.") : T("Mikrofon yoniq", "Mic on", "Микрофон вкл."))
                                    .font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                                Text(HK.mic.key?.display ?? "").font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                            }
                        }
                    }
                }.buttonStyle(.plain)
            }
            if Module.awake.isOn {
                Button { awake.toggle() } label: {
                    Tile(tint: awake.on ? Theme.yellow : nil) {
                        HStack(spacing: 12) {
                            Badge(icon: "cup.and.saucer.fill", color: awake.on ? Theme.orange : Theme.sand, size: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(T("Mac uxlamasin", "Keep awake", "Не спать")).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                                Text(awake.subtitle).font(.system(size: 11.5)).foregroundStyle(Theme.muted).lineLimit(1)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(T("Siz öçirgunça", "Until turned off", "Пока не выключу")) { awake.start(until: nil) }
                    ForEach([30, 60, 120, 300], id: \.self) { m in
                        Button(m < 60 ? T("\(m) daqiqa", "\(m) minutes", "\(m) минут") : T("\(m / 60) soat", "\(m / 60) hours", "\(m / 60) ч")) {
                            awake.start(minutes: m)
                        }
                    }
                    if awake.on { Divider(); Button(T("Öçiriş", "Turn off", "Выключить")) { awake.stop() } }
                }
            }
        }
    }

    var outputCard: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(T("CHIQISH", "OUTPUT", "ВЫХОД")).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted)
                .padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 4)
            ForEach(audio.outputs) { d in
                let on = d.id == audio.output
                Button { audio.setOutput(d) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: d.icon).font(.system(size: 14)).frame(width: 20).foregroundStyle(.white)
                        Text(d.name).font(.system(size: 13.5, weight: on ? .semibold : .regular)).lineLimit(1)
                        Spacer()
                        Text(AudioModel.rateText(CA.sampleRate(d.id))).font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                        if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white) }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? Theme.accent : .clear))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                Menu {
                    ForEach(audio.inputs) { d in
                        Button((d.id == audio.input ? "✓ " : "") + d.name) { audio.setInput(d) }
                    }
                } label: {
                    Label(audio.inputs.first { $0.id == audio.input }?.name ?? "—", systemImage: "mic")
                        .font(.system(size: 12, weight: .medium))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Theme.cardHi))
                Spacer()
                if audio.rates.count > 1 {
                    Menu {
                        ForEach(audio.rates, id: \.self) { r in
                            Button((r == audio.rate ? "✓ " : "") + AudioModel.rateText(r)) { audio.setRate(r) }
                        }
                    } label: {
                        Text(AudioModel.rateText(audio.rate)).font(.system(size: 12, weight: .medium))
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(Theme.cardHi))
                }
            }.padding(.horizontal, 6).padding(.top, 6).padding(.bottom, 2)
        }
        .flatCard(8)
    }

    var modesRow: some View {
        HStack(spacing: 8) {
            ForEach(modes.modes.prefix(4)) { m in
                let on = modes.active == m.id
                Button { on ? modes.deactivate() : modes.activate(m) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: m.icon).font(.system(size: 12))
                        Text(m.name).font(.system(size: 12.5, weight: on ? .semibold : .medium)).lineLimit(1)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(on ? Theme.accent : Theme.card))
                    .foregroundStyle(.white)
                }.buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    var tiles: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            if Module.clipboard.isOn {
                tile(.clipboard, T("\(clip.items.count) ta", "\(clip.items.count) items", "\(clip.items.count) шт."), HK.clipHistory) {
                    ClipboardPanelController.shared.show()
                }
            }
            if Module.ocr.isOn { tile(.ocr, nil, HK.ocr) { OCR.capture() } }
            if Module.launcher.isOn { tile(.launcher, nil, HK.launcher) { LauncherController.shared.show() } }
            if Module.converter.isOn { tile(.converter, nil, HK.convert) { ConverterWindow.show(files: []) } }
            if Module.files.isOn { tile(.files, nil, HK.files) { FinderWindow.show() } }
            if Module.youtube.isOn { tile(.youtube, nil, HK.youtube) { YouTubeWidgets.shared.toggle() } }
            if Module.ntfs.isOn && !ntfs.readOnly.isEmpty {
                tile(.ntfs, T("\(ntfs.readOnly.count) ta · yozişni yoqiş", "\(ntfs.readOnly.count) · enable writing", "\(ntfs.readOnly.count) · включить запись"), nil) {
                    if NTFSManager.shared.ready { NTFSManager.shared.enableAll() } else { SettingsWindow.show(.module(.ntfs)) }
                }
            }
            if Module.downloads.isOn {
                tile(.downloads, T("Hozir tartiblaş", "Sort now", "Разложить"), nil) { DownloadsSorter.shared.sort(manual: true) }
            }
            if Module.snippets.isOn {
                tile(.snippets, SnippetStore.shared.snippets.prefix(3).map(\.abbr).joined(separator: " · "), nil) {
                    SettingsWindow.show(.snippets)
                }
            }
        }
    }

    func tile(_ m: Module, _ sub: String?, _ hk: HK?, action: @escaping () -> Void) -> some View {
        Button {
            close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { action() }
        } label: {
            Tile {
                HStack(spacing: 12) {
                    ModuleBadge(module: m, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.title).font(.system(size: 13.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                        Text([sub, hk?.key?.display].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 11.5)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.85)
                    }
                }
            }
        }.buttonStyle(.plain)
    }

    var footer: some View {
        HStack {
            Text("v\(UpdateConfig.currentVersion)").font(.system(size: 11)).foregroundStyle(Theme.muted)
            if AppController.shared.updater.isAvailable {
                Button(T("Yangilaş bor", "Update available", "Есть обновление")) { close(); SettingsWindow.show(.general) }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.brand)
            }
            Spacer()
            Button(T("Çiqiş", "Quit", "Выход")) { NSApp.terminate(nil) }
                .buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(Theme.muted)
        }.padding(.horizontal, 6)
    }
}
