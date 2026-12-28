import SwiftUI
import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Tez konvertor

enum ConvFormat: String, CaseIterable, Identifiable {
    case mp3, wav24, flac, m4a, mp4, jpg, jpg3000, png, webp
    var id: String { rawValue }

    var title: String {
        switch self {
        case .mp3: return "MP3 320"
        case .wav24: return "WAV 24-bit"
        case .flac: return "FLAC"
        case .m4a: return "M4A (AAC)"
        case .mp4: return "MP4 (H.264)"
        case .jpg: return "JPG"
        case .jpg3000: return "JPG 3000×3000"
        case .png: return "PNG"
        case .webp: return "WebP"
        }
    }

    var ext: String {
        switch self {
        case .mp3: return "mp3"
        case .wav24: return "wav"
        case .flac: return "flac"
        case .m4a: return "m4a"
        case .mp4: return "mp4"
        case .jpg: return "jpg"
        case .jpg3000: return "jpg"
        case .png: return "png"
        case .webp: return "webp"
        }
    }

    var isImage: Bool { [.jpg, .jpg3000, .png, .webp].contains(self) }
    var isAudio: Bool { [.mp3, .wav24, .flac, .m4a].contains(self) }
}

struct ConvJob: Identifiable {
    enum State: Equatable { case waiting, running(Double), done(Int64), failed(String) }
    let id = UUID()
    let src: URL
    let format: ConvFormat
    var state: State = .waiting
    var output: URL?
}

enum ConvError: LocalizedError {
    case needFFmpeg, unsupported, failed(String)
    var errorDescription: String? {
        switch self {
        case .needFFmpeg: return T("Buning uçun ffmpeg kerak: Terminalʼda «brew install ffmpeg»",
                                   "This needs ffmpeg: run “brew install ffmpeg”", "Нужен ffmpeg: «brew install ffmpeg»")
        case .unsupported: return T("Bu fayl turini ögirib bölmaydi", "Can't convert this file type", "Этот тип файла не поддерживается")
        case .failed(let s): return s
        }
    }
}

@MainActor
final class ConverterModel: ObservableObject {
    static let shared = ConverterModel()
    @Published var jobs: [ConvJob] = []
    @Published var format: ConvFormat = ConvFormat(rawValue: UserDefaults.standard.string(forKey: "conv.format") ?? "") ?? .mp3 {
        didSet { UserDefaults.standard.set(format.rawValue, forKey: "conv.format") }
    }
    @Published var running = false
    @Published var pending: [URL] = []

    nonisolated static let ffmpeg: String? = {
        let candidates = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg",
                          "/Applications/Max Downloader.app/Contents/Resources/ffmpeg",
                          "/Applications/Max Downloader.app/Contents/MacOS/ffmpeg"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }()

    func add(_ urls: [URL]) {
        let files = urls.filter { u in
            var d: ObjCBool = false
            return FileManager.default.fileExists(atPath: u.path, isDirectory: &d) && !d.boolValue
        }
        pending.append(contentsOf: files.filter { !pending.contains($0) })
        // Rasm tashlansa — rasm formatiga, video/audio — MP3'ga avtomatik o'tamiz
        if let f = files.first {
            let t = UTType(filenameExtension: f.pathExtension.lowercased())
            if t?.conforms(to: .image) == true, !format.isImage { format = .jpg3000 }
            if (t?.conforms(to: .audiovisualContent) == true) && format.isImage { format = .mp3 }
        }
    }

    func start() {
        guard !pending.isEmpty, !running else { return }
        let newJobs = pending.map { ConvJob(src: $0, format: format) }
        pending = []
        jobs.insert(contentsOf: newJobs, at: 0)
        running = true
        Task {
            for j in newJobs { await run(j.id) }
            running = false
            let ids = Set(newJobs.map(\.id))
            let ok = jobs.filter { j in
                guard ids.contains(j.id) else { return false }
                if case .done = j.state { return true }
                return false
            }
            if !ok.isEmpty {
                Toast.show(T("Tayyor: \(ok.count) ta fayl", ok.count == 1 ? "Done: 1 file" : "Done: \(ok.count) files", "Готово: \(ok.count)"),
                           ok.first?.output?.lastPathComponent, icon: "checkmark", color: Theme.brown,
                           actions: [ToastAction(title: T("Körsatiş", "Show", "Показать")) {
                               RevealInFinder.show(ok.compactMap(\.output))
                           }])
            }
        }
    }

