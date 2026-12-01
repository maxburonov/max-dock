import AppKit
import ApplicationServices
import ScreenCaptureKit

// Xususiy, lekin barqaror API: AX oynasidan CGWindowID olish (AltTab va boshqalar ham ishlatadi)
@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

enum AX {
    static func attr<T>(_ el: AXUIElement, _ name: String) -> T? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success, let v else { return nil }
        return v as? T
    }

    static func element(_ el: AXUIElement, _ name: String) -> AXUIElement? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success, let v,
              CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    static func elements(_ el: AXUIElement, _ name: String) -> [AXUIElement] {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success, let arr = v as? [AnyObject] else { return [] }
        return arr.compactMap { o in
            CFGetTypeID(o) == AXUIElementGetTypeID() ? (o as! AXUIElement) : nil
        }
    }

    static func point(_ el: AXUIElement, _ name: String = kAXPositionAttribute) -> CGPoint? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success, let v,
              CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(v as! AXValue, .cgPoint, &p) ? p : nil
    }

    static func size(_ el: AXUIElement, _ name: String = kAXSizeAttribute) -> CGSize? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success, let v,
              CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(v as! AXValue, .cgSize, &s) ? s : nil
    }

    static func frame(_ el: AXUIElement) -> CGRect? {
        guard let p = point(el), let s = size(el) else { return nil }
        return CGRect(origin: p, size: s)
    }

    @discardableResult
    static func setFrame(_ el: AXUIElement, _ r: CGRect) -> Bool {
        var p = r.origin, s = r.size
        guard let pv = AXValueCreate(.cgPoint, &p), let sv = AXValueCreate(.cgSize, &s) else { return false }
        // O'lcham → joy → o'lcham: ekran chetida o'lcham cheklanib qolmasligi uchun
        AXUIElementSetAttributeValue(el, kAXSizeAttribute as CFString, sv)
        let a = AXUIElementSetAttributeValue(el, kAXPositionAttribute as CFString, pv)
        let b = AXUIElementSetAttributeValue(el, kAXSizeAttribute as CFString, sv)
        return a == .success || b == .success
    }

    static func windowID(_ el: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow(el, &id) == .success && id != 0 ? id : nil
    }

    static func focusedWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let a = AXUIElementCreateApplication(app.processIdentifier)
        return element(a, kAXFocusedWindowAttribute) ?? element(a, kAXMainWindowAttribute)
    }

    static let systemWide = AXUIElementCreateSystemWide()

    /// Ekrandagi nuqtadagi (yuqori-chap koordinata) element
    static func element(at p: CGPoint) -> AXUIElement? {
        var el: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(p.x), Float(p.y), &el) == .success else { return nil }
        return el
    }

    /// Nuqtadagi oyna (element o'zi yoki uning oynasi)
    static func window(at p: CGPoint) -> AXUIElement? {
        guard let el = element(at: p) else { return nil }
        if let role: String = attr(el, kAXRoleAttribute), role == kAXWindowRole { return el }
        return element(el, kAXWindowAttribute)
    }

    static func windows(pid: pid_t) -> [AXUIElement] {
        elements(AXUIElementCreateApplication(pid), kAXWindowsAttribute)
    }
}

// MARK: - Oynalar ro'yxati

struct WinInfo: Identifiable, Equatable {
    let id: CGWindowID
    let pid: pid_t
    let appName: String
    let title: String
    let frame: CGRect          // AX koordinatalarida (yuqori-chap)
    let minimized: Bool
    var bundleURL: URL?

    static func == (a: WinInfo, b: WinInfo) -> Bool { a.id == b.id && a.title == b.title && a.minimized == b.minimized }
}

