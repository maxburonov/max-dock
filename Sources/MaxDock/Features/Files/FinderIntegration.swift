import AppKit
import UniformTypeIdentifiers

extension FilesPrefs {
    /// Max Dock'dagi «Finderʼda körsatiş» tugmalari Max Finderʼni ochsin
    static var replaceReveal: Bool { get { d.object(forKey: "files.replaceReveal") as? Bool ?? true } set { d.set(newValue, forKey: "files.replaceReveal") } }
}

/// Max Dock ichidagi «Finderʼda körsatiş» — Max Finder yoki odatdagi Finder
enum RevealInFinder {
    nonisolated static func show(_ urls: [URL]) {
        Task { @MainActor in
            guard let first = urls.first else { return }
            if Module.files.isOn && FilesPrefs.replaceReveal && maxLicensed() { FinderWindow.reveal(first) }
            else { FinderIntegration.revealInSystemFinder(urls) }
        }
    }
}

enum FinderIntegration {
    static var launcherURL: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Max Finder.app") }
    static var launcherExists: Bool { FileManager.default.fileExists(atPath: launcherURL.path) }

    // MARK: Dock

    private static func readDock() -> [String: Any]? {
        let out = FSShell.run("/usr/bin/defaults", ["export", "com.apple.dock", "-"]).out
        guard let data = out.data(using: .utf8),
              let obj = try? PropertyListSerialization.propertyList(from: data, options: .mutableContainersAndLeaves, format: nil) as? [String: Any]
        else { return nil }
        return obj
    }

    private static func isOurs(_ tile: [String: Any]) -> Bool {
        guard let td = tile["tile-data"] as? [String: Any] else { return false }
        if let fd = td["file-data"] as? [String: Any], let s = fd["_CFURLString"] as? String, s.contains("Max%20Finder.app") { return true }
        return false
    }

    static var inDock: Bool {
        guard let d = readDock(), let apps = d["persistent-apps"] as? [[String: Any]] else { return false }
        return apps.contains(where: isOurs)
    }

    private static func writeDock(_ dict: [String: Any]) -> Bool {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0) else { return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        p.arguments = ["import", "com.apple.dock", "-"]
        let inp = Pipe()
        p.standardInput = inp
        p.standardOutput = Pipe()
        p.standardError = Pipe()
        do { try p.run() } catch { return false }
        try? inp.fileHandleForWriting.write(contentsOf: data)
        try? inp.fileHandleForWriting.close()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return false }
        FSShell.run("/usr/bin/killall", ["Dock"])
        return true
    }

    /// Max Finder belgisini Dock'da Finder yoniga qo'yadi (ikkinchi o'rinda)
    static func addToDock(done: @escaping (Bool) -> Void) {
        guard launcherExists else { done(false); return }
        let url = launcherURL
        DispatchQueue.global(qos: .userInitiated).async {
            var ok = false
            if var d = readDock() {
                var apps = d["persistent-apps"] as? [[String: Any]] ?? []
                if !apps.contains(where: isOurs) {
                    let u = url.absoluteString.hasSuffix("/") ? url.absoluteString : url.absoluteString + "/"
                    let tile: [String: Any] = ["tile-data": ["file-data": ["_CFURLString": u, "_CFURLStringType": 15] as [String: Any],
                                                             "file-label": "Max Finder"] as [String: Any],
                                               "tile-type": "file-tile"]
                    apps.insert(tile, at: 0)
                    d["persistent-apps"] = apps
                    ok = writeDock(d)
                } else { ok = true }
            }
            DispatchQueue.main.async { done(ok) }
        }
    }

    static func removeFromDock(done: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var ok = false
            if var d = readDock() {
                let apps = (d["persistent-apps"] as? [[String: Any]] ?? []).filter { !isOurs($0) }
                d["persistent-apps"] = apps
                ok = writeDock(d)
            }
            DispatchQueue.main.async { done(ok) }
        }
    }

    // MARK: Standart papka ko'rgichi
    // Ikkita tizim sozlamasi kerak: (1) NSFileViewer — boshqa dasturlardagi «Finderʼda körsatiş»,
    // (2) public.folder uchun Launch Services ishlovchisi — papkani oçiş (masalan Alfred, brauzer yuklamalari).

    private static let folderType = UTType.folder.identifier as CFString
    private static let finderID = "com.apple.finder"
    private static var ourID: String { Bundle.main.bundleIdentifier ?? "uz.max.dock" }

    private static var lsHandler: String? {
        LSCopyDefaultRoleHandlerForContentType(folderType, LSRolesMask.all)?.takeRetainedValue() as String?
    }

    /// NSFileViewer — butun tizim uchun (global domen)
    static var fileViewerID: String? {
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return CFPreferencesCopyValue("NSFileViewer" as CFString, kCFPreferencesAnyApplication,
                                      kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? String
    }

    static var fileViewerIsOurs: Bool { fileViewerID == ourID }

    static var isDefaultViewer: Bool {
        fileViewerIsOurs || lsHandler?.caseInsensitiveCompare(ourID) == .orderedSame
    }

    /// Oxirgi xatoning matni (Toast'da ko'rsatiladi, sababini topish uchun)
    static var lastError: String?

    /// Papka ko'rgichini almashtiradi. `done(true)` — sozlama tizimda ham o'qib tekshirildi.
    static func setDefaultViewer(_ on: Bool, done: @escaping (Bool) -> Void) {
        lastError = nil
        // Ilova Launch Services'da shu bundle ID bilan ro'yxatdan o'tgan bo'lishi kerak
        LSRegisterURL(Bundle.main.bundleURL as CFURL, true)
        let st = LSSetDefaultRoleHandlerForContentType(folderType, LSRolesMask.all, (on ? ourID : finderID) as CFString)
        CFPreferencesSetValue("NSFileViewer" as CFString, on ? (ourID as CFString) : nil,
                              kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)

        func viewerOK() -> Bool { on ? fileViewerIsOurs : (fileViewerID == nil || fileViewerID == finderID) }
        func lsOK() -> Bool {
            let h = lsHandler
            return on ? (h?.caseInsensitiveCompare(ourID) == .orderedSame) : (h == nil || h == finderID)
        }
        // Launch Services o'zgarishni bir oz kechikib qo'llaydi — qisqa kutamiz
        var tries = 0
        func poll() {
            if viewerOK() && lsOK() { done(true); return }
            tries += 1
            if tries < 15 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: poll); return }
            lastError = "LS \(st), handler=\(lsHandler ?? "-"), NSFileViewer=\(fileViewerID ?? "-")"
            // «Finderʼda körsatiş» uçun NSFileViewer yetarli; papka oçiş sozlamasi qabul qilinmagan bo'lsa ham ishlaydi
            // Yoqishda NSFileViewer yetarli; öçirishda ikkalasi ham Finderʼga qaytishi shart
            done(on ? viewerOK() : (viewerOK() && lsOK()))
        }
        poll()
    }

    /// Tizim Finder'ida ko'rsatadi (Max Finder ko'rgich bo'lganda ham aylanib kelmaydi)
    static func revealInSystemFinder(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if !fileViewerIsOurs { NSWorkspace.shared.activateFileViewerSelecting(urls); return }
        let finder = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
        let dirs = urls.map { u -> URL in
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir)
            return isDir.boolValue ? u : u.deletingLastPathComponent()
        }
        NSWorkspace.shared.open(dirs, withApplicationAt: finder, configuration: NSWorkspace.OpenConfiguration())
    }
}
