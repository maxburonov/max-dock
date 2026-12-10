import SwiftUI
import AppKit
import QuickLookUI

@MainActor
final class FinderWindowDelegate: NSObject, NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        FinderState.shared.saveTabs()
        if let p = QLPreviewPanel.shared(), p.isVisible { p.orderOut(nil) }
        FinderState.shared.palette = false
        // Boshqa oynalar ochiq bo'lmasa — Dock'dan yana yashirinadi
        Task { @MainActor in
            NSApp.setActivationPolicy(.accessory)
        }
    }
}

@MainActor
enum FinderWindow {
    private static var window: NSWindow?
    private static var monitor: Any?
    private static let delegate = FinderWindowDelegate()

    static var isOpen: Bool { window?.isVisible == true }

    /// Oynani ochish; `path` papka bo'lsa — shu papkaga, fayl bo'lsa — uni belgilab o'tadi
    static func show(path: URL? = nil) {
        let st = FinderState.shared
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 800),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.isMovableByWindowBackground = true
            w.minSize = NSSize(width: 900, height: 540)
            w.title = "Max Finder"
            w.delegate = delegate
            w.contentView = NSHostingView(rootView: FinderRoot().langDirection())
            if !w.setFrameUsingName("MaxFinderWindow") { w.center() }
            w.setFrameAutosaveName("MaxFinderWindow")
            window = w
            st.window = w
            installMonitor()
        }
        if FilesPrefs.dockWhileOpen, NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if let p = path {
            var isD: ObjCBool = false
            if FileManager.default.fileExists(atPath: p.path, isDirectory: &isD) {
                if isD.boolValue && p.pathExtension != "app" { st.pane.go(.folder(p)) } else { st.reveal(p) }
            }
        }
        window?.makeKeyAndOrderFront(nil)
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            window?.makeKeyAndOrderFront(nil)
            TableRegistry.focus(st.pane)
        }
    }

    static func toggle() {
        if let w = window, w.isVisible, w.isKeyWindow { w.close() } else { show() }
    }

    static func reveal(_ url: URL) { show(path: url) }

    private static func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { e in
            FinderState.shared.handleKey(e) ? nil : e
        }
    }
}