    private func update(_ id: UUID, _ s: ConvJob.State, output: URL? = nil) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[i].state = s
        if let output { jobs[i].output = output }
    }

    private func run(_ id: UUID) async {
        guard let job = jobs.first(where: { $0.id == id }) else { return }
        let src = job.src, fmt = job.format
        var dst = src.deletingPathExtension().appendingPathExtension(fmt.ext)
        if dst.path == src.path || FileManager.default.fileExists(atPath: dst.path) { dst = Paths.unique(dst) }
        update(id, .running(0), output: dst)
        let progress: @Sendable (Double) -> Void = { p in Task { @MainActor in ConverterModel.shared.progress(id, p) } }
        do {
            try await Convert.run(src: src, dst: dst, format: fmt, progress: progress)
            let size = Int64((try? dst.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            update(id, .done(size))
        } catch {
            try? FileManager.default.removeItem(at: dst)
            update(id, .failed(error.localizedDescription))
        }
    }

    private func progress(_ id: UUID, _ p: Double) {
        guard let i = jobs.firstIndex(where: { $0.id == id }), case .running = jobs[i].state else { return }
        jobs[i].state = .running(min(1, max(0, p)))
    }

    func clearFinished() {
        // Faqat tugaganlar: navbatda turgan ishlar ro'yxatdan yo'qolib, ko'rinmasdan bajarilib qolmasin
        jobs.removeAll {
            switch $0.state {
            case .running, .waiting: return false
            default: return true
            }
        }
    }
}

enum Convert {
    static func run(src: URL, dst: URL, format: ConvFormat, progress: @escaping @Sendable (Double) -> Void) async throws {
        let ff = ConverterModel.ffmpeg
        if format.isImage {
            if format == .webp {
                guard let ff else { throw ConvError.needFFmpeg }
                try await ffmpeg(ff, ["-i", src.path, "-quality", "90", dst.path], duration: 0, progress: progress)
            } else {
                try image(src: src, dst: dst, format: format)
            }
            progress(1)
            return
        }
        // Audio / video
        if let ff {
            let dur = await duration(src)
            var args = ["-i", src.path]
            switch format {
            case .mp3: args += ["-vn", "-c:a", "libmp3lame", "-b:a", "320k", "-map_metadata", "0", "-id3v2_version", "3"]
            case .wav24: args += ["-vn", "-c:a", "pcm_s24le"]
            case .flac: args += ["-vn", "-c:a", "flac"]
            case .m4a: args += ["-vn", "-c:a", "aac", "-b:a", "256k"]
            // H.264 + yuv420p toq o'lchamni qabul qilmaydi — juft songa yaxlitlaymiz
            case .mp4: args += ["-vf", "scale=trunc(iw/2)*2:trunc(ih/2)*2", "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "320k",
                                "-movflags", "+faststart"]
            default: throw ConvError.unsupported
            }
            try await ffmpeg(ff, args + [dst.path], duration: dur, progress: progress)
            return
        }
        // ffmpeg yo'q — macOS'ning o'z vositalari
        switch format {
        case .wav24, .m4a, .flac: try await audioNative(src: src, dst: dst, format: format, progress: progress)
        case .mp4: try await videoNative(src: src, dst: dst, progress: progress)
        default: throw ConvError.needFFmpeg
        }
    }

    static func duration(_ u: URL) async -> Double {
        let a = AVURLAsset(url: u)
        if #available(macOS 13.0, *) {
            if let d = try? await a.load(.duration) { return d.seconds.isFinite ? d.seconds : 0 }
        }
        return 0
    }

    static func ffmpeg(_ path: String, _ args: [String], duration: Double, progress: @escaping @Sendable (Double) -> Void) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = ["-hide_banner", "-nostdin", "-y", "-progress", "pipe:1", "-nostats"] + args
            let out = Pipe(), err = Pipe()
            p.standardOutput = out
            p.standardError = err
            let errBuf = LockedData()
            out.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                if d.isEmpty { h.readabilityHandler = nil; return }
                guard duration > 0, let s = String(data: d, encoding: .utf8) else { return }
                for line in s.split(separator: "\n") where line.hasPrefix("out_time_us=") || line.hasPrefix("out_time_ms=") {
                    if let us = Double(line.split(separator: "=").last ?? "") { progress(us / 1_000_000 / duration) }
                }
            }
            err.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                if d.isEmpty { h.readabilityHandler = nil; return }
                errBuf.append(d)
            }
            p.terminationHandler = { proc in
                out.fileHandleForReading.readabilityHandler = nil
                err.fileHandleForReading.readabilityHandler = nil
                // Xato matnining oxirgi qismi hali o'qilmagan bo'lishi mumkin
                if proc.terminationStatus != 0, let rest = try? err.fileHandleForReading.readToEnd() { errBuf.append(rest) }
                if proc.terminationStatus == 0 {
                    c.resume()
                } else {
                    let msg = String(data: errBuf.data, encoding: .utf8)?
                        .split(separator: "\n").suffix(2).joined(separator: " ") ?? "ffmpeg"
                    c.resume(throwing: ConvError.failed(String(msg.prefix(200))))
                }
            }
            do { try p.run() } catch { c.resume(throwing: error) }
        }
    }

    static func image(src: URL, dst: URL, format: ConvFormat) throws {
        guard let source = CGImageSourceCreateWithURL(src as CFURL, nil) else { throw ConvError.unsupported }
        // EXIF burilishini hisobga olamiz (iPhone rasmlari yonboshlab chiqmasin)
        let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let maxPx = max(p?[kCGImagePropertyPixelWidth] as? Int ?? 0, p?[kCGImagePropertyPixelHeight] as? Int ?? 0)
        var opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        // O'lcham noma'lum bo'lsa cheklov qo'ymaymiz (aks holda 1×1 pikselli rasm chiqardi)
        if maxPx > 0 { opts[kCGImageSourceThumbnailMaxPixelSize] = maxPx }
        guard var img = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) else { throw ConvError.unsupported }
        var type = UTType.png
        var props: [CFString: Any] = [:]
        if format == .jpg3000 {
            img = try squareCrop(img, side: 3000)
        }
        if format == .jpg3000 || format == .jpg {
            type = .jpeg
            props[kCGImageDestinationLossyCompressionQuality] = 0.92
        }
        guard let dest = CGImageDestinationCreateWithURL(dst as CFURL, type.identifier as CFString, 1, nil) else { throw ConvError.unsupported }
        CGImageDestinationAddImage(dest, img, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ConvError.failed(T("Saqlab bölmadi", "Couldn't save", "Не удалось сохранить")) }
    }

    /// Markazdan kvadrat qirqib, side×side ga o'lchaydi (muqova uchun)
    static func squareCrop(_ img: CGImage, side: Int) throws -> CGImage {
        let w = img.width, h = img.height, m = min(w, h)
        let crop = CGRect(x: (w - m) / 2, y: (h - m) / 2, width: m, height: m)
        guard let cut = img.cropping(to: crop),
              let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw ConvError.unsupported }
        ctx.interpolationQuality = .high
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        ctx.draw(cut, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let out = ctx.makeImage() else { throw ConvError.unsupported }
        return out
    }

    static func audioNative(src: URL, dst: URL, format: ConvFormat, progress: @escaping @Sendable (Double) -> Void) async throws {
        try await Task.detached(priority: .userInitiated) {
            let input: AVAudioFile
            do { input = try AVAudioFile(forReading: src) } catch {
                // Video ichidagi ovoz — avval m4a'ga ajratamiz
                throw ConvError.needFFmpeg
            }
            let pf = input.processingFormat
            var settings: [String: Any] = [AVSampleRateKey: pf.sampleRate, AVNumberOfChannelsKey: pf.channelCount]
            switch format {
            case .wav24:
                settings[AVFormatIDKey] = kAudioFormatLinearPCM
                settings[AVLinearPCMBitDepthKey] = 24
                settings[AVLinearPCMIsFloatKey] = false
                settings[AVLinearPCMIsBigEndianKey] = false
            case .m4a:
                settings[AVFormatIDKey] = kAudioFormatMPEG4AAC
                settings[AVEncoderBitRateKey] = 256_000
            case .flac:
                settings[AVFormatIDKey] = kAudioFormatFLAC
                settings[AVLinearPCMBitDepthKey] = 24
            default: throw ConvError.unsupported
            }
            let out: AVAudioFile
            do {
                out = try AVAudioFile(forWriting: dst, settings: settings, commonFormat: pf.commonFormat, interleaved: pf.isInterleaved)
            } catch {
                if format == .flac { throw ConvError.needFFmpeg }
                throw error
            }
            guard let buf = AVAudioPCMBuffer(pcmFormat: pf, frameCapacity: 32768) else { throw ConvError.unsupported }
            let total = Double(max(1, input.length))
            while input.framePosition < input.length {
                try input.read(into: buf)
                if buf.frameLength == 0 { break }
                try out.write(from: buf)
                progress(Double(input.framePosition) / total)
            }
        }.value
    }

    static func videoNative(src: URL, dst: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: src)
        guard let s = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { throw ConvError.unsupported }
        guard s.supportedFileTypes.contains(.mp4) else { throw ConvError.needFFmpeg }
        s.outputURL = dst
        s.outputFileType = .mp4
        s.shouldOptimizeForNetworkUse = true
        let box = SessionBox(s)
        let timer = Task.detached {
            while !Task.isCancelled {
                progress(Double(box.session.progress))
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        defer { timer.cancel() }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            box.session.exportAsynchronously {
                if box.session.status == .completed { c.resume() }
                else { c.resume(throwing: box.session.error ?? ConvError.unsupported) }
            }
        }
    }
}

