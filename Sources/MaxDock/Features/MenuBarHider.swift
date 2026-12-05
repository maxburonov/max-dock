import SwiftUI
import AppKit

// MARK: - Menyu paneli: belgilarni yashirish (Bartender / Hidden Bar usuli)
//
// Ikkita ajratgich belgisi qo'yiladi:
//   [doim yashirin] │ [yashirin] ‹ [doim ko'rinadi]
// Yig'ilganda ajratgich juda uzun bo'lib, chap tomonidagi belgilarni ekrandan chiqarib yuboradi.
// Belgilarni ⌘ tugmasini bosib turib sudrab, kerakli guruhga o'tkazasiz.

@MainActor
final class MenuBarHider: ObservableObject {
    static let shared = MenuBarHider()

    @Published private(set) var expanded = false
    @Published var showOnHover: Bool { didSet { UserDefaults.standard.set(showOnHover, forKey: "mb.hover"); updateMonitors() } }
    @Published var autoCollapse: Bool { didSet { UserDefaults.standard.set(autoCollapse, forKey: "mb.auto") } }
    @Published var useAlwaysHidden: Bool { didSet { UserDefaults.standard.set(useAlwaysHidden, forKey: "mb.always"); rebuild() } }
    @Published var items: [BarItem] = []

    private var toggleItem: NSStatusItem?
    private var hiddenSep: NSStatusItem?
    private var alwaysSep: NSStatusItem?
    private var collapseWork: DispatchWorkItem?
    private var mouseMonitor: Any?
    private var running = false
    private var showAll = false

    private static let farLength: CGFloat = 10_000

    private init() {
        let d = UserDefaults.standard
        showOnHover = d.object(forKey: "mb.hover") as? Bool ?? true
        autoCollapse = d.object(forKey: "mb.auto") as? Bool ?? true
        useAlwaysHidden = d.object(forKey: "mb.always") as? Bool ?? true
    }

    func start() {
        guard !running else { return }
        running = true
        rebuild()
        updateMonitors()
    }

    func stop() {
        guard running else { return }
        running = false
        for i in [toggleItem, hiddenSep, alwaysSep] { if let i { NSStatusBar.system.removeStatusItem(i) } }
        toggleItem = nil; hiddenSep = nil; alwaysSep = nil
        if let m = mouseMonitor { NSEvent.removeMonitor(m) }
        mouseMonitor = nil
        expanded = false
    }

    private func rebuild() {
        guard running else { return }
        for i in [toggleItem, hiddenSep, alwaysSep] { if let i { NSStatusBar.system.removeStatusItem(i) } }
        // Tartib: avval qo'shilgan o'ngroqda turadi
        let t = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        t.autosaveName = "maxdock.mb.toggle"
        if let b = t.button {
            b.target = self
            b.action = #selector(togglePressed)
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        toggleItem = t
        let h = NSStatusBar.system.statusItem(withLength: 1)
        h.autosaveName = "maxdock.mb.hidden"
        h.button?.title = ""
        hiddenSep = h
        if useAlwaysHidden {
            let a = NSStatusBar.system.statusItem(withLength: 1)
            a.autosaveName = "maxdock.mb.always"
            a.button?.title = ""
            alwaysSep = a
        } else {
            alwaysSep = nil
        }
        apply(expanded: false)
    }

    @objc private func togglePressed() {
        let e = NSApp.currentEvent
        // ⌥ yoki o'ng tugma — "doim yashirin"larni ham ko'rsatish
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.option) == true {
            showAll.toggle()
            apply(expanded: true)
        } else {
            showAll = false
            apply(expanded: !expanded)
        }
    }

    func toggle() { apply(expanded: !expanded) }

    func revealAll() {
        showAll = true
        apply(expanded: true)
    }

