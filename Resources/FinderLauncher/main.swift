import AppKit

// Max Finder — Dock'ga qo'yiladigan kichik yorliq. Max Dock'ga "Max Finder'ni och" buyrug'ini
// yuboradi va yopiladi. Papka yoki fayl shu belgiga tashlansa — Max Finder'da ochiladi.
final class LauncherDelegate: NSObject, NSApplicationDelegate {
    var forwarded = false

    func applicationDidFinishLaunching(_ n: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            if let s = self, !s.forwarded { s.forward([]) }
        }
    }

    func application(_ app: NSApplication, open urls: [URL]) { forward(urls) }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        forward([])
        return false
    }

    func forward(_ urls: [URL]) {
        forwarded = true
        var c = URLComponents()
        c.scheme = "maxdock"
        c.host = "finder"
        if let u = urls.first { c.queryItems = [URLQueryItem(name: "path", value: u.path)] }
        guard let url = c.url, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "uz.max.dock") else {
            NSApp.terminate(nil); return
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: cfg) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}

let application = NSApplication.shared
let delegate = LauncherDelegate()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
