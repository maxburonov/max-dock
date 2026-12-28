import SwiftUI
import AppKit
import ServiceManagement
import ApplicationServices

@main
enum MaxDockMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // Faqat menyu paneli: Dock'da hech qachon ko'rinmaydi
        app.setActivationPolicy(.accessory)
        app.mainMenu = MaxDockMain.makeMenu()
        withExtendedLifetime(delegate) { app.run() }
    }

    /// Ko'rinmas asosiy menyu: matn maydonlarida ⌘V/⌘C/⌘X/⌘A/⌘Z, ⌘W va ⌘Q ishlaydi
    @MainActor static func makeMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: T("Max Dockni yopiş", "Quit Max Dock", "Завершить Max Dock"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let fileItem = NSMenuItem(); main.addItem(fileItem)
        let file = NSMenu(title: T("Fayl", "File", "Файл"))
        file.addItem(withTitle: T("Oynani yopiş", "Close Window", "Закрыть окно"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = file
        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: T("Tahrir", "Edit", "Правка"))
        edit.addItem(withTitle: T("Qaytariş", "Undo", "Отменить"), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: T("Qayta bajariş", "Redo", "Повторить"), action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: T("Qirqiş", "Cut", "Вырезать"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: T("Nusxalaş", "Copy", "Скопировать"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: T("Joylaş", "Paste", "Вставить"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: T("Hammasini tanlaş", "Select All", "Выбрать все"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        return main
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let services = ServiceProvider()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = services
        NSUpdateDynamicServices()
        AppController.shared.launch()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if FinderWindow.isOpen { FinderWindow.show(); return true }
        SettingsWindow.show()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        ClipboardStore.shared.saveNow(wait: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        // maxdock://finder?path=… (Dock'dagi Max Finder yorlig'idan)
        if let link = urls.first(where: { $0.scheme == "maxdock" }) {
            let p = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "path" })?.value
            let dir = p.map { URL(fileURLWithPath: $0) }
            if Module.files.isOn { FinderWindow.show(path: dir) }
            else {
                // Max Finder moduli o'chiq — tizim Finder'i ochiladi
                NSWorkspace.shared.open([dir ?? URL(fileURLWithPath: NSHomeDirectory())], withApplicationAt: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), configuration: NSWorkspace.OpenConfiguration())
            }
            return
        }
        let local = urls.filter(\.isFileURL)
        let dirs = local.filter { u in
            let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            return v?.isDirectory == true && v?.isPackage != true
        }
        if let d = dirs.first {
            if Module.files.isOn { NSApp.activate(ignoringOtherApps: true); FinderWindow.show(path: d) }
            else { NSWorkspace.shared.open([d], withApplicationAt: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), configuration: NSWorkspace.OpenConfiguration()) }
            return
        }
        if FinderIntegration.fileViewerIsOurs, let f = local.first {
            if Module.files.isOn { NSApp.activate(ignoringOtherApps: true); FinderWindow.reveal(f) }
            else { FinderIntegration.revealInSystemFinder(local) }
            return
        }
        if Module.converter.isOn { ConverterWindow.show(files: local) }
    }
}

// MARK: - Modullar boshqaruvi
//
// Har modul alohida: yoqish/o'chirish faqat o'sha modulga tegadi. Ruxsat o'zgarsa — faqat shunga bog'liq modullar.

@MainActor
final class AppController: NSObject, NSPopoverDelegate {
    static let shared = AppController()

    let updater = AutoUpdater()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var popoverHost: NSHostingController<AnyView>?
    private var permTimer: Timer?
    private var lastAX = false
    private var lastScreen = false

    func launch() {
        // Osilib qolgan ilova Max Dock'ni ham to'xtatib qo'ymasin
        AXUIElementSetMessagingTimeout(AX.systemWide, 0.3)
        setupStatusItem()
        AudioModel.shared.statusChanged = { [weak self] in self?.updateStatusIcon() }
        AwakeModel.shared.statusChanged = { [weak self] in self?.updateStatusIcon() }
        applyAll()
        updater.startBackground()

        // Ruxsat berilgach — faqat tegishli modullar qayta ishga tushadi
        lastAX = Perms.accessibility
        lastScreen = Perms.screen
        let t = Timer(timeInterval: 3, repeats: true) { _ in Task { @MainActor in AppController.shared.checkPermissions() } }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        permTimer = t

        if !UserDefaults.standard.bool(forKey: "onboarded.1.0") {
            UserDefaults.standard.set(true, forKey: "onboarded.1.0")
            SettingsWindow.show(.general)
        }
    }

    private func checkPermissions() {
        let ax = Perms.accessibility, sc = Perms.screen
        if ax != lastAX {
            lastAX = ax
            HotkeyCenter.shared.refresh()
            for m in [Module.snap, .dockPreview, .altTab] { apply(m) }
        }
        if sc != lastScreen { lastScreen = sc }
    }

    func applyAll() {
        applyHotkeys()
        for m in Module.allCases { apply(m) }
        updateStatusIcon()
    }

    /// Bitta modulni holatiga qarab yoqadi/o'chiradi
    func apply(_ m: Module) {
        let on = m.isOn
        switch m {
        case .clipboard: on ? ClipboardStore.shared.start() : ClipboardStore.shared.stop()
        case .files: break                                   // oyna talab bo'yicha ochiladi
        case .launcher: if on { AppIndex.shared.refreshIfNeeded() }
        case .snap: on && Perms.accessibility && SnapController.shared.dragEnabled ? SnapController.shared.startDrag() : SnapController.shared.stopDrag()
        case .altTab: break
        case .dockPreview: on && Perms.accessibility ? DockPreviewController.shared.start() : DockPreviewController.shared.stop()
        case .audio, .awake:
            // Modul o'chirilsa uyg'oq rejim ham to'xtaydi (aks holda Mac hech qachon uxlamay, tugmasi esa yashirin qolardi)
            if m == .awake, !on, AwakeModel.shared.on { AwakeModel.shared.stop() }
            if Module.audio.isOn || Module.awake.isOn { AudioModel.shared.start() }
        case .converter: break
        case .tidy: on ? TidyModel.shared.start() : TidyModel.shared.stop()
        case .voice: on ? VoiceEngine.shared.start() : VoiceEngine.shared.stop()
        }
        applyHotkeys(for: m)
        updateStatusIcon()
    }

    func applyHotkeys() {
        var failed: [String] = []
        for hk in HK.allCases { if !registerHotkey(hk) { failed.append("\(hk.key?.display ?? "") — \(hk.title)") } }
        if !failed.isEmpty && !HotkeyCenter.shared.suspended && !HotkeyCenter.shared.tapActive {
            Toast.show(T("Baʼzi tugmalar band", "Some shortcuts are taken", "Некоторые сочетания заняты"),
                       failed.prefix(3).joined(separator: "\n"), icon: "keyboard", color: Theme.amber, seconds: 4)
        }
    }

    func applyHotkeys(for m: Module) {
        for hk in HK.allCases where hk.module == m { registerHotkey(hk) }
    }

    /// true — ro'yxatdan o'tdi yoki kerak emas
    @discardableResult
    private func registerHotkey(_ hk: HK) -> Bool {
        let hc = HotkeyCenter.shared
        let name = "hk.\(hk.rawValue)"
        hc.unregister(name)
        guard hk.module.isOn, let key = hk.key else { return true }
        switch hk {
        case .voice:
            return hc.register(name, key, up: { VoiceEngine.shared.keyUp() }, cancel: { VoiceEngine.shared.cancelIfJustStarted() }) { VoiceEngine.shared.keyDown() }
        default:
            return hc.register(name, key) { AppController.perform(hk) }
        }
    }

    static func perform(_ hk: HK) {
        switch hk {
        case .launcher: LauncherController.shared.toggle()
        case .clipCopy: ClipboardStore.shared.copyAndRemember()
        case .clipHistory: ClipboardPanelController.shared.toggle()
        case .clipPlain: ClipboardStore.shared.pasteLatestPlain()
        case .mic: AudioModel.shared.toggleMic()
        case .convert: ConverterWindow.show(files: [])
        case .files: FinderWindow.toggle()
        case .voice: VoiceEngine.shared.keyDown()
        case .voiceReplace: VoiceEngine.shared.replaceSelection()
        case .snapLeft: SnapController.shared.apply(.left)
        case .snapRight: SnapController.shared.apply(.right)
        case .snapTop: SnapController.shared.apply(.top)
        case .snapBottom: SnapController.shared.apply(.bottom)
        case .snapMax: SnapController.shared.apply(.max)
        case .snapCenter: SnapController.shared.apply(.center)
        case .snapTL: SnapController.shared.apply(.tl)
        case .snapTR: SnapController.shared.apply(.tr)
        case .snapBL: SnapController.shared.apply(.bl)
        case .snapBR: SnapController.shared.apply(.br)
        case .snapThirdL: SnapController.shared.apply(.thirdL)
        case .snapThirdC: SnapController.shared.apply(.thirdC)
        case .snapThirdR: SnapController.shared.apply(.thirdR)
        case .snapRestore: SnapController.shared.restore()
        case .altTab: AltTabController.shared.step(1)
        case .altTabBack: AltTabController.shared.step(-1)
        }
    }

    // MARK: Menyu paneli

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = item.button {
            b.target = self
            b.action = #selector(togglePopover(_:))
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        let hc = NSHostingController(rootView: menuRoot())
        hc.sizingOptions = .preferredContentSize
        popover.contentViewController = hc
        popoverHost = hc
        updateStatusIcon()
    }

    private func menuRoot() -> AnyView {
        AnyView(MenuBarView(close: { [weak self] in self?.popover.performClose(nil) }).langDirection().id(UUID()))
    }

    func updateStatusIcon() {
        guard let b = statusItem?.button else { return }
        let muted = AudioModel.shared.micMuted && Module.audio.isOn
        let listening = VoiceEngine.shared.listening
        let awake = AwakeModel.shared.on && Module.awake.isOn
        let name = listening ? "mic.fill" : muted ? "mic.slash.fill" : (awake ? "cup.and.saucer.fill" : "dock.rectangle")
        var img = NSImage(systemSymbolName: name, accessibilityDescription: "Max Dock")
        if muted || listening {
            // Qizil belgi: shablon bo'lmagan rasmga tint ta'sir qilmaydi — rangni belgining o'ziga beramiz
            img = img?.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [.systemRed]))
            img?.isTemplate = false
        } else {
            img?.isTemplate = true
        }
        b.image = img
        b.contentTintColor = nil
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown { popover.performClose(nil); return }
        AudioModel.shared.refresh()
        popoverHost?.rootView = menuRoot()
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    // MARK: Ishga tushganda ochilish

    static var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch { NSLog("Max Dock login item: \(error.localizedDescription)") }
        }
    }
}
