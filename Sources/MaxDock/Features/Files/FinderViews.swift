import SwiftUI
import AppKit
import AVFoundation
import ImageIO
import QuickLookThumbnailing
import UniformTypeIdentifiers

// MARK: - Umumiy tugma

struct ToolButton: View {
    let icon: String
    var on = false
    var enabled = true
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(on ? Color.accentColor : Color.primary.opacity(enabled ? 0.8 : 0.3))
                .frame(width: 30, height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? Color.accentColor.opacity(0.16) : (hover ? Color.primary.opacity(0.08) : Color.clear)))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(help)
        .accessibilityLabel(help)
        .onHover { hover = $0 }
    }
}

// MARK: - Asosiy ko'rinish

struct FinderRoot: View {
    @ObservedObject var st = FinderState.shared
    @ObservedObject var vols = Volumes.shared
    @AppStorage("lang") private var lang = Lang.systemDefault.rawValue
    @AppStorage("langAuto") private var langAuto = false

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                SidebarView(st: st, vols: vols)
                    .frame(width: 208)
                Divider()
                MainColumn(st: st)
            }
            if st.palette {
                PaletteView(st: st)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
        // Til almashtirilsa ochiq oyna ham darhol yangi tilga o'tadi
        .id(lang + (langAuto ? "a" : ""))
    }
}

struct MainColumn: View {
    @ObservedObject var st: FinderState

    var body: some View {
        VStack(spacing: 0) {
            ToolbarRow(st: st, tab: st.tab)
            Divider()
            if st.tabs.count > 1 {
                TabBar(st: st)
                Divider()
            }
            TabContent(st: st, tab: st.tab)
                .id(st.tab.id)
            Divider()
            StatusBar(st: st, tab: st.tab)
        }
    }
}

// MARK: - Yon panel

struct SidebarView: View {
    @ObservedObject var st: FinderState
    @ObservedObject var vols: Volumes
    @ObservedObject var mine = SidebarFolders.shared
    @State private var dragOver = false

    /// Mavjudlik bir marta tekshiriladi (body har safar diskka tegmasin)
    private static var existsCache: [String: Bool] = [:]
    private static func exists(_ u: URL) -> Bool {
        if let v = existsCache[u.path] { return v }
        let v = FileManager.default.fileExists(atPath: u.path)
        existsCache[u.path] = v
        return v
    }

    private struct Fav: Identifiable { let id = UUID(); let title: String; let icon: String; let url: URL }

    private var favorites: [Fav] {
        let fm = FileManager.default
        let home = URL(fileURLWithPath: NSHomeDirectory())
        func dir(_ d: FileManager.SearchPathDirectory) -> URL? { fm.urls(for: d, in: .userDomainMask).first }
        var out: [Fav] = [Fav(title: T("Uy", "Home", "Домой"), icon: "house", url: home)]
        let more: [(String, String, URL?)] = [
            (T("Iş stoli", "Desktop", "Рабочий стол"), "menubar.dock.rectangle", dir(.desktopDirectory)),
            (T("Hujjatlar", "Documents", "Документы"), "doc", dir(.documentDirectory)),
            (T("Yuklanmalar", "Downloads", "Загрузки"), "arrow.down.circle", dir(.downloadsDirectory)),
            (T("Dasturlar", "Applications", "Программы"), "square.grid.2x2", URL(fileURLWithPath: "/Applications")),
            (T("Musiqa", "Music", "Музыка"), "music.note", dir(.musicDirectory)),
            (T("Kinolar", "Movies", "Фильмы"), "film", dir(.moviesDirectory)),
            (T("Rasmlar", "Pictures", "Изображения"), "photo", dir(.picturesDirectory)),
        ]
        for m in more { if let u = m.2, SidebarView.exists(u) { out.append(Fav(title: m.0, icon: m.1, url: u)) } }
        return out
    }

