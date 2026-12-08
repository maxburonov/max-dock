import SwiftUI
import AppKit
import ServiceManagement
import ApplicationServices
import Combine

@main
enum MaxDockMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.mainMenu = MaxDockMain.makeMenu()
        withExtendedLifetime(delegate) { app.run() }
    }

    /// Ko'rinmas asosiy menyu: matn maydonlarida ⌘V/⌘C/⌘X/⌘A/⌘Z va ⌘Q ishlaydi
    @MainActor static func makeMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Max Dock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        // ⌘W — faqat oldingi oynani yopadi (sozlamalar va h.k.), ilovani emas
        let fileItem = NSMenuItem(); main.addItem(fileItem)
        let file = NSMenu(title: "File")
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = file
        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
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
        ClipboardStore.shared.saveNow()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        // maxdock://finder?path=… (Dock'dagi Max Finder belgisidan)
        if let link = urls.first(where: { $0.scheme == "maxdock" }) {
            guard maxLicensed() else { ActivationWindow.show(); return }
            let p = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "path" })?.value
            FinderWindow.show(path: p.map { URL(fileURLWithPath: $0) })
            return
        }
        let local = urls.filter(\.isFileURL)
        let dirs = local.filter { u in
            let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            return v?.isDirectory == true && v?.isPackage != true
        }
        if let d = dirs.first {
            if maxLicensed() && Module.files.isOn { NSApp.activate(ignoringOtherApps: true); FinderWindow.show(path: d) }
            else { NSWorkspace.shared.open([d], withApplicationAt: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), configuration: NSWorkspace.OpenConfiguration()) }
            return
        }
        // Max Finder tizim ko'rgichi bo'lsa, boshqa dasturlardagi «Finderʼda körsatiş» fayl bilan keladi
        if FinderIntegration.fileViewerIsOurs, let f = local.first {
            if maxLicensed() && Module.files.isOn { NSApp.activate(ignoringOtherApps: true); FinderWindow.reveal(f) }
            else { FinderIntegration.revealInSystemFinder(local) }
            return
        }
        ConverterWindow.show(files: local)
    }
}

/// Barcha modullarni yoqish/o'chirish va tugmalarni ro'yxatdan o'tkazish shu yerda
@MainActor
final class AppController: NSObject, NSPopoverDelegate {
    static let shared = AppController()

    let updater = AutoUpdater()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var popoverHost: NSHostingController<AnyView>?
    private var permTimer: Timer?
    private var lastAX = false
    private var licenseSub: AnyCancellable?
    private var wasLicensed = false

    func launch() {
        Shield.denyDebugger()
        // Osilib qolgan ilova Max Dock'ni ham to'xtatib qo'ymasin
        AXUIElementSetMessagingTimeout(AX.systemWide, 0.3)
        setupStatusItem()
        AudioModel.shared.statusChanged = { [weak self] in self?.updateStatusIcon() }
        AwakeModel.shared.statusChanged = { [weak self] in self?.updateStatusIcon() }
        AppKeysStore.shared.onChange = { AppKeysStore.shared.register() }
        wasLicensed = LicenseModel.shared.isValid
        applyAll()
        updater.startBackground()
        LicenseModel.shared.recheckIfNeeded()
        licenseSub = LicenseModel.shared.$payload.dropFirst().receive(on: RunLoop.main).sink { _ in
            Task { @MainActor in AppController.shared.licenseChanged() }
        }
        if !wasLicensed { ActivationWindow.show() }

        // Ruxsat berilgach — kuzatuvchilarni qayta ishga tushiramiz
        lastAX = Perms.accessibility
        let t = Timer(timeInterval: 3, repeats: true) { _ in
            Task { @MainActor in AppController.shared.checkPermissions() }
        }
        RunLoop.main.add(t, forMode: .common)
        permTimer = t

        if wasLicensed && !UserDefaults.standard.bool(forKey: "onboarded") {
            UserDefaults.standard.set(true, forKey: "onboarded")
            SettingsWindow.show(.general)
        }
    }

    private func checkPermissions() {
        let ax = Perms.accessibility
        if ax != lastAX {
            lastAX = ax
            applyAll()
        }
    }

    /// Litsenziya holati o'zgarganda (faollashtirildi / bekor qilindi / muddati tugadi)
    func licenseChanged() {
        let ok = LicenseModel.shared.isValid
        guard ok != wasLicensed else { return }
        wasLicensed = ok
        if ok {
            ActivationWindow.close()
            applyAll()
            Toast.show(T("Max Dock faollaştirildi", "Max Dock activated", "Max Dock активирован"), icon: "checkmark.seal.fill", color: Theme.toggle)
            if !UserDefaults.standard.bool(forKey: "onboarded") {
                UserDefaults.standard.set(true, forKey: "onboarded")
                SettingsWindow.show(.general)
            }
        } else {
            stopAll()
            ActivationWindow.show()
        }
    }

