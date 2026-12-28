import SwiftUI
import AppKit

@MainActor
final class FilesPrefsModel: ObservableObject {
    @Published var dockWhileOpen = FilesPrefs.dockWhileOpen { didSet { FilesPrefs.dockWhileOpen = dockWhileOpen; if !dockWhileOpen { NSApp.setActivationPolicy(.accessory) } } }
    @Published var winKeys = FilesPrefs.winKeys { didSet { FilesPrefs.winKeys = winKeys } }
    @Published var folderSizes = FilesPrefs.folderSizes { didSet { FilesPrefs.folderSizes = folderSizes } }
    @Published var cleanDrives = FilesPrefs.cleanDrives { didSet { FilesPrefs.cleanDrives = cleanDrives } }
    @Published var dual = FilesPrefs.dual { didSet { FilesPrefs.dual = dual; FinderState.shared.dualOn = dual } }
    @Published var preview = FilesPrefs.preview { didSet { FilesPrefs.preview = preview; FinderState.shared.previewOn = preview } }
    @Published var replaceReveal = FilesPrefs.replaceReveal { didSet { FilesPrefs.replaceReveal = replaceReveal } }
    @Published var inDock = false
    @Published var defaultViewer = FinderIntegration.isDefaultViewer
    @Published var busy = false

    /// Max Finder oynasida o'zgartirilgan sozlamalar (ikki panel, ko'rib chiqish, yashirin fayllar) bu yerda ham yangilanadi
    func sync() {
        if dual != FilesPrefs.dual { dual = FilesPrefs.dual }
        if preview != FilesPrefs.preview { preview = FilesPrefs.preview }
        if hidden != FilesPrefs.showHidden { hidden = FilesPrefs.showHidden }
        if folderSizes != FilesPrefs.folderSizes { folderSizes = FilesPrefs.folderSizes }
    }

    func refreshDock() {
        DispatchQueue.global(qos: .utility).async {
            let v = FinderIntegration.inDock
            Task { @MainActor in self.inDock = v }
        }
    }

    func toggleDock() {
        busy = true
        let done: (Bool) -> Void = { ok in
            self.busy = false
            if ok { self.inDock.toggle() }
            else { Toast.show(T("Dockʼga qöşib bölmadi", "Couldn’t change the Dock", "Не удалось изменить Dock"), nil, icon: "exclamationmark.triangle.fill", color: Theme.amber) }
        }
        if inDock { FinderIntegration.removeFromDock(done: done) } else { FinderIntegration.addToDock(done: done) }
    }

    func setDefaultViewer(_ on: Bool) {
        guard !busy else { return }
        busy = true
        defaultViewer = on   // darrov ko'rsatamiz; tizim tasdiqlagach qayta o'qiladi
        FinderIntegration.setDefaultViewer(on) { ok in
            self.busy = false
            self.defaultViewer = FinderIntegration.isDefaultViewer
            if !ok { Toast.show(T("Özgartirib bölmadi", "Couldn’t change it", "Не удалось изменить"), FinderIntegration.lastError, icon: "exclamationmark.triangle.fill", color: Theme.amber) }
        }
    }

    @Published var hidden = FilesPrefs.showHidden {
        didSet {
            guard FilesPrefs.showHidden != hidden else { return }
            FinderState.shared.toggleHidden()
        }
    }
}