    private func here(_ u: URL) -> Bool { st.pane.location.folderURL?.standardizedFileURL == u.standardizedFileURL }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    header(T("Sevimlilar", "Favorites", "Избранное"))
                    Spacer(minLength: 0)
                    Button { SidebarFolders.shared.choose() } label: {
                        Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundColor(.accentColor)
                            .frame(width: 22, height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).padding(.top, 10).padding(.trailing, 6)
                    .help(T("Papka qöşiş (papkani şu yerga tortsa ham bölaveradi)", "Add a folder (you can also drop one here)", "Добавить папку (можно перетащить сюда)"))
                }
                .onDrop(of: [UTType.fileURL], isTargeted: nil) { p in SidebarFolders.shared.drop(p) }
                ForEach(favorites, id: \.url) { f in
                    SideRow(icon: f.icon, title: f.title, selected: here(f.url)) { st.pane.go(.folder(f.url)) }
                        .onDrop(of: [UTType.fileURL], isTargeted: nil) { p in st.dropProviders(p, to: f.url); return true }
                }
                ForEach(mine.list, id: \.self) { u in
                    SideRow(icon: "folder", title: u.lastPathComponent, selected: here(u)) { st.pane.go(.folder(u)) }
                        .onDrop(of: [UTType.fileURL], isTargeted: nil) { p in st.dropProviders(p, to: u); return true }
                        .contextMenu {
                            Button(T("Yan paneldan öçiriş", "Remove from Sidebar", "Убрать из боковой панели")) { SidebarFolders.shared.remove(u) }
                        }
                }
                if dragOver {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                        Text(T("Yan panelga qöşiş", "Add to Sidebar", "Добавить в боковую панель"))
                    }
                    .font(.system(size: 12, weight: .semibold)).foregroundColor(.accentColor)
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.accentColor.opacity(0.14)))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.accentColor.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    .padding(.vertical, 3)
                }
                header(T("Disklar", "Locations", "Устройства"))
                ForEach(vols.list) { v in
                    VolumeRow(v: v, selected: here(v.url)) { st.pane.go(.folder(v.url)) } eject: { vols.eject(v) }
                        .onDrop(of: [UTType.fileURL], isTargeted: nil) { p in st.dropProviders(p, to: v.url); return true }
                }
                header(T("Aqlli papkalar", "Smart Folders", "Умные папки"))
                SideRow(icon: "clock", title: T("Oxirgi 7 kun", "Last 7 days", "Последние 7 дней"), selected: false) { st.togglePalette(T("oxirgi 7 kun", "last 7 days", "последние 7 дней")) }
                SideRow(icon: "waveform", title: T("Audio (30 kun)", "Audio (30 days)", "Аудио (30 дней)"), selected: false) { st.togglePalette(T("audio oxirgi 30 kun", "audio last 30 days", "audio последние 30 дней")) }
                SideRow(icon: "externaldrive.badge.plus", title: T("Katta fayllar", "Big files", "Большие файлы"), selected: false) { st.togglePalette(T("katta 500 mb", "bigger than 500 MB", "больше 500 мб")) }
                header(T("Yorliqlar", "Tags", "Теги"))
                ForEach(FinderTag.names, id: \.self) { n in
                    TagRow(name: n) { st.togglePalette("tag:\(n)") }
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 46)
            // Papkani qatorlar orasiga yoki bo'sh joyga tashlasa — yan panelga qo'shiladi
            .onDrop(of: [UTType.fileURL], isTargeted: $dragOver) { p in SidebarFolders.shared.drop(p) }
            .padding(.bottom, 12)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func header(_ t: String) -> some View {
        Text(t).font(.system(size: 11, weight: .semibold)).foregroundColor(.secondary)
            .padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 3)
    }
}

struct SideRow: View {
    let icon: String
    let title: String
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 13)).foregroundColor(.accentColor).frame(width: 18)
                Text(title).font(.system(size: 13)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.primary.opacity(0.12) : (hover ? Color.primary.opacity(0.06) : Color.clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct TagRow: View {
    let name: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Circle().fill(Color(nsColor: FinderTag.color(name))).frame(width: 10, height: 10).frame(width: 18)
                Text(FinderTag.title(name)).font(.system(size: 13)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 6).fill(hover ? Color.primary.opacity(0.06) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct VolumeRow: View {
    let v: VolumeInfo
    let selected: Bool
    let action: () -> Void
    let eject: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: v.isRoot ? "internaldrive" : (v.fsType == "smbfs" ? "network" : "externaldrive")).font(.system(size: 13))
                .foregroundColor(.accentColor).frame(width: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(v.name).font(.system(size: 13)).lineLimit(1)
                if v.total > 0 {
                    Text(T("\(Fmt.size(v.free)) böş", "\(Fmt.size(v.free)) free", "свободно \(Fmt.size(v.free))"))
                        .font(.system(size: 10)).foregroundColor(.secondary)
                }
            }
            Spacer(minLength: 0)
            if v.isEjectable {
                Button(action: eject) { Image(systemName: "eject.fill").font(.system(size: 10)).foregroundColor(.secondary).frame(width: 20, height: 20).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help(T("Çiqariş", "Eject", "Извлечь"))
            }
        }
        .padding(.horizontal, 8).frame(height: v.total > 0 ? 34 : 26)
        .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.primary.opacity(0.12) : (hover ? Color.primary.opacity(0.06) : Color.clear)))
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .onHover { hover = $0 }
    }
}

