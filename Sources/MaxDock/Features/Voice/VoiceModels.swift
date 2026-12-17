import Foundation
import SwiftUI

// MARK: - Model katalogi va yuklab olish

struct VoiceModelInfo: Identifiable, Hashable {
    let id: String        // fayl nomi: "uz", "en-ru-uk"
    let title: String
    let mb: Int

    var file: String { id + ".tzf" }
    var remote: URL { VoiceModels.base.appendingPathComponent(id + ".tzf.gz") }
}

@MainActor
final class VoiceModels: ObservableObject {
    static let shared = VoiceModels()

    /// tinyasr repo'sidagi modellar (commit'ga bog'langan — fayl formati o'zgarsa buzilmasin)
    nonisolated static let commit = "fcb04d3b46fde69a6f73461a75567f94d613f0f9"
    nonisolated static var base: URL { URL(string: "https://github.com/dkaraush/tinyasr/raw/\(commit)/models/")! }

    nonisolated static let catalog: [VoiceModelInfo] = [
        VoiceModelInfo(id: "uz", title: "Oʻzbek (lotin · aralaş · kirill)", mb: 33),
        VoiceModelInfo(id: "en-ru-uk", title: "English · Русский · Українська", mb: 32),
        VoiceModelInfo(id: "tr-az", title: "Türkçe · Azərbaycan", mb: 30),
        VoiceModelInfo(id: "kk-ky", title: "Қазақша · Кыргызча", mb: 36),
        VoiceModelInfo(id: "tg", title: "Тоҷикӣ", mb: 36),
        VoiceModelInfo(id: "en-es-it-pt", title: "English · Español · Italiano · Português", mb: 31),
        VoiceModelInfo(id: "fr-de", title: "Français · Deutsch", mb: 31),
        VoiceModelInfo(id: "ar", title: "العربية", mb: 30),
        VoiceModelInfo(id: "en-fa", title: "English · فارسی", mb: 29),
        VoiceModelInfo(id: "hi-mr-ur", title: "हिन्दी · मराठी · اردو", mb: 30),
        VoiceModelInfo(id: "zh", title: "中文", mb: 37),
        VoiceModelInfo(id: "ja", title: "日本語", mb: 37),
        VoiceModelInfo(id: "ko", title: "한국어", mb: 36),
        VoiceModelInfo(id: "pl-cs-sk", title: "Polski · Čeština · Slovenčina", mb: 30),
    ]

    nonisolated static var dir: URL {
        let u = Paths.support.appendingPathComponent("Voice", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    nonisolated static var vadURL: URL { dir.appendingPathComponent("silero_vad.onnx") }
    nonisolated static func url(_ m: VoiceModelInfo) -> URL { dir.appendingPathComponent(m.file) }

    @Published private(set) var downloaded: Set<String> = []
    @Published private(set) var progress: [String: Double] = [:]   // id → 0…1
    @Published var error: String?

    private init() { rescan() }

    func rescan() {
        var s = Set<String>()
        for m in VoiceModels.catalog where FileManager.default.fileExists(atPath: VoiceModels.url(m).path) { s.insert(m.id) }
        downloaded = s
    }

    var vadReady: Bool { FileManager.default.fileExists(atPath: VoiceModels.vadURL.path) }
    func isReady(_ id: String) -> Bool { downloaded.contains(id) && vadReady }
    func isDownloading(_ id: String) -> Bool { progress[id] != nil }

    /// Modelni (va kerak bo'lsa VAD'ni) yuklab, ochib qo'yadi
    func download(_ m: VoiceModelInfo) {
        guard progress[m.id] == nil else { return }
        progress[m.id] = 0
        error = nil
        Task {
            do {
                if !vadReady {
                    try await VoiceModels.fetchGz(VoiceModels.base.appendingPathComponent("silero_vad.onnx.gz"), to: VoiceModels.vadURL) { _ in }
                }
                try await VoiceModels.fetchGz(m.remote, to: VoiceModels.url(m)) { [weak self] p in
                    Task { @MainActor in self?.progress[m.id] = p }
                }
                progress[m.id] = nil
                rescan()
                Toast.show(T("Model yuklandi: \(m.title)", "Model ready: \(m.title)", "Модель загружена: \(m.title)"), nil,
                           icon: "waveform", color: Theme.coral, seconds: 2)
            } catch {
                progress[m.id] = nil
                self.error = error.localizedDescription
                Toast.show(T("Model yuklanmadi", "Model download failed", "Модель не загрузилась"), error.localizedDescription,
                           icon: "exclamationmark.triangle.fill", color: Theme.amber, seconds: 4)
            }
        }
    }

    func delete(_ m: VoiceModelInfo) {
        try? FileManager.default.removeItem(at: VoiceModels.url(m))
        rescan()
    }

    /// .gz ni yuklab, gunzip bilan ochadi
    nonisolated static func fetchGz(_ from: URL, to: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let (tmp, resp) = try await URLSession.download(from: from, progress: progress)
        guard (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true else {
            throw NSError(domain: "voice", code: 2, userInfo: [NSLocalizedDescriptionKey: "HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0)"])
        }
        let gz = to.appendingPathExtension("gz")
        try? FileManager.default.removeItem(at: gz)
        try FileManager.default.moveItem(at: tmp, to: gz)
        let r = Shell.run("/usr/bin/gunzip", ["-f", gz.path])
        guard r.status == 0, FileManager.default.fileExists(atPath: to.path) else {
            try? FileManager.default.removeItem(at: gz)
            throw NSError(domain: "voice", code: 3, userInfo: [NSLocalizedDescriptionKey: "gunzip: \(r.out)"])
        }
    }
}

// MARK: - URLSession yuklab olish, progress bilan

private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let progress: @Sendable (Double) -> Void
    var cont: CheckedContinuation<(URL, URLResponse), Error>?
    var moved: URL?
    init(progress: @escaping @Sendable (Double) -> Void) { self.progress = progress }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 { progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) }
    }
    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // Vaqtinchalik fayl delegatdan chiqishi bilan o'chadi — darhol ko'chiramiz
        let dst = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.moveItem(at: location, to: dst)
        moved = dst
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let e = error { cont?.resume(throwing: e) }
        else if let m = moved, let r = task.response { cont?.resume(returning: (m, r)) }
        else { cont?.resume(throwing: URLError(.unknown)) }
        cont = nil
        s.finishTasksAndInvalidate()
    }
}

extension URLSession {
    static func download(from url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> (URL, URLResponse) {
        let d = DownloadDelegate(progress: progress)
        let s = URLSession(configuration: .default, delegate: d, delegateQueue: nil)
        return try await withCheckedThrowingContinuation { c in
            d.cont = c
            s.downloadTask(with: url).resume()
        }
    }
}
