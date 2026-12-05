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
            else { NSWorkspace.shared.activateFileViewerSelecting(urls) }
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
        inp.fileHandleForWriting.write(data)
        inp.fileHandleForWriting.closeFile()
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

    static var isDefaultViewer: Bool {
        guard let u = NSWorkspace.shared.urlForApplication(toOpen: UTType.folder) else { return false }
        return u.standardizedFileURL.path == Bundle.main.bundleURL.standardizedFileURL.path
    }

    /// Oxirgi xatoning matni (Toast'da ko'rsatiladi, sababini topish uchun)
    static var lastError: String?

    static func setDefaultViewer(_ on: Bool, done: @escaping (Bool) -> Void) {
        let app = on ? Bundle.main.bundleURL : URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
        let bid = on ? (Bundle.main.bundleIdentifier ?? "uz.max.dock") : "com.apple.finder"
        lastError = nil
        // 1) Launch Services: so'rovsiz ishlaydi va papkalar uchun ishonchli
        let st = LSSetDefaultRoleHandlerForContentType(UTType.folder.identifier as CFString, LSRolesMask.all, bid as CFString)
        if st == noErr, isDefaultViewer == on { done(true); return }
        // 2) NSWorkspace orqali
        NSWorkspace.shared.setDefaultApplication(at: app, toOpen: UTType.folder) { err in
            DispatchQueue.main.async {
                let applied = isDefaultViewer == on
                if err == nil && applied { done(true); return }
                lastError = err?.localizedDescription ?? (st != noErr ? "LS \(st)" : "not applied")
                done(false)
            }
        }
    }
}
