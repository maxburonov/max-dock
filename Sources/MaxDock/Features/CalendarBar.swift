import SwiftUI
import AppKit
import EventKit

// MARK: - Kalendar (Fantastical / Itsycal o'rniga)
// Menyu panelida sana; bosilganda oy, bugungi uchrashuvlar va oddiy so'z bilan uchrashuv qo'shish.

@MainActor
final class CalendarBar: NSObject, ObservableObject, NSPopoverDelegate {
    static let shared = CalendarBar()

    let store = EKEventStore()
    @Published var access = false
    @Published var month = Date()
    @Published var events: [EKEvent] = []          // tanlangan oy
    @Published var remind: Bool { didSet { UserDefaults.standard.set(remind, forKey: "cal.remind") } }
    @Published var showWeekday: Bool { didSet { UserDefaults.standard.set(showWeekday, forKey: "cal.weekday"); render() } }

    private var item: NSStatusItem?
    private let popover = NSPopover()
    private var timer: Timer?
    private var reminded: Set<String> = []

    private override init() {
        let d = UserDefaults.standard
        remind = d.object(forKey: "cal.remind") as? Bool ?? true
        showWeekday = d.object(forKey: "cal.weekday") as? Bool ?? true
        super.init()
    }

    private var cachedCal: (Lang, Calendar)?
    var calendar: Calendar {
        let l = Lang.current
        if let c = cachedCal, c.0 == l { return c.1 }
        var c = Calendar(identifier: .gregorian)
        c.locale = l.locale
        c.firstWeekday = l == .en ? 1 : 2
        cachedCal = (l, c)
        return c
    }

