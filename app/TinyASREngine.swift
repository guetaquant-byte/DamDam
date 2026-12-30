import Foundation

enum TinyModelKind: String, CaseIterable {
    case fa = "fa"
    case enFa = "en-fa"
    case lombalo = "lombalo"

    var displayName: String {
        switch self {
        case .fa: return "فارسی (fa — Zapformer)"
        case .enFa: return "فارسی + انگلیسی (en-fa — Zipformer)"
        case .lombalo: return "فارسی فاین‌تیون (persian-lombalo)"
        }
    }

    var badgeText: String {
        switch self {
        case .fa: return "فا"
        case .enFa: return "FA/EN"
        case .lombalo: return "LOMB"
        }
    }

    var filename: String {
        return "\(rawValue).tzf"
    }

    var downloadURL: URL? {
        switch self {
        case .fa:
            return URL(string: "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models/fa.tzf.gz")
        case .enFa:
            return URL(string: "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models/en-fa.tzf.gz")
        case .lombalo:
            return URL(string: "https://huggingface.co/lombalo/persian-lombalo/resolve/main/en-fa.tzf")
        }
    }

    var sizeLabel: String {
        switch self {
        case .fa: return "۳۸ MB"
        case .enFa: return "۳۳ MB"
        case .lombalo: return "۳۵ MB"
        }
    }

    var isGzippedDownload: Bool {
        switch self {
        case .fa, .enFa: return true
        case .lombalo: return false
        }
    }
}

enum EnFaLanguageMode: String, CaseIterable {
    case fa = "fa"
    case en = "en"
    case auto = "auto"

    var displayName: String {
        switch self {
        case .fa: return "فارسی"
        case .en: return "انگلیسی"
        case .auto: return "تشخیص خودکار (tinylid)"
        }
    }
}

struct TinyWord: Decodable {
    let text: String
    let start: Double?
    let end: Double?
    let join: Bool?
}

struct TinyEvent: Decodable {
    let type: String
    let words: [TinyWord]?
    let open: [TinyWord]?
    let tail: [TinyWord]?
    let at: Double?
    let p: Double?
}

final class TinyASREngine {
    static let modelsDir: URL? = {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return appSupport.appendingPathComponent("DamDam/models", isDirectory: true)
    }()

    private var modelsPtr: OpaquePointer?
    private let stateLock = NSLock()
    private var loadedFlag: Bool = false

    private var lidPtr: OpaquePointer?
    private var activeSession: OpaquePointer?
    private var activeSessionID: UInt64 = 0
    private var activeModelKind: TinyModelKind = .fa
    private var committedWords: [TinyWord] = []
    private var partialWords: [TinyWord] = []
    private var audioBufferForAuto: [Float] = []
    private var needsAutoDetect: Bool = false

    private let queue = DispatchQueue(label: "local.damdam.asr", qos: .userInteractive)
    private let decoder = JSONDecoder()
    var smartPersianEnabled: Bool = true

    var onPartial: ((UInt64, String) -> Void)?
    var onFinal: ((UInt64, String) -> Void)?
    var onError: ((UInt64, String) -> Void)?
    var onStatus: ((UInt64, String) -> Void)?

