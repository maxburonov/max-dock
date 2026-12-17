import Foundation
import CTinyASR

// MARK: - tinyasr C API ustidan yupqa Swift qatlam
//
// Audio: mono Float32, 16 kHz, [-1, 1]. Obyektlar oqim-xavfsiz emas — hammasi VoiceEngine'ning bitta navbatida chaqiriladi.

struct ASRWord: Decodable {
    let text: String
    let start: Double
    let end: Double
    var join: Bool? = nil
}

enum ASREvent {
    case commit([ASRWord])
    case replace([ASRWord])
    case partial(open: [ASRWord], tail: [ASRWord])
    case language(String)
    case eou(at: Double, p: Double)

    /// JSON massivdan hodisalar
    static func parse(_ json: String?) -> [ASREvent] {
        guard let json, let data = json.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        var out: [ASREvent] = []
        for e in arr {
            guard let type = e["type"] as? String else { continue }
            func words(_ k: String) -> [ASRWord] {
                guard let ws = e[k] as? [[String: Any]], let d = try? JSONSerialization.data(withJSONObject: ws) else { return [] }
                return (try? JSONDecoder().decode([ASRWord].self, from: d)) ?? []
            }
            switch type {
            case "commit": out.append(.commit(words("words")))
            case "replace": out.append(.replace(words("words")))
            case "partial": out.append(.partial(open: words("open"), tail: words("tail")))
            case "language": if let l = e["lang"] as? String { out.append(.language(l)) }
            case "eou": out.append(.eou(at: (e["at"] as? Double) ?? 0, p: (e["p"] as? Double) ?? 0))
            default: break
            }
        }
        return out
    }
}

extension Array where Element == ASRWord {
    /// So'zlarni matnga: join=true bo'lsa oldiga bo'sh joy qo'yilmaydi
    func joined() -> String {
        var s = ""
        for w in self {
            if w.text == "\n" || w.text == "\n\n" { s += w.text; continue }
            if !s.isEmpty && w.join != true && !s.hasSuffix("\n") { s += " " }
            s += w.text
        }
        return s
    }
}

final class ASRModels {
    let ptr: OpaquePointer
    let langs: [String]
    let chunkMs: Int

    /// Fayllardan yuklaydi (.tzf va silero_vad.onnx — ochilgan, gzip emas)
    init(asr: URL, vad: URL, threads: Int) throws {
        let a = try Data(contentsOf: asr), v = try Data(contentsOf: vad)
        var err = [CChar](repeating: 0, count: 512)
        let p: OpaquePointer? = a.withUnsafeBytes { ab in
            v.withUnsafeBytes { vb in
                tinyasr_load(ab.bindMemory(to: UInt8.self).baseAddress, a.count,
                             vb.bindMemory(to: UInt8.self).baseAddress, v.count, &err, err.count)
            }
        }
        guard let p else { throw NSError(domain: "tinyasr", code: 1, userInfo: [NSLocalizedDescriptionKey: String(cString: err)]) }
        ptr = p
        var ls: [String] = []
        for i in 0..<tinyasr_lang_count(p) { if let c = tinyasr_lang(p, i) { ls.append(String(cString: c)) } }
        langs = ls
        chunkMs = Int(tinyasr_chunk_ms(p))
        tinyasr_set_threads(p, UInt32(max(1, threads)))
    }

    deinit { tinyasr_free(ptr) }

    static var version: UInt32 { tinyasr_version() }

    /// Apple Silicon: performance yadrolar soni
    static var perfCores: Int {
        var n: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.perflevel0.physicalcpu", &n, &size, nil, 0) == 0, n > 0 { return Int(n) }
        return max(1, ProcessInfo.processInfo.activeProcessorCount / 2)
    }
}

final class ASRSession {
    private let ptr: OpaquePointer
    private let models: ASRModels   // modellar sessiyadan uzoq yashasin

    init?(models: ASRModels, langs: String?, beam: UInt32 = 0) {
        self.models = models
        guard let p = tinyasr_session_new(models.ptr, langs, nil, nil, beam, 0) else { return nil }
        ptr = p
    }

    deinit { tinyasr_session_free(ptr) }

    func push(_ pcm: [Float]) -> [ASREvent] {
        guard !pcm.isEmpty else { return [] }
        let r = pcm.withUnsafeBufferPointer { tinyasr_session_push(ptr, $0.baseAddress, pcm.count) }
        return ASREvent.parse(r.map { String(cString: $0) })
    }

    func finish() -> [ASREvent] {
        ASREvent.parse(tinyasr_session_finish(ptr).map { String(cString: $0) })
    }

    var lang: String? { tinyasr_session_lang(ptr).map { String(cString: $0) } }
}