    func start() {
        guard item == nil else { return }
        MenuBarHider.placeNew("maxdock.calendar")
        let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        it.autosaveName = "maxdock.calendar"
        it.button?.target = self
        it.button?.action = #selector(toggle)
        item = it
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        render()
        requestAccess()
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged), name: .EKEventStoreChanged, object: store)
        let t = Timer(timeInterval: 30, repeats: true) { _ in Task { @MainActor in CalendarBar.shared.minuteTick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if let it = item { NSStatusBar.system.removeStatusItem(it) }
        item = nil
        NotificationCenter.default.removeObserver(self, name: .EKEventStoreChanged, object: store)
    }

    func requestAccess() {
        let done: (Bool) -> Void = { ok in Task { @MainActor in CalendarBar.shared.access = ok; CalendarBar.shared.reload() } }
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { ok, _ in done(ok) }
        } else {
            store.requestAccess(to: .event) { ok, _ in done(ok) }
        }
    }

    @objc private func storeChanged() { reload() }

    @objc private func toggle() {
        guard let b = item?.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        month = Date()
        reload()
        let hc = NSHostingController(rootView: CalendarPopover().environment(\.colorScheme, .dark).langDirection())
        hc.sizingOptions = .preferredContentSize
        popover.contentViewController = hc
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func minuteTick() {
        render()
        guard remind, access else { return }
        let now = Date()
        let soon = store.events(matching: store.predicateForEvents(withStart: now, end: now.addingTimeInterval(11 * 60), calendars: nil))
        for e in soon where !e.isAllDay {
            let id = (e.eventIdentifier ?? e.title) + "\(e.startDate.timeIntervalSince1970)"
            let mins = e.startDate.timeIntervalSince(now) / 60
            guard mins <= 10, mins > 0, !reminded.contains(id) else { continue }
            reminded.insert(id)
            var actions: [ToastAction] = []
            if let link = Self.meetingLink(e) {
                actions.append(ToastAction(title: T("Qöşiliş", "Join", "Подключиться"), run: { NSWorkspace.shared.open(link) }))
            }
            Toast.show(e.title ?? "", T("\(Int(mins.rounded(.up))) daqiqadan keyin", "In \(Int(mins.rounded(.up))) min", "Через \(Int(mins.rounded(.up))) мин"),
                       icon: "calendar", color: Theme.coral, actions: actions, seconds: 8)
        }
    }

    func reload() {
        guard access else { events = []; return }
        let cal = calendar
        guard let start = cal.date(from: cal.dateComponents([.year, .month], from: month)),
              let end = cal.date(byAdding: .month, value: 1, to: start) else { return }
        events = store.events(matching: store.predicateForEvents(withStart: start.addingTimeInterval(-7 * 86400),
                                                                   end: end.addingTimeInterval(7 * 86400), calendars: nil))
            .sorted { $0.startDate < $1.startDate }
    }

    func render() {
        guard let b = item?.button else { return }
        let f = DateFormatter()
        f.locale = Lang.current.locale
        f.setLocalizedDateFormatFromTemplate(showWeekday ? "EEEdMMM" : "dMMM")
        b.attributedTitle = NSAttributedString(string: f.string(from: Date()),
                                               attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)])
    }

    func events(on day: Date) -> [EKEvent] {
        events.filter { calendar.isDate($0.startDate, inSameDayAs: day) || ($0.isAllDay && $0.startDate <= day && $0.endDate > day) }
    }

    static func meetingLink(_ e: EKEvent) -> URL? {
        var text = [e.location ?? "", e.notes ?? ""].joined(separator: " ")
        if let u = e.url { text += " " + u.absoluteString }
        let pattern = #"https?://[^\s<>"]*(zoom\.us|meet\.google\.com|teams\.microsoft\.com|t\.me|telemost\.yandex)[^\s<>"]*"#
        guard let r = text.range(of: pattern, options: .regularExpression) else { return nil }
        return URL(string: String(text[r]))
    }

    // MARK: Oddiy so'z bilan qo'shish

    @discardableResult
    func quickAdd(_ text: String) -> String? {
        guard access else { requestAccess(); return nil }
        guard let p = QuickEventParser.parse(text, calendar: calendar) else { return nil }
        let e = EKEvent(eventStore: store)
        e.title = p.title
        e.startDate = p.start
        e.endDate = p.start.addingTimeInterval(p.allDay ? 86400 : 3600)
        e.isAllDay = p.allDay
        e.calendar = store.defaultCalendarForNewEvents
        if !p.allDay { e.addAlarm(EKAlarm(relativeOffset: -600)) }
        do {
            try store.save(e, span: .thisEvent)
            reload()
            let f = DateFormatter(); f.locale = Lang.current.locale
            f.setLocalizedDateFormatFromTemplate(p.allDay ? "EEEdMMMM" : "EEEdMMMMHHmm")
            return f.string(from: p.start)
        } catch {
            return nil
        }
    }
}

// MARK: - Matndan sana/vaqt ajratish (özbekça, inglizcha, ruscha)

enum QuickEventParser {
    struct Result { let title: String; let start: Date; let allDay: Bool }