    var isLoaded: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return loadedFlag
    }

    deinit {
        if let s = activeSession { tinyasr_session_free(s) }
        if let m = modelsPtr { tinyasr_free(m) }
        if let l = lidPtr { tinylid_free(l) }
    }

    func modelExists(_ kind: TinyModelKind) -> Bool {
        guard let dir = Self.modelsDir else { return false }
        let raw = dir.appendingPathComponent(kind.filename)
        let gz = dir.appendingPathComponent(kind.filename + ".gz")
        let vad = dir.appendingPathComponent("silero_vad.onnx")
        let vadGz = dir.appendingPathComponent("silero_vad.onnx.gz")
        let hasModel = Self.isRegularFile(raw) || Self.isRegularFile(gz)
        let hasVad = Self.isRegularFile(vad) || Self.isRegularFile(vadGz)
        return hasModel && hasVad
    }

    private static func isRegularFile(_ url: URL) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return false
        }
        guard let type = attrs[.type] as? FileAttributeType else { return false }
        return type == .typeRegular
    }

    func loadModel(_ kind: TinyModelKind, completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self = self else { return }
            do {
                guard let dir = Self.modelsDir else {
                    throw NSError(domain: "DamDam", code: 10, userInfo: [NSLocalizedDescriptionKey: "مسیر مدل‌ها در دسترس نیست"])
                }
                let modelURL = dir.appendingPathComponent(kind.filename)
                try self.ensureUncompressed(modelURL)
                guard Self.isRegularFile(modelURL) else {
                    throw NSError(domain: "DamDam", code: 11, userInfo: [NSLocalizedDescriptionKey: "فایل مدل نامعتبر یا symlink است"])
                }

                let vadURL = dir.appendingPathComponent("silero_vad.onnx")
                try self.ensureUncompressed(vadURL)
                guard Self.isRegularFile(vadURL) else {
                    throw NSError(domain: "DamDam", code: 12, userInfo: [NSLocalizedDescriptionKey: "فایل silero_vad.onnx نامعتبر است"])
                }

                var errBuf = [CChar](repeating: 0, count: 512)
                let newModels = tinyasr_load_file(modelURL.path, vadURL.path, &errBuf, errBuf.count)
                guard let m = newModels else {
                    let msg = String(cString: errBuf)
                    throw NSError(domain: "DamDam", code: 1, userInfo: [NSLocalizedDescriptionKey: msg.isEmpty ? "خطا در بارگذاری مدل \(kind.filename)" : msg])
                }

                tinyhex_configure_gcd(m)

                // Optional tinypar paragraph formatting
                let paraURL = dir.appendingPathComponent("tinypar.tpar")
                if Self.isRegularFile(paraURL) {
                    var pErr = [CChar](repeating: 0, count: 256)
                    let ok = tinyasr_set_para_file(m, paraURL.path, &pErr, pErr.count)
                    if ok != 1 {
                        // Non-fatal: continue without paragraphing
                        _ = String(cString: pErr)
                    }
                }

                // Optional tinylid for auto language detection in en-fa (size-bounded regular file)
                if self.lidPtr == nil {
                    let lidURL = dir.appendingPathComponent("tinylid.bin")
                    if Self.isRegularFile(lidURL),
                       Self.isRegularFile(vadURL),
                       let lidSize = (try? FileManager.default.attributesOfItem(atPath: lidURL.path)[.size] as? UInt64),
                       let vadSize = (try? FileManager.default.attributesOfItem(atPath: vadURL.path)[.size] as? UInt64),
                       lidSize < 64 * 1024 * 1024, vadSize < 32 * 1024 * 1024,
                       let lidData = try? Data(contentsOf: lidURL),
                       let vadData = try? Data(contentsOf: vadURL) {
                        let loadedLid = lidData.withUnsafeBytes { rawBuf -> OpaquePointer? in
                            guard let base = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
                            return tinylid_load(base, lidData.count)
                        }
                        if let l = loadedLid {
                            let rc = vadData.withUnsafeBytes { vBuf in
                                guard let vBase = vBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return Int32(-1) }
                                return tinylid_set_vad(l, vBase, vadData.count)
                            }
                            if rc == 0 {
                                self.lidPtr = l
                            } else {
                                tinylid_free(l)
                            }
                        }
                    }
                }

                if let oldS = self.activeSession {
                    tinyasr_session_free(oldS)
                    self.activeSession = nil
                }
                if let oldM = self.modelsPtr {
                    tinyasr_free(oldM)
                }
                self.modelsPtr = m
                self.activeModelKind = kind
                self.stateLock.lock()
                self.loadedFlag = true
                self.stateLock.unlock()

                DispatchQueue.main.async {
                    completion(.success(()))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }

    private func ensureUncompressed(_ url: URL) throws {
        if Self.isRegularFile(url) { return }
        let gzURL = URL(fileURLWithPath: url.path + ".gz")
        guard Self.isRegularFile(gzURL) else {
            throw NSError(domain: "DamDam", code: 2, userInfo: [NSLocalizedDescriptionKey: "فایل مدل پیدا نشد: \(url.lastPathComponent)"])
        }
        // Safe non-shell gunzip with `--`, regular-file check, and timeout guard
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/gunzip")
        proc.arguments = ["-k", "--", gzURL.path]
        let sem = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in sem.signal() }
        try proc.run()
        if sem.wait(timeout: .now() + 20.0) == .timedOut {
            proc.terminate()
            throw NSError(domain: "DamDam", code: 4, userInfo: [NSLocalizedDescriptionKey: "زمان باز کردن فایل مدل به پایان رسید"])
        }
        guard proc.terminationStatus == 0, Self.isRegularFile(url) else {
            throw NSError(domain: "DamDam", code: 3, userInfo: [NSLocalizedDescriptionKey: "خطا در باز کردن فایل \(gzURL.lastPathComponent)"])
        }
    }

    func startSession(sessionID: UInt64, langMode: EnFaLanguageMode) {
        queue.async { [weak self] in
            guard let self = self, let m = self.modelsPtr else {
                DispatchQueue.main.async { self?.onError?(sessionID, "مدل هنوز بارگذاری نشده است") }
                return
            }
            if let old = self.activeSession {
                tinyasr_session_free(old)
                self.activeSession = nil
            }
            self.activeSessionID = sessionID
            self.committedWords.removeAll()
            self.partialWords.removeAll()
            self.audioBufferForAuto.removeAll(keepingCapacity: true)

            if self.activeModelKind == .enFa && langMode == .auto && self.lidPtr != nil {
                self.needsAutoDetect = true
                return
            }

            self.needsAutoDetect = false
            let chosenLang: String
            switch self.activeModelKind {
            case .fa, .lombalo: chosenLang = "fa"
            case .enFa: chosenLang = (langMode == .en) ? "en" : "fa"
            }
            self.createSession(models: m, sessionID: sessionID, lang: chosenLang)
        }
    }

    private func createSession(models m: OpaquePointer, sessionID: UInt64, lang: String) {
        var errBuf = [CChar](repeating: 0, count: 512)
        guard let s = tinyasr_session_new(m, lang, nil, 4, 0, &errBuf, errBuf.count) else {
            let msg = String(cString: errBuf)
            DispatchQueue.main.async { self.onError?(sessionID, msg.isEmpty ? "خطا در شروع جلسهٔ تشخیص" : msg) }
            return
        }
        self.activeSession = s
    }

    func pushAudio(sessionID: UInt64, samples: [Float]) {
        guard !samples.isEmpty else { return }
        queue.async { [weak self] in
            guard let self = self, self.activeSessionID == sessionID, let m = self.modelsPtr else { return }

            if self.needsAutoDetect {
                self.audioBufferForAuto.append(contentsOf: samples)
                if self.audioBufferForAuto.count >= 14400 {
                    var langBuf = [CChar](repeating: 0, count: 32)
                    var prob: Float = 0
                    let rc = self.audioBufferForAuto.withUnsafeBufferPointer { buf -> Int32 in
                        guard let l = self.lidPtr, let base = buf.baseAddress else { return 0 }
                        return tinylid_detect(l, base, buf.count, "fa,en", &langBuf, langBuf.count, &prob)
                    }
                    let rawLang = (rc == 1 && prob >= 0.45) ? String(cString: langBuf) : "fa"
                    let detected = (rawLang == "en") ? "en" : "fa"
                    self.needsAutoDetect = false
                    self.createSession(models: m, sessionID: sessionID, lang: detected)
                    let buffered = self.audioBufferForAuto
                    self.audioBufferForAuto.removeAll(keepingCapacity: false)
                    DispatchQueue.main.async {
                        self.onStatus?(sessionID, detected == "en" ? "EN" : "فا")
                    }
                    self.feedSession(sessionID: sessionID, samples: buffered)
                }
                return
            }

            self.feedSession(sessionID: sessionID, samples: samples)
        }
    }

    private func feedSession(sessionID: UInt64, samples: [Float]) {
        guard activeSessionID == sessionID, let s = activeSession else { return }
        let jsonPtr = samples.withUnsafeBufferPointer { buf -> UnsafePointer<CChar>? in
            guard let base = buf.baseAddress else { return nil }
            return tinyasr_session_push(s, base, buf.count)
        }
        guard let ptr = jsonPtr else { return }
        processEvents(sessionID: sessionID, jsonStr: String(cString: ptr))
    }

    func finishSession(sessionID: UInt64) {
        queue.async { [weak self] in
            guard let self = self, self.activeSessionID == sessionID else { return }

            if self.needsAutoDetect, let m = self.modelsPtr {
                self.needsAutoDetect = false
                let buffered = self.audioBufferForAuto
                self.audioBufferForAuto.removeAll(keepingCapacity: false)
                if buffered.count > 1600 {
                    var langBuf = [CChar](repeating: 0, count: 32)
                    var prob: Float = 0
                    let rc = buffered.withUnsafeBufferPointer { buf -> Int32 in
                        guard let l = self.lidPtr, let base = buf.baseAddress else { return 0 }
                        return tinylid_detect(l, base, buf.count, "fa,en", &langBuf, langBuf.count, &prob)
                    }
                    let rawLang = (rc == 1 && prob >= 0.45) ? String(cString: langBuf) : "fa"
                    let detected = (rawLang == "en") ? "en" : "fa"
                    self.createSession(models: m, sessionID: sessionID, lang: detected)
                    self.feedSession(sessionID: sessionID, samples: buffered)
                }
            }

            guard let s = self.activeSession else {
                DispatchQueue.main.async { self.onFinal?(sessionID, "") }
                return
            }
            if let ptr = tinyasr_session_finish(s) {
                self.processEvents(sessionID: sessionID, jsonStr: String(cString: ptr))
            }
            let finalText = PersianTextNormalizer.joinWordsWithPauses(
                self.committedWords + self.partialWords,
                smartPersian: self.smartPersianEnabled,
                isFinal: true
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            tinyasr_session_free(s)
            self.activeSession = nil
            self.committedWords.removeAll()
            self.partialWords.removeAll()

            DispatchQueue.main.async {
                self.onFinal?(sessionID, finalText)
            }
        }
    }

    func cancelSession(sessionID: UInt64) {
        queue.async { [weak self] in
            guard let self = self, self.activeSessionID == sessionID else { return }
            self.needsAutoDetect = false
            self.audioBufferForAuto.removeAll(keepingCapacity: false)
            if let s = self.activeSession {
                tinyasr_session_free(s)
                self.activeSession = nil
            }
            self.committedWords.removeAll()
            self.partialWords.removeAll()
        }
    }

    private func processEvents(sessionID: UInt64, jsonStr: String) {
        guard let data = jsonStr.data(using: .utf8),
              let events = try? decoder.decode([TinyEvent].self, from: data) else { return }

        var changed = false
        for ev in events {
            switch ev.type {
            case "commit":
                if let w = ev.words {
                    committedWords.append(contentsOf: w)
                    partialWords.removeAll()
                    changed = true
                }
            case "replace":
                if let w = ev.words {
                    committedWords = w
                    partialWords.removeAll()
                    changed = true
                }
            case "partial":
                partialWords = (ev.open ?? []) + (ev.tail ?? [])
                changed = true
            default:
                break
            }
        }

        if changed {
            let text = PersianTextNormalizer.joinWordsWithPauses(
                committedWords + partialWords,
                smartPersian: smartPersianEnabled,
                isFinal: false
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async { [weak self] in
                self?.onPartial?(sessionID, text)
            }
        }
    }

    static func joinWords(_ words: [TinyWord]) -> String {
        var out = ""
        for w in words {
            let t = w.text
            if t.isEmpty { continue }
            if w.join == true || out.isEmpty || t == "\n" || t == "\n\n" || out.hasSuffix("\n") {
                out += t
            } else {
                out += " " + t
            }
        }
        return out
    }

    func downloadModel(_ kind: TinyModelKind, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let url = kind.downloadURL, url.scheme == "https", let dir = Self.modelsDir else {
            DispatchQueue.main.async {
                completion(.failure(NSError(domain: "DamDam", code: 20, userInfo: [NSLocalizedDescriptionKey: "آدرس دانلود نامعتبر است"])))
            }
            return
        }
        let targetName = kind.isGzippedDownload ? (kind.filename + ".gz") : kind.filename
        let dstURL = dir.appendingPathComponent(targetName)

        let task = URLSession.shared.downloadTask(with: url) { tmpURL, response, error in
            if let error = error {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), let tmp = tmpURL else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "DamDam", code: 21, userInfo: [NSLocalizedDescriptionKey: "خطای سرور در دانلود مدل"])))
                }
                return
            }
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let attrs = try FileManager.default.attributesOfItem(atPath: tmp.path)
                let fileSize = (attrs[.size] as? UInt64) ?? 0
                guard fileSize > 1_000_000 && fileSize < 120_000_000 else {
                    throw NSError(domain: "DamDam", code: 22, userInfo: [NSLocalizedDescriptionKey: "حجم فایل دانلودشده نامعتبر است"])
                }
                if FileManager.default.fileExists(atPath: dstURL.path) {
                    try FileManager.default.removeItem(at: dstURL)
                }
                try FileManager.default.moveItem(at: tmp, to: dstURL)
                if kind.isGzippedDownload {
                    try self.ensureUncompressed(dir.appendingPathComponent(kind.filename))
                }
                self.ensureAuxiliaryFiles(in: dir, for: kind, completion: completion)
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
        task.resume()
    }

    private func ensureAuxiliaryFiles(in dir: URL, for kind: TinyModelKind, completion: @escaping (Result<Void, Error>) -> Void) {
        var needed: [(name: String, url: String)] = []
        let vadURL = dir.appendingPathComponent("silero_vad.onnx")
        if !Self.isRegularFile(vadURL) {
            needed.append(("silero_vad.onnx", "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models/silero_vad.onnx.gz"))
        }
        if kind == .enFa {
            let lidURL = dir.appendingPathComponent("tinylid.bin")
            if !Self.isRegularFile(lidURL) {
                needed.append(("tinylid.bin", "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models/tinylid.bin.gz"))
            }
        }
        guard !needed.isEmpty else {
            DispatchQueue.main.async { completion(.success(())) }
            return
        }

        let group = DispatchGroup()
        var firstError: Error?
        let errLock = NSLock()

        for item in needed {
            guard let remote = URL(string: item.url) else { continue }
            group.enter()
            URLSession.shared.downloadTask(with: remote) { tmpURL, response, error in
                defer { group.leave() }
                if let error = error {
                    errLock.lock(); if firstError == nil { firstError = error }; errLock.unlock()
                    return
                }
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), let tmp = tmpURL else {
                    errLock.lock()
                    if firstError == nil {
                        firstError = NSError(domain: "DamDam", code: 23, userInfo: [NSLocalizedDescriptionKey: "خطا در دانلود \(item.name)"])
                    }
                    errLock.unlock()
                    return
                }
                do {
                    let gzDst = dir.appendingPathComponent(item.name + ".gz")
                    if FileManager.default.fileExists(atPath: gzDst.path) {
                        try FileManager.default.removeItem(at: gzDst)
                    }
                    try FileManager.default.moveItem(at: tmp, to: gzDst)
                    try self.ensureUncompressed(dir.appendingPathComponent(item.name))
                } catch {
                    errLock.lock(); if firstError == nil { firstError = error }; errLock.unlock()
                }
            }.resume()
        }

        group.notify(queue: .main) {
            if let err = firstError {
                completion(.failure(err))
            } else {
                completion(.success(()))
            }
        }
    }
}