// MARK: - Yuqori qator

struct ToolbarRow: View {
    @ObservedObject var st: FinderState
    @ObservedObject var tab: TabModel

    var body: some View {
        let pane = tab.active
        HStack(spacing: 4) {
            ToolButton(icon: "chevron.left", enabled: pane.canBack, help: T("Orqaga ⌘[", "Back ⌘[", "Назад ⌘[")) { pane.goBack() }
            ToolButton(icon: "chevron.right", enabled: pane.canForward, help: T("Oldinga ⌘]", "Forward ⌘]", "Вперёд ⌘]")) { pane.goForward() }
            Text(pane.location.title).font(.system(size: 14, weight: .semibold)).lineLimit(1).padding(.leading, 8)
            Spacer()
            ToolButton(icon: "rectangle.split.2x1", on: st.dualOn, help: T("Ikki panel", "Dual pane", "Две панели")) { st.dualOn.toggle() }
            ToolButton(icon: "sidebar.right", on: st.previewOn, help: T("Körib çiqiş paneli", "Preview panel", "Панель просмотра")) { st.previewOn.toggle() }
            ToolButton(icon: "eye", on: st.hiddenOn, help: T("Yaşirin fayllar ⌘⇧.", "Hidden files ⌘⇧.", "Скрытые файлы ⌘⇧.")) { st.toggleHidden() }
            ToolButton(icon: "plus.square.on.square", help: T("Yangi tab ⌘T", "New tab ⌘T", "Новая вкладка ⌘T")) { st.newTab() }
            ToolButton(icon: "clock.arrow.circlepath", help: T("Amallar tarixi", "Action history", "История действий")) { HistoryWindow.show() }
            Button { st.togglePalette() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12))
                    Text(T("Qidiriş", "Search", "Поиск")).font(.system(size: 12))
                    Spacer(minLength: 8)
                    Text("⌘K").font(.system(size: 11, weight: .medium)).foregroundColor(.secondary)
                }
                .foregroundColor(.secondary)
                .padding(.horizontal, 9).frame(width: 170, height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.07)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .frame(height: 46)
    }
}

struct TabBar: View {
    @ObservedObject var st: FinderState

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(st.tabs.enumerated()), id: \.element.id) { i, t in
                TabChip(tab: t, selected: i == st.index, select: { st.select(i) }, close: { st.closeTab(i) })
            }
            Spacer()
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
    }
}

struct TabChip: View {
    @ObservedObject var tab: TabModel
    let selected: Bool
    let select: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "folder").font(.system(size: 11)).foregroundColor(.secondary)
            Text(tab.active.location.title).font(.system(size: 12)).lineLimit(1).frame(maxWidth: 150, alignment: .leading)
            Button(action: close) { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundColor(.secondary).frame(width: 18, height: 18).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .help(T("Tabni yopiş ⌘W", "Close tab ⌘W", "Закрыть вкладку ⌘W"))
        }
        .padding(.horizontal, 10).frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.primary.opacity(0.12) : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
    }
}

// MARK: - Panellar

struct TabContent: View {
    @ObservedObject var st: FinderState
    @ObservedObject var tab: TabModel

    var body: some View {
        HStack(spacing: 0) {
            PaneView(st: st, tab: tab, pane: tab.left, active: !tab.activeRight || !st.dualOn)
            if st.dualOn {
                Divider()
                PaneView(st: st, tab: tab, pane: tab.right, active: tab.activeRight)
            }
            if st.previewOn {
                Divider()
                PreviewPanel(pane: tab.active).frame(width: 264)
            }
        }
    }
}

struct PaneView: View {
    @ObservedObject var st: FinderState
    let tab: TabModel
    @ObservedObject var pane: PaneModel
    let active: Bool