    private static func find(_ pattern: String, in s: String) -> (Range<String.Index>, [String?])? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)),
              let r = Range(m.range, in: s) else { return nil }
        let groups: [String?] = (1..<m.numberOfRanges).map { i in
            m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i))
        }
        return (r, groups)
    }

    static func parse(_ raw: String, calendar cal: Calendar, now: Date = Date()) -> Result? {
        // Tinish belgilarini bo'shliqqa (vaqtdagi nuqtadan tashqari); asl harf kattaligi saqlanadi
        var s = " " + raw.replacingOccurrences(of: #"[,;!?]|(?<!\d)\.|\.(?!\d)"#, with: " ", options: .regularExpression) + " "
        var day = cal.startOfDay(for: now)
        var explicitDay = false
        var hour: Int?, minute = 0

        // Nisbiy kunlar
        let rel: [String: Int] = ["bugun": 0, "ertaga": 1, "indinga": 2, "today": 0, "tomorrow": 1,
                                  "сегодня": 0, "завтра": 1, "послезавтра": 2]
        if case let (r, g)? = find(#"\b(posle zavtra|послезавтра|indinga|ertaga|bugun|tomorrow|today|завтра|сегодня)(da|ga)?\b"#, in: s),
           let w = g[0]?.lowercased(), let d = rel[w] {
            day = cal.date(byAdding: .day, value: d, to: day) ?? day
            explicitDay = true
            s.replaceSubrange(r, with: " ")
        }
        // Hafta kunlari (1 — yakshanba); uzunlari oldin, so'z chegarasi bilan
        let wd: [(String, Int)] = [("yakshanba", 1), ("yakşanba", 1), ("dushanba", 2), ("duşanba", 2), ("seshanba", 3), ("seşanba", 3),
                                   ("chorshanba", 4), ("çorşanba", 4), ("payshanba", 5), ("payşanba", 5), ("juma", 6),
                                   ("shanba", 7), ("şanba", 7),
                                   ("monday", 2), ("tuesday", 3), ("wednesday", 4), ("thursday", 5), ("friday", 6), ("saturday", 7), ("sunday", 1),
                                   ("понедельник", 2), ("вторник", 3), ("среду", 4), ("среда", 4), ("четверг", 5), ("пятницу", 6), ("пятница", 6),
                                   ("субботу", 7), ("суббота", 7), ("воскресенье", 1)]
        let alt = wd.map(\.0).sorted { $0.count > $1.count }.joined(separator: "|")
        if case let (r, g)? = find("\\b(\(alt))(\\s*kuni)?(da|ga)?\\b", in: s), let w = g[0]?.lowercased(),
           let n = wd.first(where: { $0.0 == w })?.1 {
            let base = cal.startOfDay(for: now)
            var add = (n - cal.component(.weekday, from: base) + 7) % 7
            if add == 0 { add = 7 }
            day = cal.date(byAdding: .day, value: add, to: base) ?? day
            explicitDay = true
            s.replaceSubrange(r, with: " ")
        }
        // Vaqt
        func ampm(_ h: Int, _ suf: String?) -> Int {
            guard let suf = suf?.lowercased() else { return h }
            if suf == "pm" && h < 12 { return h + 12 }
            if suf == "am" && h == 12 { return 0 }
            return h
        }
        if case let (r, g)? = find(#"\b(\d{1,2})[:.](\d{2})\s*(am|pm)?(\s*(da|ga))?\b"#, in: s), let h = Int(g[0] ?? "") {
            hour = ampm(h, g[2]); minute = Int(g[1] ?? "") ?? 0
            s.replaceSubrange(r, with: " ")
        } else if case let (r, g)? = find(#"\b(soat|at|в)\s+(\d{1,2})\s*(am|pm)?(\s*(da|ga))?\b"#, in: s), let h = Int(g[1] ?? "") {
            // "soat 3 da" — kunduzgi soat (1–7 → 13–19)
            hour = g[2] != nil ? ampm(h, g[2]) : ((1...7).contains(h) ? h + 12 : h)
            s.replaceSubrange(r, with: " ")
        } else if case let (r, g)? = find(#"\b(\d{1,2})\s*(am|pm)\b"#, in: s), let h = Int(g[0] ?? "") {
            hour = ampm(h, g[1])
            s.replaceSubrange(r, with: " ")
        }
        // Bog'lovchi so'zlar
        s = s.replacingOccurrences(of: #"(?i)\b(da|dan|ga|at|в|on|kuni|soat)\b"#, with: " ", options: .regularExpression)
        var title = s.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        if let f = title.first, f.isLowercase { title = f.uppercased() + title.dropFirst() }
        guard !title.isEmpty else { return nil }
        guard let h = hour, (0..<24).contains(h), (0..<60).contains(minute) else {
            return Result(title: title, start: day, allDay: true)
        }
        var start = cal.date(bySettingHour: h, minute: minute, second: 0, of: day) ?? day
        // Kun aytilmagan va vaqt o'tib ketgan — ertaga
        if !explicitDay && start < now { start = cal.date(byAdding: .day, value: 1, to: start) ?? start }
        return Result(title: title, start: start, allDay: false)
    }
}

// MARK: - Popover

struct CalendarPopover: View {
    @ObservedObject var c = CalendarBar.shared
    @State var text = ""
    @State var added: String?
    @State var failed = false

    var body: some View {
        let cal = c.calendar
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(monthTitle).font(.system(size: 18, weight: .bold))
                Spacer()
                Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(width: 26, height: 26) }.buttonStyle(.plain)
                Button { c.month = Date(); c.reload() } label: { Circle().fill(Theme.coral).frame(width: 8, height: 8).frame(width: 20, height: 26) }.buttonStyle(.plain)
                Button { shift(1) } label: { Image(systemName: "chevron.right").frame(width: 26, height: 26) }.buttonStyle(.plain)
            }.foregroundStyle(.white)

            let cols = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
            LazyVGrid(columns: cols, spacing: 2) {
                ForEach(weekdaySymbols, id: \.self) { d in
                    Text(d).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted).frame(height: 18)
                }
                ForEach(Array(days.enumerated()), id: \.offset) { _, d in
                    dayCell(d, cal: cal)
                }
            }

            if !c.access {
                VStack(alignment: .leading, spacing: 8) {
                    Text(T("Kalendarga ruxsat bering", "Allow calendar access", "Разрешите доступ к календарю")).font(.system(size: 13.5, weight: .semibold))
                    Button(T("Ruxsat beriş", "Grant", "Разрешить")) {
                        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(u) }
                        c.requestAccess()
                    }.buttonStyle(AccentButtonStyle())
                }.card(14, radius: 16)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(T("BUGUN", "TODAY", "СЕГОДНЯ")).font(.system(size: 11, weight: .semibold)).tracking(0.4).foregroundStyle(Theme.muted).padding(.bottom, 6)
                    let today = c.events(on: Date())
                    if today.isEmpty {
                        Text(T("Bugun uçraşuv yöq", "Nothing today", "Сегодня ничего нет")).font(.system(size: 13)).padding(.vertical, 6)
                    }
                    ForEach(Array(today.prefix(6).enumerated()), id: \.offset) { i, e in
                        HStack(alignment: .top, spacing: 10) {
                            RoundedRectangle(cornerRadius: 2).fill(Color(nsColor: e.calendar?.color ?? .systemPink)).frame(width: 4)
                            Text(e.isAllDay ? T("kun", "all day", "весь день") : timeText(e.startDate))
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced)).frame(width: 52, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.title ?? "").font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                                if let l = e.location, !l.isEmpty { Text(l).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1) }
                            }
                            Spacer()
                            if let link = CalendarBar.meetingLink(e) {
                                Button(T("Qöşiliş", "Join", "Войти")) { NSWorkspace.shared.open(link) }.buttonStyle(AccentButtonStyle(color: Theme.blue))
                            }
                        }
                        .padding(.vertical, 8)
                        .overlay(alignment: .top) { if i > 0 { Rectangle().fill(Theme.stroke).frame(height: 0.5) } }
                    }
                }.card(14, radius: 16)
            }

            HStack(spacing: 10) {
                Image(systemName: "plus").foregroundStyle(.white)
                TextField(T("ertaga 15:00 da Sardor bilan uçraşuv", "tomorrow 3pm meeting with Sardor", "завтра в 15:00 встреча с Сардором"), text: $text)
                    .textFieldStyle(.plain).font(.system(size: 13.5))
                    .onSubmit(add)
                Kbd(text: "↩")
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
            if let a = added {
                Text(T("✓ Qöşildi: \(a)", "✓ Added: \(a)", "✓ Добавлено: \(a)")).font(.system(size: 12)).foregroundStyle(Theme.green)
            } else if failed {
                Text(T("Tuşunmadim — masalan: «ertaga 15:00 studiya»", "Didn't get that — e.g. “tomorrow 3pm studio”", "Не понял — например: «завтра 15:00 студия»"))
                    .font(.system(size: 12)).foregroundStyle(Theme.amber)
            } else {
                Text(T("Oddiy söz bilan yozing — sana va vaqtni özi tuşunadi", "Type in plain words — date and time are understood",
                       "Пишите обычными словами — дата и время распознаются"))
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
        }
        .padding(18)
        .frame(width: 390)
        .background(Color(hex: 0x17191E))
    }

    var monthTitle: String {
        let f = DateFormatter(); f.locale = Lang.current.locale
        f.setLocalizedDateFormatFromTemplate("LLLLyyyy")
        return f.string(from: c.month).capitalized(with: Lang.current.locale)
    }

    var weekdaySymbols: [String] {
        let cal = c.calendar
        let s = cal.veryShortStandaloneWeekdaySymbols.count == 7 ? cal.shortStandaloneWeekdaySymbols : cal.shortWeekdaySymbols
        let i = cal.firstWeekday - 1
        return Array(s[i...] + s[..<i]).map { String($0.prefix(2)).capitalized }
    }

    /// Oy katakchalari: nil — bo'sh
    var days: [Date?] {
        let cal = c.calendar
        guard let first = cal.date(from: cal.dateComponents([.year, .month], from: c.month)),
              let range = cal.range(of: .day, in: .month, for: first) else { return [] }
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        return Array(repeating: nil, count: lead) + range.compactMap { cal.date(byAdding: .day, value: $0 - 1, to: first) }
    }

    @ViewBuilder func dayCell(_ d: Date?, cal: Calendar) -> some View {
        if let d {
            let today = cal.isDateInToday(d)
            let has = !c.events(on: d).isEmpty
            let weekend = cal.isDateInWeekend(d)
            ZStack(alignment: .bottom) {
                Text("\(cal.component(.day, from: d))")
                    .font(.system(size: 13.5, weight: today ? .bold : .regular))
                    .foregroundStyle(weekend && !today ? Color.white.opacity(0.7) : .white)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(today ? Theme.coral : .clear))
                if has && !today { Circle().fill(Theme.rose).frame(width: 4, height: 4).padding(.bottom, 4) }
            }
        } else {
            Color.clear.frame(height: 34)
        }
    }

    func timeText(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Lang.current.locale; f.setLocalizedDateFormatFromTemplate("HHmm")
        return f.string(from: d)
    }

    func shift(_ n: Int) {
        c.month = c.calendar.date(byAdding: .month, value: n, to: c.month) ?? c.month
        c.reload()
    }

    func add() {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        if let r = c.quickAdd(t) { added = r; failed = false; text = "" } else { failed = true; added = nil }
    }
}

struct CalendarSettings: View {
    @ObservedObject var c = CalendarBar.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsGroup {
                SettingRow(title: T("Menyu panelida hafta kuni ham", "Show the weekday in the menu bar", "Показывать день недели"),
                           sub: T("«Şa 5 dek» körinişida", "Like “Sat 5 Dec”", "Например «сб, 5 дек.»")) {
                    Toggle("", isOn: $c.showWeekday).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
                SettingRow(title: T("Uçraşuvdan 10 daqiqa oldin eslatiş", "Remind 10 minutes before", "Напоминать за 10 минут"),
                           sub: T("Zoom, Meet, Telegram havolasi bölsa — bir bosişda qöşilasiz", "One-click join for Zoom, Meet and Telegram links",
                                  "Подключение в один клик для Zoom, Meet и Telegram"), last: true) {
                    Toggle("", isOn: $c.remind).toggleStyle(.switch).labelsHidden().tint(Theme.toggle)
                }
            }
            if !c.access {
                Button(T("Kalendarga ruxsat beriş", "Allow calendar access", "Разрешить доступ к календарю")) { c.requestAccess() }
                    .buttonStyle(AccentButtonStyle())
            }
        }
    }
}
