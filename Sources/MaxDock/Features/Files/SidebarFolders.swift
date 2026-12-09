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

    func contains(_ u: URL) -> Bool { list.contains { $0.standardizedFileURL == u.standardizedFileURL } }

    @discardableResult
    func add(_ u: URL) -> Bool {
        let u = u.standardizedFileURL
        var d: ObjCBool = false
        guard FileManager.default.fileExists(atPath: u.path, isDirectory: &d), d.boolValue, !contains(u) else { return false }
        list.append(u)
        save()
        return true
    }

    func remove(_ u: URL) {
        list.removeAll { $0.standardizedFileURL == u.standardizedFileURL }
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
        for p in providers where p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            any = true
            p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data, let u = URL(dataRepresentation: data, relativeTo: nil) else { return }
                Task { @MainActor in SidebarFolders.shared.add(u) }
            }
        }
        return any
    }
}