    var body: some View {
        VStack(spacing: 0) {
            PathBar(st: st, pane: pane, active: active) { if tab.activeRight != (pane === tab.right) { tab.activeRight = (pane === tab.right) } }
            Divider()
            ZStack {
                FileTable(pane: pane, hooks: st.hooks(for: pane, tab: tab))
                if let e = pane.error {
                    Text(e).font(.system(size: 13)).foregroundColor(.secondary).multilineTextAlignment(.center).padding(30)
                        .background(Color(nsColor: .controlBackgroundColor))
                } else if pane.loading && pane.items.isEmpty {
                    ProgressView().controlSize(.small).allowsHitTesting(false)
                } else if pane.shown.isEmpty && !pane.loading {
                    Text(pane.items.isEmpty ? T("Bu yerda heç narsa yöq", "Nothing here", "Здесь ничего нет")
                                            : T("Filtrga mos narsa yöq", "No matches for the filter", "Нет совпадений с фильтром"))
                        .font(.system(size: 13)).foregroundColor(.secondary)
                        .allowsHitTesting(false)
                }
            }
        }
        .overlay(alignment: .top) {
            if st.dualOn && active { Rectangle().fill(Color.accentColor).frame(height: 2) }
        }
    }
}

struct PathBar: View {
    @ObservedObject var st: FinderState
    @ObservedObject var pane: PaneModel
    let active: Bool
    let activate: () -> Void
    @State private var text = ""
    @FocusState private var focus: Bool

