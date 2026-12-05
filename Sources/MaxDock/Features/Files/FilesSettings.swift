import SwiftUI
import AppKit

@MainActor
final class FilesPrefsModel: ObservableObject {
    @Published var winKeys = FilesPrefs.winKeys { didSet { FilesPrefs.winKeys = winKeys } }
    @Published var folderSizes = FilesPrefs.folderSizes { didSet { FilesPrefs.folderSizes = folderSizes } }
    @Published var cleanDrives = FilesPrefs.cleanDrives { didSet { FilesPrefs.cleanDrives = cleanDrives } }
    @Published var dual = FilesPrefs.dual { didSet { FilesPrefs.dual = dual; FinderState.shared.dualOn = dual } }
    @Published var preview = FilesPrefs.preview { didSet { FilesPrefs.preview = preview; FinderState.shared.previewOn = preview } }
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
            HStack(spacing: 10) {
                Button(T("Max Finderni oçiş", "Open Max Finder", "Открыть Max Finder")) { FinderWindow.show() }.buttonStyle(AccentButtonStyle())
                Button(T("Şablonlar papkasi", "Templates folder", "Папка шаблонов")) { FinderState.openTemplatesFolder() }.buttonStyle(GhostButtonStyle())
            }
        }
    }
}