final class SessionBox: @unchecked Sendable {
    let session: AVAssetExportSession
    init(_ s: AVAssetExportSession) { session = s }
}

final class LockedData: @unchecked Sendable {
    private var d = Data()
    private let lock = NSLock()
    func append(_ x: Data) { lock.lock(); d.append(x); if d.count > 64_000 { d = d.suffix(32_000) }; lock.unlock() }
    var data: Data { lock.lock(); defer { lock.unlock() }; return d }
}

// MARK: - Oyna

@MainActor
enum ConverterWindow {
    private static var window: NSWindow?

    static func show(files: [URL]) {
        let m = ConverterModel.shared
        if !files.isEmpty { m.add(files) }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 560),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .darkAqua)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.contentView = NSHostingView(rootView: ConverterView(model: m).environment(\.colorScheme, .dark))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct ConverterView: View {
    @ObservedObject var model: ConverterModel
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                ModuleBadge(module: .converter, size: 28)
                Text(T("Tez konvertor", "Quick converter", "Быстрый конвертер")).font(.system(size: 17, weight: .bold))
                Spacer()
                if let k = HK.convert.key?.display { Kbd(text: k) }
            }
            .padding(.top, 14)

            VStack(spacing: 8) {
                Badge(icon: "square.and.arrow.down", color: Theme.brown, size: 40)
                if model.pending.isEmpty {
                    Text(T("Fayllarni şu yerga taşlang", "Drop files here", "Перетащите файлы сюда")).font(.system(size: 14, weight: .semibold))
                    Text(T("yoki Finderʼda öng tugma → Xizmatlar → Max Dock — Convert",
                           "or right-click in Finder → Services → Max Dock — Convert",
                           "или в Finder: правый клик → Службы → Max Dock — Convert"))
                        .font(.system(size: 11.5)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                } else {
                    Text(T("\(model.pending.count) ta fayl tanlandi", model.pending.count == 1 ? "1 file selected" : "\(model.pending.count) files selected", "Выбрано файлов: \(model.pending.count)"))
                        .font(.system(size: 14, weight: .semibold))
                    Text(model.pending.prefix(3).map(\.lastPathComponent).joined(separator: ", "))
                        .font(.system(size: 11.5)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Button(T("Fayl tanlaş…", "Choose files…", "Выбрать файлы…")) { choose() }.buttonStyle(GhostButtonStyle())
            }
            .frame(maxWidth: .infinity).frame(height: 150)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(targeted ? 0.14 : 0.06)))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(targeted ? 0.6 : 0.25), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])))
            .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
                for p in providers {
                    _ = p.loadObject(ofClass: URL.self) { u, _ in
                        if let u { Task { @MainActor in ConverterModel.shared.add([u]) } }
                    }
                }
                return true
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(T("QAYSI FORMATGA", "CONVERT TO", "В КАКОЙ ФОРМАТ")).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.muted)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(ConvFormat.allCases) { f in
                        Button { model.format = f } label: {
                            Chip(title: f.title, on: model.format == f, fill: true).contentShape(Capsule())
                        }.buttonStyle(.plain)
                    }
                }
                if ConverterModel.ffmpeg == nil {
                    Text(T("ℹ︎ MP3 va WebP uçun ffmpeg kerak (brew install ffmpeg). WAV, M4A, MP4, JPG, PNG — ffmpegʼsiz işlaydi.",
                           "ℹ︎ MP3 and WebP need ffmpeg (brew install ffmpeg). WAV, M4A, MP4, JPG, PNG work without it.",
                           "ℹ︎ Для MP3 и WebP нужен ffmpeg (brew install ffmpeg). WAV, M4A, MP4, JPG, PNG — без него."))
                        .font(.system(size: 11)).foregroundStyle(Theme.muted)
                }
            }

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(model.jobs) { j in JobRow(job: j) }
                }
            }.frame(maxHeight: .infinity)

            HStack {
                Text(T("Saqlaş: asl fayl yonida", "Saved next to the original", "Сохраняется рядом с оригиналом"))
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                if !model.jobs.isEmpty {
                    Button(T("Tozalaş", "Clear", "Очистить")) { model.clearFinished() }.buttonStyle(GhostButtonStyle())
                }
                Spacer()
                Button(T("Ögiriş", "Convert", "Конвертировать")) { model.start() }
                    .buttonStyle(AccentButtonStyle())
                    .disabled(model.pending.isEmpty || model.running)
            }
            .padding(.bottom, 16)
        }
        .padding(.horizontal, 22)
        .frame(width: 600, height: 560)
        .background(
            ZStack {
                LinearGradient(colors: [Color(hex: 0x1A1C22), Color(hex: 0x131418)], startPoint: .top, endPoint: .bottom)
            }.ignoresSafeArea()
        )
    }

    func choose() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = false
        guard p.runModal() == .OK else { return }
        model.add(p.urls)
    }
}