struct FilesSettings: View {
    @StateObject private var m = FilesPrefsModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsGroup {
                SettingRow(title: T("Ikki panel", "Dual pane", "Две панели"),
                           sub: T("F5 — ikkinçi panelga nusxalaş, F6 — köçiriş", "F5 copies to the other pane, F6 moves", "F5 — копировать в другую панель, F6 — переместить")) {
                    Toggle("", isOn: $m.dual).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
                SettingRow(title: T("Körib çiqiş paneli", "Preview panel", "Панель просмотра")) {
                    Toggle("", isOn: $m.preview).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
                SettingRow(title: T("Papkalarning haqiqiy hajmi", "Real folder sizes", "Реальные размеры папок"),
                           sub: T("Fonda hisoblanadi va eslab qolinadi", "Calculated in the background and cached", "Считаются в фоне и кэшируются")) {
                    Toggle("", isOn: $m.folderSizes).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
                SettingRow(title: T("Yaşirin fayllar", "Show hidden files", "Показывать скрытые файлы"), sub: "⌘⇧.", last: true) {
                    Toggle("", isOn: $m.hidden).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
            }
            SettingsGroup {
                SettingRow(title: T("Windows tugmalari", "Windows keys", "Клавиши Windows"),
                           sub: T("Enter — oçadi, F2 — nomini özgartiradi, Delete — öçiradi, Backspace — yuqoriga",
                                  "Enter opens, F2 renames, Delete deletes, Backspace goes up",
                                  "Enter открывает, F2 переименовывает, Delete удаляет, Backspace — вверх"), last: true) {
                    Toggle("", isOn: $m.winKeys).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
            }
            SettingsGroup {
                SettingRow(title: T("Fleşkani çiqarişdan oldin tozalaş", "Clean flash drives before eject", "Чистить флешку перед извлечением"),
                           sub: T("Windows fleşkalaridagi ._ va .DS_Store fayllari öçiriladi", "Removes ._ and .DS_Store files from Windows drives", "Удаляет ._ и .DS_Store на флешках Windows"), last: true) {
                    Toggle("", isOn: $m.cleanDrives).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
            }
            SettingsGroup {
                SettingRow(title: T("Max Finder oçiq paytida Dockʼda körsatiş", "Show in Dock while Max Finder is open", "Показывать в Dock, пока открыт Max Finder"),
                           sub: T("Oyna yopilganda belgi yöqoladi. Öçirilsa — Max Dock faqat menyu satrida turadi",
                                  "The icon disappears when the window closes. Off: Max Dock stays in the menu bar only",
                                  "Значок исчезает при закрытии окна. Выкл. — Max Dock только в строке меню"), last: true) {
                    Toggle("", isOn: $m.dockWhileOpen).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
            }
            SettingsGroup {
                SettingRow(title: T("Dockʼda Max Finder belgisi", "Max Finder icon in the Dock", "Значок Max Finder в Dock"),
                           sub: T("Finder yonida paydo böladi. Papka taşlansa — Max Finderʼda oçiladi",
                                  "Appears next to Finder. Drop a folder on it to open it in Max Finder",
                                  "Появится рядом с Finder. Перетащите папку на него — откроется в Max Finder")) {
                    Button(m.inDock ? T("Dockʼdan olib taşlaş", "Remove from Dock", "Убрать из Dock") : T("Dockʼga qöşiş", "Add to Dock", "Добавить в Dock")) { m.toggleDock() }
                        .buttonStyle(GhostButtonStyle()).disabled(m.busy || !FinderIntegration.launcherExists)
                }
                SettingRow(title: T("Max Dockʼdagi «Finderʼda körsatiş» Max Finderʼni oçsin", "“Show in Finder” in Max Dock opens Max Finder", "«Показать в Finder» в Max Dock открывает Max Finder")) {
                    Toggle("", isOn: $m.replaceReveal).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
                SettingRow(title: T("Papkalarni har doim Max Finderʼda oçiş", "Open folders from other apps in Max Finder", "Открывать папки из других программ в Max Finder"),
                           sub: T("Tizim darajasida: boşqa dasturlar papkani oçganda Max Finder işga tuşadi. Finderʼga qaytariş uçun öçirib qöying",
                                  "System-wide: other apps that open a folder will use Max Finder. Switch off to go back to Finder",
                                  "На уровне системы: другие программы будут открывать папки в Max Finder. Выключите, чтобы вернуть Finder"), last: true) {
                    Toggle("", isOn: Binding(get: { m.defaultViewer }, set: { m.setDefaultViewer($0) })).toggleStyle(.switch).labelsHidden().tint(Theme.toggle).disabled(m.busy)
                }
            }
            HStack(spacing: 10) {
                Button(T("Max Finderni oçiş", "Open Max Finder", "Открыть Max Finder")) { FinderWindow.show() }.buttonStyle(AccentButtonStyle())
                Button(T("Şablonlar papkasi", "Templates folder", "Папка шаблонов")) { FinderState.openTemplatesFolder() }.buttonStyle(GhostButtonStyle())
            }
        }
        .onAppear { m.sync(); m.refreshDock(); m.defaultViewer = FinderIntegration.isDefaultViewer }
    }
}