    private func apply(expanded e: Bool) {
        expanded = e
        if !e { showAll = false }
        let sep: NSFont = .systemFont(ofSize: 13, weight: .semibold)
        toggleItem?.button?.attributedTitle = NSAttributedString(string: e ? "›" : "‹", attributes: [.font: sep])
        // Yig'ilganda: ajratgich uzun — chapdagilar ekrandan chiqadi
        // Yig'ilgan: hiddenSep o'zi hammasini chiqaradi. Ochiq: faqat "doim yashirin"lar tashqarida qoladi.
        hiddenSep?.length = e ? 8 : Self.farLength
        alwaysSep?.length = !e ? 1 : (showAll ? 8 : Self.farLength)
        hiddenSep?.button?.title = e ? "│" : ""
        hiddenSep?.button?.alphaValue = 0.6
        alwaysSep?.button?.title = (e && showAll) ? "┊" : ""
        scheduleCollapse()
        if e { refreshItems() }
    }

    /// Yangi Max Dock belgisi "doim yashirin" chetiga tushib qolmasin:
    /// birinchi marta yaratilishidan oldin uni ‹ dan o'ngroqqa (ko'rinadigan qismga) joylaymiz.
    static func placeNew(_ autosave: String) {
        let d = UserDefaults.standard
        let key = "NSStatusItem Preferred Position \(autosave)"
        guard d.object(forKey: key) == nil, Module.menuBar.isOn else { return }
        let toggle = d.double(forKey: "NSStatusItem Preferred Position maxdock.mb.toggle")
        guard toggle > 40 else { return }
        d.set(toggle - 30, forKey: key)   // o'ngdan o'lchanadi: kichikroq — o'ngroq
    }

    /// Yashirin ilovaning menyusi ochiq turgan bo'lsa — yig'ilmaymiz
    private func popupMenuOpen() -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return false }
        let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        return list.contains { (($0[kCGWindowLayer as String] as? Int) ?? 0) >= menuLevel && (($0[kCGWindowLayer as String] as? Int) ?? 0) < 1000 }
    }

    private func scheduleCollapse() {
        collapseWork?.cancel()
        guard expanded, autoCollapse else { return }
        let w = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                // Sichqoncha menyu panelida turgan bo'lsa — kutamiz
                if self.mouseInMenuBar() || self.popupMenuOpen() { self.scheduleCollapse() } else { self.apply(expanded: false) }
            }
        }
        collapseWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: w)
    }

    private func updateMonitors() {
        if let m = mouseMonitor { NSEvent.removeMonitor(m) }
        mouseMonitor = nil
        guard running, showOnHover else { return }
        var enteredAt: Date?
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.mouseInMenuBar() {
                    if enteredAt == nil { enteredAt = Date() }
                    // 0.35 s turib qolsa — ochiladi (tasodifiy tegishdan saqlaydi)
                    if !self.expanded, let t = enteredAt, Date().timeIntervalSince(t) > 0.35 { self.apply(expanded: true) }
                } else {
                    enteredAt = nil
                }
            }
        }
    }

    private func mouseInMenuBar() -> Bool {
        let p = NSEvent.mouseLocation
        guard let s = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) else { return false }
        let barH = s.frame.maxY - s.visibleFrame.maxY
        // Ekranning o'ng yarmida, menyu paneli balandligida
        return p.y >= s.frame.maxY - max(barH, 24) && p.x > s.frame.midX
    }

    // MARK: Belgilar ro'yxati (sozlamalarda ko'rsatish uchun)

    struct BarItem: Identifiable, Hashable {
        let id: Int
        let owner: String
        let bundleID: String?
        let x: CGFloat
        var group: Group
        enum Group { case visible, hidden, always }
    }

    func refreshItems() {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        let hx = hiddenSep?.button?.window?.frame.minX ?? 0
        let ax = alwaysSep?.button?.window?.frame.minX ?? -1
        var out: [BarItem] = []
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 25,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let num = w[kCGWindowNumber as String] as? Int,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat], let x = b["X"] else { continue }
            if pid == me { continue }
            let owner = (w[kCGWindowOwnerName as String] as? String) ?? "?"
            if owner == "Window Server" { continue }
            let app = NSRunningApplication(processIdentifier: pid)
            let g: BarItem.Group = x > hx ? .visible : (x > ax ? .hidden : .always)
            out.append(BarItem(id: num, owner: app?.localizedName ?? owner, bundleID: app?.bundleIdentifier, x: x, group: g))
        }
        items = out.sorted { $0.x > $1.x }
    }
}