struct JobRow: View {
    let job: ConvJob

    var body: some View {
        HStack(spacing: 12) {
            Text(job.src.pathExtension.uppercased()).font(.system(size: 9, weight: .heavy)).foregroundStyle(Theme.onAccent)
                .frame(width: 30, height: 34).background(RoundedRectangle(cornerRadius: 6).fill(color))
            VStack(alignment: .leading, spacing: 5) {
                Text("\(job.src.lastPathComponent) → .\(job.format.ext)").font(.system(size: 12.5)).lineLimit(1)
                switch job.state {
                case .running(let p): ProgressView(value: p).tint(Theme.brown)
                case .failed(let e): Text(e).font(.system(size: 11)).foregroundStyle(Theme.coral).lineLimit(2)
                default: EmptyView()
                }
            }
            Spacer()
            switch job.state {
            case .waiting: Text(T("navbatda", "queued", "в очереди")).font(.system(size: 11)).foregroundStyle(Theme.muted)
            case .running(let p): Text("\(Int(p * 100))%").font(.system(size: 12)).foregroundStyle(Theme.muted)
            case .done(let s):
                Button {
                    if let o = job.output { RevealInFinder.show([o]) }
                } label: {
                    Text("✓ " + Fmt.size(s)).font(.system(size: 12))
                        .foregroundStyle(Theme.green)
                }.buttonStyle(.plain).help(T("Finderʼda körsatiş", "Show in Finder", "Показать в Finder"))
            case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.coral)
            }
        }
    }

    var color: Color {
        let e = job.src.pathExtension.lowercased()
        if ["wav", "aif", "aiff", "flac", "mp3", "m4a"].contains(e) { return Theme.coral }
        if ["mov", "mp4", "mkv", "avi", "webm"].contains(e) { return Theme.amber }
        return Theme.green
    }
}

/// Finder → Xizmatlar → "Max Dock — Konvertatsiya"
final class ServiceProvider: NSObject {
    @objc func convertFiles(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = (pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        Task { @MainActor in ConverterWindow.show(files: urls) }
    }
}