@MainActor
enum WindowList {
    /// Oldindan orqaga tartibda. pid berilsa — faqat shu ilova.
    static func current(pid: pid_t? = nil, includeMinimized: Bool = true) -> [WinInfo] {
        let me = ProcessInfo.processInfo.processIdentifier
        let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let raw = (CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]]) ?? []
        let apps = Dictionary(NSWorkspace.shared.runningApplications.map { ($0.processIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [WinInfo] = []
        var seen = Set<CGWindowID>()
        for w in raw {
            guard let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                  let wid = w[kCGWindowNumber as String] as? CGWindowID,
                  let owner = w[kCGWindowOwnerPID as String] as? pid_t, owner != me,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: b as CFDictionary),
                  rect.width > 90, rect.height > 60 else { continue }
            if let pid, owner != pid { continue }
            if let alpha = w[kCGWindowAlpha as String] as? Double, alpha < 0.05 { continue }
            guard let app = apps[owner], app.activationPolicy == .regular else { continue }
            let title = (w[kCGWindowName as String] as? String) ?? ""
            seen.insert(wid)
            out.append(WinInfo(id: wid, pid: owner, appName: app.localizedName ?? "", title: title, frame: rect,
                               minimized: false, bundleURL: app.bundleURL))
        }
        // Yig'ilgan (minimize) oynalar — AX orqali
        if includeMinimized && Perms.accessibility {
            let targets = pid.map { p in apps[p].map { [$0] } ?? [] }
                ?? NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != me }
            for app in targets {
                for el in AX.windows(pid: app.processIdentifier) {
                    guard let mini: Bool = AX.attr(el, kAXMinimizedAttribute), mini,
                          let wid = AX.windowID(el), !seen.contains(wid) else { continue }
                    let title: String = AX.attr(el, kAXTitleAttribute) ?? ""
                    out.append(WinInfo(id: wid, pid: app.processIdentifier, appName: app.localizedName ?? "", title: title,
                                       frame: AX.frame(el) ?? .zero, minimized: true, bundleURL: app.bundleURL))
                }
            }
        }
        return out
    }

    static func axElement(for w: WinInfo) -> AXUIElement? {
        AX.windows(pid: w.pid).first { AX.windowID($0) == w.id }
    }

    /// Oynani oldinga chiqaradi (yig'ilgan bo'lsa — ochadi)
    static func focus(_ w: WinInfo) {
        if let el = axElement(for: w) {
            if let mini: Bool = AX.attr(el, kAXMinimizedAttribute), mini {
                AXUIElementSetAttributeValue(el, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            AXUIElementSetAttributeValue(el, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(el, kAXRaiseAction as CFString)
        }
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(w.pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        NSRunningApplication(processIdentifier: w.pid)?.activate(options: [.activateIgnoringOtherApps])
    }

    static func close(_ w: WinInfo) {
        guard let el = axElement(for: w), let btn = AX.element(el, kAXCloseButtonAttribute) else { return }
        AXUIElementPerformAction(btn, kAXPressAction as CFString)
    }

    static func minimize(_ w: WinInfo) {
        guard let el = axElement(for: w) else { return }
        AXUIElementSetAttributeValue(el, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }
}

// MARK: - Oyna rasmlari (ScreenCaptureKit, macOS 14+)

@MainActor
final class Thumbnails: ObservableObject {
    static let shared = Thumbnails()
    @Published private(set) var images: [CGWindowID: NSImage] = [:]
    private var stamps: [CGWindowID: Date] = [:]
    private var inFlight = Set<CGWindowID>()

    func image(_ id: CGWindowID) -> NSImage? { images[id] }

    /// Berilgan oynalar uchun rasmlarni yangilaydi (2 s dan eski bo'lsa)
    func load(_ wins: [WinInfo], maxSide: CGFloat = 480) {
        guard Perms.screen else { return }
        let need = wins.filter { !$0.minimized && !inFlight.contains($0.id) &&
            Date().timeIntervalSince(stamps[$0.id] ?? .distantPast) > 2 }.map(\.id)
        guard !need.isEmpty else { return }
        need.forEach { inFlight.insert($0) }
        if #available(macOS 14.0, *) {
            Task {
                let shots = await Thumbnails.capture(ids: need, maxSide: maxSide)
                for (id, img) in shots {
                    self.images[id] = img
                    self.stamps[id] = Date()
                }
                need.forEach { self.inFlight.remove($0) }
                if self.images.count > 120 { self.trim() }
            }
        } else {
            need.forEach { inFlight.remove($0) }
        }
    }

    private func trim() {
        let keep = Set(stamps.sorted { $0.value > $1.value }.prefix(60).map(\.key))
        images = images.filter { keep.contains($0.key) }
        stamps = stamps.filter { keep.contains($0.key) }
    }

    @available(macOS 14.0, *)
    nonisolated static func capture(ids: [CGWindowID], maxSide: CGFloat) async -> [(CGWindowID, NSImage)] {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return [] }
        let byID = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [(CGWindowID, NSImage)] = []
        await withTaskGroup(of: (CGWindowID, NSImage)?.self) { group in
            for id in ids {
                guard let w = byID[id] else { continue }
                group.addTask {
                    let filter = SCContentFilter(desktopIndependentWindow: w)
                    let cfg = SCStreamConfiguration()
                    let f = w.frame
                    let scale = min(1, maxSide / max(f.width, f.height)) * 2
                    cfg.width = max(2, Int(f.width * scale))
                    cfg.height = max(2, Int(f.height * scale))
                    cfg.showsCursor = false
                    guard let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg) else { return nil }
                    return (id, NSImage(cgImage: cg, size: NSSize(width: f.width * scale / 2, height: f.height * scale / 2)))
                }
            }
            for await r in group { if let r { out.append(r) } }
        }
        return out
    }
}