// MARK: - Sozlamalar

struct MenuBarSettings: View {
    @ObservedObject var m = MenuBarHider.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            group(T("Doim körinadi", "Always shown", "Всегда видны"),
                  T("Menyu panelida turadi", "Stay in the menu bar", "Остаются в строке меню"), .visible)
            group(T("Yaşirin", "Hidden", "Скрытые"),
                  T("‹ belgisini bosganda yoki siçqonçani olib borganda çiqadi", "Shown when you click ‹ or hover the menu bar",
                    "Появляются по нажатию ‹ или при наведении"), .hidden)
            if m.useAlwaysHidden {
                group(T("Doim yaşirin", "Always hidden", "Всегда скрыты"),
                      T("⌥ bosib ‹ ni bossangiz çiqadi", "Shown with ⌥-click on ‹", "Появляются по ⌥-клику на ‹"), .always)
            }
            Text(T("Belgini boşqa guruhga ötkaziş: ⌘ tugmasini bosib turib, belgini ‹ yoki │ ajratgiçdan öngga yoki çapga suring.",
                   "To move an icon, hold ⌘ and drag it to the other side of ‹ or │.",
                   "Чтобы переместить значок, удерживайте ⌘ и перетащите его через ‹ или │."))
                .font(.system(size: 12.5)).foregroundStyle(Theme.muted).padding(.horizontal, 6)
            SettingsGroup {
                SettingRow(title: T("Siçqonçani menyu paneliga olib borganda oçiş", "Show when hovering the menu bar", "Показывать при наведении на строку меню")) {
                    Toggle("", isOn: $m.showOnHover).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
                SettingRow(title: T("5 soniyadan keyin özi yopilsin", "Hide again after 5 seconds", "Скрывать снова через 5 секунд")) {
                    Toggle("", isOn: $m.autoCollapse).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
                SettingRow(title: T("«Doim yaşirin» guruhi", "“Always hidden” group", "Группа «Всегда скрыты»"), last: true) {
                    Toggle("", isOn: $m.useAlwaysHidden).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
            }
        }
        .onAppear { m.refreshItems() }
    }

    func group(_ title: String, _ sub: String, _ g: MenuBarHider.BarItem.Group) -> some View {
        let list = m.items.filter { $0.group == g }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(sub).font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            if list.isEmpty {
                Text(T("Hozirça böş", "Empty for now", "Пока пусто")).font(.system(size: 12.5)).foregroundStyle(Theme.muted)
            } else {
                FlowRow(items: list) { it in
                    HStack(spacing: 8) {
                        AppIconView(bundleID: it.bundleID, size: 22)
                        Text(it.owner).font(.system(size: 13)).lineLimit(1)
                    }
                    .padding(.leading, 7).padding(.trailing, 12).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.cardHi))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(16)
    }
}

/// Oddiy oqim joylashuvi (macOS 13 uchun Layout)
struct FlowRow<Item: Identifiable, Cell: View>: View {
    let items: [Item]
    @ViewBuilder var cell: (Item) -> Cell
    var body: some View {
        FlowLayout(spacing: 8) { ForEach(items) { cell($0) } }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 600
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, w: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > maxW && x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing; rowH = max(rowH, sz.height); w = max(w, x)
        }
        return CGSize(width: min(maxW, w), height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX && x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
    }
}
