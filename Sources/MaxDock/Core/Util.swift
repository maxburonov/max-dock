import AppKit

enum Shell {
    static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    @discardableResult
    static func run(_ launchPath: String, _ args: [String]) -> (status: Int32, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: launchPath)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }
}

enum VersionCompare {
    /// "2.10.1" > "2.9" kabi raqamli solishtirish.
    static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            s.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}

enum Paths {
    static let fm = FileManager.default
    static var home: URL { fm.homeDirectoryForCurrentUser }
    static var support: URL {
        let u = home.appendingPathComponent("Library/Application Support/Max Dock", isDirectory: true)
        try? fm.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static var caches: URL {
        let u = home.appendingPathComponent("Library/Caches/uz.max.dock", isDirectory: true)
        try? fm.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    /// Mavjud bo'lsa "nom (1).ext", "nom (2).ext"...
    static func unique(_ url: URL) -> URL {
        guard fm.fileExists(atPath: url.path) else { return url }
        let dir = url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var i = 1
        while true {
            let name = ext.isEmpty ? "\(base) (\(i))" : "\(base) (\(i)).\(ext)"
            let c = dir.appendingPathComponent(name)
            if !fm.fileExists(atPath: c.path) { return c }
            i += 1
        }
    }
}

/// Modul yoqilganmi — "on.<nom>" kaliti.
enum Module: String, CaseIterable, Identifiable {
    case launcher, appKeys, clipboard, snippets, snap, altTab, dockPreview,
         menuBar, monitor, shelf, calendar, displays,
         ocr, translate, audio, awake, modes, converter, downloads, files, youtube, ntfs
    var id: String { rawValue }

    /// Yangi bo'limlar — sozlamalarda «YANGI» belgisi bilan
    static let fresh: Set<Module> = [.menuBar, .monitor, .shelf, .calendar, .displays, .files, .youtube]

    var defaultOn: Bool { ![.downloads, .menuBar, .monitor, .calendar, .displays].contains(self) }

    var isOn: Bool {
        UserDefaults.standard.object(forKey: "on.\(rawValue)") as? Bool ?? defaultOn
    }

    func set(_ v: Bool) { UserDefaults.standard.set(v, forKey: "on.\(rawValue)") }
}

extension NSImage {
    func pngData() -> Data? {
        guard let tiff = tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "#000000" }
        let r = Int((c.redComponent * 255).rounded()), g = Int((c.greenComponent * 255).rounded()),
            b = Int((c.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }
}

/// Faylni ochiq ilovada ko'rsatish uchun nom
func appName(bundleID: String?) -> String? {
    guard let id = bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
    return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
}

import SystemConfiguration

/// Mac nomi — tez (tarmoq so'rovisiz)
enum MacName {
    static let value: String = (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac"
}