    var body: some View {
        HStack(spacing: 6) {
            if st.pathEditing == pane.id {
                TextField(T("Yöl yoki \\\\server\\papka", "Path or \\\\server\\folder", "Путь или \\\\server\\папка"), text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused($focus)
                    .onSubmit { st.pathEditing = nil; st.goTyped(text, in: pane); DispatchQueue.main.async { TableRegistry.focus(pane) } }
                    .onExitCommand { st.pathEditing = nil; DispatchQueue.main.async { TableRegistry.focus(pane) } }
                    .onAppear { text = pane.location.folderURL?.path ?? ""; focus = true }
            } else {
                crumbs
                Spacer(minLength: 4)
                if case .archive = pane.location {
                    Button(T("Hammasini çiqariş", "Extract All", "Извлечь всё")) { activate(); st.extractAll() }
                        .controlSize(.small)
                }
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass").font(.system(size: 10)).foregroundColor(.secondary)
                    TextField(T("Filtr", "Filter", "Фильтр"), text: $pane.filter).textFieldStyle(.plain).font(.system(size: 12)).frame(width: 90)
                }
                .padding(.horizontal, 7).frame(height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
                // Filtr maydoniga bosilganda shu panel faol bo'lsin (aks holda tugmalar boshqa panelga ketardi)
                .simultaneousGesture(TapGesture().onEnded { activate() })
            }
        }
        .padding(.horizontal, 10).frame(height: 34)
        .background(Color(nsColor: .windowBackgroundColor))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { activate(); st.pathEditing = pane.id }
        .onTapGesture { activate() }
    }

    private var crumbs: some View {
        let all = pane.location.crumbs
        let cut = all.count > 4
        let shown = cut ? Array(all.suffix(4)) : all
        return HStack(spacing: 2) {
            if cut {
                Text("…").foregroundColor(.secondary).font(.system(size: 12))
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundColor(.secondary)
            }
            ForEach(Array(shown.enumerated()), id: \.offset) { i, c in
                if i > 0 { Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundColor(.secondary) }
                Button { activate(); pane.go(c.1) } label: {
                    Text(c.0).font(.system(size: 12, weight: i == shown.count - 1 ? .semibold : .regular))
                        .foregroundColor(i == shown.count - 1 ? .primary : .secondary).lineLimit(1)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Pastki qator

struct StatusBar: View {
    @ObservedObject var st: FinderState
    @ObservedObject var tab: TabModel
    @ObservedObject var ops = FileOps.shared
    @ObservedObject var vols = Volumes.shared

    var body: some View {
        let pane = tab.active
        let sel = pane.selectedItems
        let busy = ops.activeCount > 0
        HStack(spacing: 14) {
            Text(summary(pane, sel)).font(.system(size: 11)).foregroundColor(.secondary)
            Spacer()
            if busy {
                Button { JobsWindow.show() } label: {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.small).scaleEffect(0.6).frame(width: 12, height: 12)
                        Text(T("Fayl amallari…", "File operations…", "Операции с файлами…")).font(.system(size: 11))
                    }
                }.buttonStyle(.plain).foregroundColor(.accentColor)
            }
            if let u = pane.location.folderURL, let v = vols.volume(of: u), v.total > 0 {
                Text(T("\(Fmt.size(v.free)) böş", "\(Fmt.size(v.free)) free", "свободно \(Fmt.size(v.free))"))
                    .font(.system(size: 11)).foregroundColor(.secondary)
            }
            if let last = ops.history.first(where: { !$0.undone }) {
                Button { ops.undo(last.id) } label: {
                    Label(T("Qaytariş", "Undo", "Отменить"), systemImage: "arrow.uturn.backward").font(.system(size: 11))
                }
                .buttonStyle(.plain).foregroundColor(.accentColor).help(last.title)
            }
        }
        .padding(.horizontal, 12).frame(height: 26)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func summary(_ pane: PaneModel, _ sel: [FileItem]) -> String {
        let n = pane.shown.count
        if sel.isEmpty { return ItemsText(n) }
        let total = sel.reduce(Int64(0)) { $0 + ($1.isDir ? (FolderSizes.shared.size($1.url) ?? 0) : ($1.size ?? 0)) }
        return T("\(sel.count) / \(n) tanlandi · \(Fmt.size(total))", "\(sel.count) of \(n) selected · \(Fmt.size(total))", "выбрано \(sel.count) из \(n) · \(Fmt.size(total))")
    }
}

// MARK: - Körib çiqiş paneli

struct PreviewPanel: View {
    @ObservedObject var pane: PaneModel
    @ObservedObject var sizes = FolderSizes.shared
    @State private var image: NSImage?
    @State private var peaks: [Float] = []
    @State private var extra: [(String, String)] = []

    private var item: FileItem? { pane.selectedItems.first }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if pane.selectedItems.count > 1 {
                    Image(systemName: "square.stack.3d.up").font(.system(size: 44)).foregroundColor(.secondary).padding(.top, 40)
                    Text(T("\(pane.selectedItems.count) ta element tanlandi", "\(pane.selectedItems.count) items selected", "Выбрано объектов: \(pane.selectedItems.count)"))
                        .font(.system(size: 13, weight: .semibold))
                } else if let it = item {
                    thumb(it)
                    Text(it.name).font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center).lineLimit(3)
                    if !peaks.isEmpty { waveform }
                    VStack(spacing: 0) {
                        row(T("Turi", "Kind", "Тип"), it.kind)
                        row(T("Hajmi", "Size", "Размер"), sizeText(it))
                        row(T("Özgargan", "Modified", "Изменён"), Fmt.date(it.modified))
                        ForEach(Array(extra.enumerated()), id: \.offset) { _, e in row(e.0, e.1) }
                    }
                } else {
                    Image(systemName: "folder").font(.system(size: 44)).foregroundColor(.secondary).padding(.top, 40)
                    Text(pane.location.title).font(.system(size: 13, weight: .semibold))
                    Text(ItemsText(pane.shown.count)).font(.system(size: 12)).foregroundColor(.secondary)
                }
            }
            .padding(14)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .task(id: item?.url) { await load() }
    }

    private func sizeText(_ it: FileItem) -> String {
        if it.isDir { return FolderSizes.shared.size(it.url).map { Fmt.size($0) } ?? (FolderSizes.skip(it.url) ? "—" : "…") }
        return Fmt.size(it.size)
    }

    @ViewBuilder private func thumb(_ it: FileItem) -> some View {
        if let img = image {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: 220, maxHeight: 190)
                .clipShape(RoundedRectangle(cornerRadius: 6))
        } else {
            Image(nsImage: FileIcons.icon(for: it)).resizable().frame(width: 72, height: 72).padding(.top, 30)
        }
    }

    private var waveform: some View {
        HStack(alignment: .center, spacing: 1.5) {
            ForEach(Array(peaks.enumerated()), id: \.offset) { _, p in
                Capsule().fill(Color.accentColor).frame(width: 2, height: max(2, CGFloat(p) * 38))
            }
        }
        .frame(height: 40)
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k).font(.system(size: 11)).foregroundColor(.secondary).frame(width: 92, alignment: .leading)
            Text(v).font(.system(size: 11)).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }

