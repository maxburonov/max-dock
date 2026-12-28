import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Foydalanuvchi yan panelga qo'shgan papkalar (Yuklanmalar, Musiqa yonida turadi)
@MainActor
final class SidebarFolders: ObservableObject {
    static let shared = SidebarFolders()
    @Published private(set) var list: [URL] = []
    private let key = "finder.sidebarFolders"

    init() {
        list = (UserDefaults.standard.stringArray(forKey: key) ?? []).map { URL(fileURLWithPath: $0) }
    }

    private func save() { UserDefaults.standard.set(list.map(\.path), forKey: key) }

    func contains(_ u: URL) -> Bool { list.contains { $0.standardizedFileURL.path == u.standardizedFileURL.path } }

    /// Yan panelda allaqachon turadigan standart papkalar
    private var builtIn: Set<String> {
        let fm = FileManager.default
        var s: Set<String> = [NSHomeDirectory(), "/Applications"]
        for d in [FileManager.SearchPathDirectory.desktopDirectory, .documentDirectory, .downloadsDirectory, .musicDirectory, .moviesDirectory, .picturesDirectory] {
            if let u = fm.urls(for: d, in: .userDomainMask).first { s.insert(u.standardizedFileURL.path) }
        }
        return s
    }

    @discardableResult
    func add(_ u: URL) -> Bool {
        let u = u.standardizedFileURL
        var d: ObjCBool = false
        guard FileManager.default.fileExists(atPath: u.path, isDirectory: &d), d.boolValue, !contains(u), !builtIn.contains(u.path) else { return false }
        list.append(u)
        save()
        return true
    }

    func remove(_ u: URL) {
        list.removeAll { $0.standardizedFileURL.path == u.standardizedFileURL.path }
        save()
    }

    func toggle(_ u: URL) {
        if contains(u) { remove(u) } else { add(u) }
    }

    /// Papka tanlash oynasi
    func choose() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = true
        p.prompt = T("Qöşiş", "Add", "Добавить")
        p.message = T("Yan panelga qöşiladigan papkalar", "Folders to add to the sidebar", "Папки для боковой панели")
        p.begin { r in
            guard r == .OK else { return }
            Task { @MainActor in for u in p.urls { SidebarFolders.shared.add(u) } }
        }
    }

    /// Papkani yan panelga tortib tashlash
    func drop(_ providers: [NSItemProvider]) -> Bool {
        var any = false
        for p in providers where p.canLoadObject(ofClass: URL.self) {
            any = true
            _ = p.loadObject(ofClass: URL.self) { u, _ in
                guard let u else { return }
                Task { @MainActor in SidebarFolders.shared.add(u) }
            }
        }
        return any
    }
}