    private func stopAll() {
        for hk in HK.allCases { HotkeyCenter.shared.unregister("hk.\(hk.rawValue)") }
        HotkeyCenter.shared.unregisterAll(prefix: "app.")
        ClipboardStore.shared.stop()
        SnippetStore.shared.stop()
        SnapController.shared.stopDrag()
        DockPreviewController.shared.stop()
        DownloadsSorter.shared.stop()
        MenuBarHider.shared.stop()
        SystemMonitor.shared.stop()
        ShelfModel.shared.stop()
        CalendarBar.shared.stop()
        DisplaysModel.shared.stop()
        updateStatusIcon()
    }

    func applyAll() {
        guard maxLicensed() else { stopAll(); return }
        applyHotkeys()
        // Bufer
        Module.clipboard.isOn ? ClipboardStore.shared.start() : ClipboardStore.shared.stop()
        // Shablonlar (Accessibility kerak)
        Module.snippets.isOn && Perms.accessibility ? SnippetStore.shared.start() : SnippetStore.shared.stop()
        // Oyna sudrab joylash
        Module.snap.isOn && Perms.accessibility ? SnapController.shared.startDrag() : SnapController.shared.stopDrag()
        // Dock ko'rinishlari
        Module.dockPreview.isOn && Perms.accessibility ? DockPreviewController.shared.start() : DockPreviewController.shared.stop()
        // Audio
        if Module.audio.isOn || Module.modes.isOn { AudioModel.shared.start() }
        // Yuklanmalar
        Module.downloads.isOn ? DownloadsSorter.shared.start() : DownloadsSorter.shared.stop()
        if Module.launcher.isOn { AppIndex.shared.refreshIfNeeded() }
        // Yangi bo'limlar
        Module.menuBar.isOn ? MenuBarHider.shared.start() : MenuBarHider.shared.stop()
        Module.monitor.isOn ? SystemMonitor.shared.start() : SystemMonitor.shared.stop()
        Module.shelf.isOn ? ShelfModel.shared.start() : ShelfModel.shared.stop()
        Module.calendar.isOn ? CalendarBar.shared.start() : CalendarBar.shared.stop()
        Module.displays.isOn ? DisplaysModel.shared.start() : DisplaysModel.shared.stop()
        Module.youtube.isOn ? YouTubeWidgets.shared.start() : YouTubeWidgets.shared.stop()
        updateStatusIcon()
    }

    func applyHotkeys() {
        let hc = HotkeyCenter.shared
        var failed: [String] = []
        for hk in HK.allCases {
            hc.unregister("hk.\(hk.rawValue)")
            guard hk.module.isOn, let key = hk.key else { continue }
            let ok = hc.register("hk.\(hk.rawValue)", key) { AppController.perform(hk) }
            if !ok { failed.append("\(key.display) — \(hk.title)") }
        }
        AppKeysStore.shared.register()
        if !failed.isEmpty && !HotkeyCenter.shared.suspended {
            Toast.show(T("Baʼzi tugmalar band", "Some shortcuts are taken", "Некоторые сочетания заняты"),
                       failed.prefix(3).joined(separator: "\n"), icon: "keyboard", color: Theme.amber, seconds: 4)
        }
    }

    static func perform(_ hk: HK) {
        guard maxLicensed() else { ActivationWindow.show(); return }
        switch hk {
        case .launcher: LauncherController.shared.toggle()
        case .clipCopy: ClipboardStore.shared.copyAndRemember()
        case .clipHistory: ClipboardPanelController.shared.toggle()
        case .clipPlain: ClipboardStore.shared.pasteLatestPlain()
        case .ocr: OCR.capture()
        case .translate: TranslateController.shared.translateSelection()
        case .mic: AudioModel.shared.toggleMic()
        case .convert: ConverterWindow.show(files: [])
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
        case .shelf: ShelfModel.shared.toggle()
        case .menuBarShow: MenuBarHider.shared.revealAll()
        case .files: FinderWindow.toggle()
        case .youtube: YouTubeWidgets.shared.toggle()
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
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        let hc = NSHostingController(rootView: menuRoot())
        hc.sizingOptions = .preferredContentSize
        popover.contentViewController = hc
        popoverHost = hc
        updateStatusIcon()
    }

    private func menuRoot() -> AnyView {
        AnyView(MenuBarView(close: { [weak self] in self?.popover.performClose(nil) })
            .environment(\.colorScheme, .dark)
            .langDirection()
            .id(UUID()))
    }

    func updateStatusIcon() {
        guard let b = statusItem?.button else { return }
        let muted = AudioModel.shared.micMuted && Module.audio.isOn
        let name = muted ? "mic.slash.fill" : (AwakeModel.shared.on ? "cup.and.saucer.fill" : "dock.rectangle")
        let img = NSImage(systemSymbolName: name, accessibilityDescription: "Max Dock")
        img?.isTemplate = !muted
        b.image = img
        b.contentTintColor = muted ? .systemRed : nil
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown { popover.performClose(nil); return }
        guard LicenseModel.shared.isValid else { ActivationWindow.show(); return }
        AudioModel.shared.refresh()
        popoverHost?.rootView = menuRoot()   // modullar o'zgargan bo'lsa — yangilanadi
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    // MARK: Ishga tushganda ochilish

    static var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Max Dock login item: \(error.localizedDescription)")
            }
        }
    }
}