    private func load() async {
        image = nil; peaks = []; extra = []
        guard let it = item, it.archivePath == nil else { return }
        let url = it.url
        async let img = FinderPreview.thumbnail(url)
        let meta = await FinderPreview.meta(url, isDir: it.isDir)
        let im = await img
        guard !Task.isCancelled, item?.url == url else { return }
        extra = meta
        image = im
        if FinderPreview.isAudio(url) {
            let p = await FinderPreview.peaks(url)
            if item?.url == url { peaks = p }
        }
    }
}

enum FinderPreview {
    static func isAudio(_ u: URL) -> Bool {
        guard let t = UTType(filenameExtension: u.pathExtension) else { return false }
        return t.conforms(to: .audio)
    }

    static func thumbnail(_ url: URL) async -> NSImage? {
        let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 440, height: 380),
                                               scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .all)
        return await withCheckedContinuation { cont in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { rep, _ in
                cont.resume(returning: rep?.nsImage)
            }
        }
    }

    static func meta(_ url: URL, isDir: Bool) async -> [(String, String)] {
        var out: [(String, String)] = []
        if let v = try? url.resourceValues(forKeys: [.creationDateKey]), let c = v.creationDate {
            out.append((T("Yaratilgan", "Created", "Создан"), Fmt.date(c)))
        }
        if isDir {
            let n = (try? FileManager.default.contentsOfDirectory(atPath: url.path).count) ?? 0
            out.append((T("Içida", "Contains", "Содержит"), ItemsText(n)))
            return out
        }
        if let t = UTType(filenameExtension: url.pathExtension) {
            if t.conforms(to: .image), let src = CGImageSourceCreateWithURL(url as CFURL, nil),
               let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
               let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int {
                out.append((T("Ölçam", "Dimensions", "Разрешение"), "\(w) × \(h)"))
            } else if t.conforms(to: .audiovisualContent) {
                let asset = AVURLAsset(url: url)
                if let d = try? await asset.load(.duration), d.isNumeric {
                    let s = Int(CMTimeGetSeconds(d))
                    out.append((T("Davomiyligi", "Duration", "Длительность"), String(format: "%d:%02d", s / 60, s % 60)))
                }
            }
        }
        return out
    }

    /// Audio to'lqin shakli (taxminiy, tez)
    static func peaks(_ url: URL, bars: Int = 72) async -> [Float] {
        await Task.detached(priority: .utility) { () -> [Float] in
            guard let f = try? AVAudioFile(forReading: url), f.length > 0 else { return [] }
            let total = f.length
            let win = AVAudioFrameCount(min(4096, max(256, total / Int64(bars))))
            guard let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: win) else { return [] }
            var out: [Float] = []
            for i in 0..<bars {
                f.framePosition = AVAudioFramePosition(Int64(i) * total / Int64(bars))
                do { try f.read(into: buf, frameCount: win) } catch { out.append(0); continue }
                var m: Float = 0
                if let ch = buf.floatChannelData {
                    for k in 0..<Int(buf.frameLength) { m = max(m, abs(ch[0][k])) }
                }
                out.append(min(1, m))
            }
            let top = max(out.max() ?? 1, 0.05)
            return out.map { $0 / top }
        }.value
    }
}

// MARK: - Yon paneldan tashlash

private final class URLBox: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [URL] = []
    func add(_ u: URL) { lock.lock(); items.append(u); lock.unlock() }
    var all: [URL] { lock.lock(); defer { lock.unlock() }; return items }
}

extension FinderState {
    func dropProviders(_ providers: [NSItemProvider], to dest: URL) {
        let box = URLBox()
        let group = DispatchGroup()
        for p in providers {
            group.enter()
            _ = p.loadObject(ofClass: URL.self) { u, _ in
                if let u { box.add(u) }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            Task { @MainActor in
                let urls = box.all
                guard !urls.isEmpty else { return }
                let va = Volumes.shared.volume(of: urls[0]), vb = Volumes.shared.volume(of: dest)
                let same = va != nil && va?.url == vb?.url
                let copy = NSEvent.modifierFlags.contains(.option) || !same
                self.dropped(urls, to: dest, copy: copy)
            }
        }
    }
}
