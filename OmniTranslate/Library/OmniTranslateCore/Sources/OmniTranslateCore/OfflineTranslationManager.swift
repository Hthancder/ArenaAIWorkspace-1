//
//  OfflineTranslationManager.swift
//  OmniTranslateCore
//

import Combine
import CoreFoundation
import Foundation
import Network

// MARK: - Language Pack Models

public struct OfflineLanguagePackSpec: Codable, Equatable, Identifiable, Hashable {
    public var id: String { "\(sourceCode)->\(targetCode)" }
    public let sourceLanguage: String
    public let targetLanguage: String
    public let sourceCode: String
    public let targetCode: String

    public init(sourceLanguage: String, targetLanguage: String) {
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.sourceCode = OfflineTranslationManager.normalizedLanguageCode(for: sourceLanguage)
        self.targetCode = OfflineTranslationManager.normalizedLanguageCode(for: targetLanguage)
    }

    public var displayTitle: String {
        "\(sourceLanguage) → \(targetLanguage)"
    }
}

public enum OfflinePackStatus: Equatable {
    case notDownloaded
    case downloading(completedChunks: Int, totalChunks: Int, entryCount: Int)
    case paused(completedChunks: Int, totalChunks: Int, entryCount: Int)
    case waitingForNetwork(completedChunks: Int, totalChunks: Int, entryCount: Int)
    case downloaded(entryCount: Int, byteSize: Int, updatedAt: TimeInterval)
    case failed(completedChunks: Int, totalChunks: Int, message: String)

    public var isDownloaded: Bool {
        if case .downloaded = self { return true }
        return false
    }

    public var isActiveDownload: Bool {
        switch self {
        case .downloading, .waitingForNetwork: return true
        default: return false
        }
    }

    public var progressFraction: Double {
        switch self {
        case .notDownloaded:
            return 0
        case let .downloading(done, total, _),
             let .paused(done, total, _),
             let .waitingForNetwork(done, total, _),
             let .failed(done, total, _):
            return total > 0 ? min(1.0, max(0.0, Double(done) / Double(total))) : 0
        case .downloaded:
            return 1.0
        }
    }
}

public struct OfflineLanguagePackPayload: Codable {
    public let id: String
    public let sourceLanguage: String
    public let targetLanguage: String
    public let sourceCode: String
    public let targetCode: String
    public var totalChunks: Int
    public var completedChunks: Int
    public var entries: [String: String]
    public var updatedAt: TimeInterval
    public var version: Int
    public var isEnabled: Bool?
    /// True only when the user explicitly paused a partial download. Interrupted (non-user) partials
    /// are auto-resumed on relaunch/reconnect; explicitly paused ones are not.
    public var userPaused: Bool?

    public var effectiveEnabled: Bool { isEnabled ?? true }
}

private func withoutPauseFlag(_ payload: OfflineLanguagePackPayload?) -> OfflineLanguagePackPayload? {
    guard let existing = payload else { return nil }
    var cleaned = existing
    cleaned.userPaused = nil
    return cleaned
}

private struct OfflineMemoryCacheRecord: Codable {
    var order: [String]
    var map: [String: String]
    var updatedAt: TimeInterval
}

// MARK: - Offline Translation & Language Pack Manager

public final class OfflineTranslationManager: ObservableObject {
    public static let shared = OfflineTranslationManager()

    public static let packsSuiteName = "wiki.qaq.omnitranslate.packs"
    public static let darwinPacksChangedName = "wiki.qaq.omnitranslate.packs.changed"
    private static let globalMirrorPackPrefix = "wiki.qaq.omnitranslate.OfflinePack."
    private static let globalMirrorPackCount = 2
    private static let maxMirrorCompressedBytes = 140_000
    private static let maxMemoryCacheEntries = 4_000
    private static let packVersion = 1

    public static let recommendedPairs: [OfflineLanguagePackSpec] = [
        OfflineLanguagePackSpec(sourceLanguage: "English", targetLanguage: "Vietnamese"),
        OfflineLanguagePackSpec(sourceLanguage: "Vietnamese", targetLanguage: "English"),
        OfflineLanguagePackSpec(sourceLanguage: "Japanese", targetLanguage: "Vietnamese"),
        OfflineLanguagePackSpec(sourceLanguage: "Chinese", targetLanguage: "Vietnamese"),
        OfflineLanguagePackSpec(sourceLanguage: "Korean", targetLanguage: "Vietnamese"),
        OfflineLanguagePackSpec(sourceLanguage: "Japanese", targetLanguage: "English"),
        OfflineLanguagePackSpec(sourceLanguage: "Chinese", targetLanguage: "English"),
        OfflineLanguagePackSpec(sourceLanguage: "Korean", targetLanguage: "English"),
    ]

    @Published public private(set) var isNetworkAvailable: Bool = true
    @Published public private(set) var packStates: [String: OfflinePackStatus] = [:]
    @Published public private(set) var downloadedPacks: [OfflineLanguagePackPayload] = []
    @Published public private(set) var cachedMemoryCount: Int = 0
    @Published public private(set) var totalStorageBytes: Int = 0

    private let lock = NSLock()
    private let monitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "wiki.qaq.omnitranslate.netmon", qos: .utility)
    private let downloadQueue = DispatchQueue(label: "wiki.qaq.omnitranslate.packdl", qos: .utility)

    private var packsByID: [String: OfflineLanguagePackPayload] = [:]
    private var partialPayloads: [String: OfflineLanguagePackPayload] = [:]
    private var activeTaskTokens: [String: UUID] = [:]
    private var waitingResumeSpecs: [String: OfflineLanguagePackSpec] = [:]
    private var memoryCache = OfflineMemoryCacheRecord(order: [], map: [:], updatedAt: 0)
    private var pendingMemoryPersist: OfflineMemoryCacheRecord?
    private var reversePackCache: [String: (stamp: Double, pack: OfflineLanguagePackPayload)] = [:]
    private var didRunLaunchAutoResume = false
    private var memoryPersistWork: DispatchWorkItem?
    private var lastCacheEpochSeen: Int = 0

    private static var isPreferencesProcess: Bool {
        Bundle.main.bundleIdentifier == "com.apple.Preferences"
    }

    private static let dlSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 25
        return URLSession(configuration: cfg)
    }()

    private init() {
        lastCacheEpochSeen = OmniTranslateConfig.shared.cacheClearEpoch
        loadAllFromDiskAndPrefs()
        startNetworkMonitor()
        registerDarwinObserver()
    }

    // MARK: - Network Reachability

    private func startNetworkMonitor() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let online = (path.status == .satisfied)
            DispatchQueue.main.async {
                let becameOnline = !self.isNetworkAvailable && online
                self.isNetworkAvailable = online
                if online && !self.didRunLaunchAutoResume {
                    self.didRunLaunchAutoResume = true
                    self.autoResumeInterruptedDownloads()
                } else if becameOnline {
                    self.resumeWaitingDownloads()
                }
            }
        }
        monitor.start(queue: monitorQueue)
    }

    // MARK: - Language Code & Script Helpers

    public static func normalizedLanguageCode(for language: String) -> String {
        let lower = language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "vietnamese", "vi", "tiếng việt": return "vi"
        case "english", "en": return "en"
        case "japanese", "ja", "jp": return "ja"
        case "korean", "ko", "kr": return "ko"
        case "thai", "th": return "th"
        case "indonesian", "id": return "id"
        case "french", "fr": return "fr"
        case "german", "de": return "de"
        case "spanish", "es": return "es"
        case "russian", "ru": return "ru"
        case "portuguese", "pt": return "pt"
        default:
            if lower.contains("traditional") || lower == "zh-tw" || lower == "zh-hant" { return "zh-TW" }
            if lower.contains("chinese") || lower.hasPrefix("zh") { return "zh" }
            return String(lower.prefix(2))
        }
    }

    private static func isCJKCode(_ code: String) -> Bool {
        code == "ja" || code == "zh" || code == "zh-TW" || code == "ko"
    }

    private static func inferSourceCode(from text: String) -> String? {
        var hasHiraganaKatakana = false
        var hasHangul = false
        var hasHan = false
        var hasCyrillic = false
        var hasThai = false
        var hasViDiacritics = false
        var hasLatin = false

        let viChars = CharacterSet(charactersIn: "ăâđêôơưĂÂĐÊÔƠƯáàảãạắằẳẵặấầẩẫậéèẻẽẹếềểễệíìỉĩịóòỏõọốồổỗộớờởỡợúùủũụứừửữựýỳỷỹỵ")
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x3040 ... 0x30FF).contains(v) {
                hasHiraganaKatakana = true
            } else if (0xAC00 ... 0xD7AF).contains(v) || (0x1100 ... 0x11FF).contains(v) {
                hasHangul = true
            } else if (0x4E00 ... 0x9FFF).contains(v) {
                hasHan = true
            } else if (0x0400 ... 0x04FF).contains(v) {
                hasCyrillic = true
            } else if (0x0E00 ... 0x0E7F).contains(v) {
                hasThai = true
            } else if viChars.contains(scalar) {
                hasViDiacritics = true
            } else if (0x0041 ... 0x005A).contains(v) || (0x0061 ... 0x007A).contains(v) {
                hasLatin = true
            }
        }

        if hasHiraganaKatakana { return "ja" }
        if hasHangul { return "ko" }
        if hasHan { return "zh" }
        if hasCyrillic { return "ru" }
        if hasThai { return "th" }
        if hasViDiacritics { return "vi" }
        if hasLatin { return "en" }
        return nil
    }

    // MARK: - Storage Directories

    private static func localAppSupportDirectory() -> String? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base.appendingPathComponent("OmniTranslate/OfflinePacks", isDirectory: true).path
    }

    private static func candidateReadDirectories() -> [String] {
        var dirs = OmniTranslateConfig.sharedPacksDirectories()
        if let appSup = localAppSupportDirectory(), !dirs.contains(appSup) {
            dirs.append(appSup)
        }
        return dirs
    }

    private static func writableDirectories() -> [String] {
        var dirs: [String] = []
        let fm = FileManager.default
        let candidates = isPreferencesProcess
            ? OmniTranslateConfig.sharedPacksDirectories()
            : (OmniTranslateConfig.sharedPacksDirectories() + [localAppSupportDirectory()].compactMap { $0 })

        for dir in candidates {
            if !fm.fileExists(atPath: dir) {
                try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
            }
            if fm.isWritableFile(atPath: dir) {
                if !dirs.contains(dir) {
                    dirs.append(dir)
                }
            }
        }
        return dirs
    }

    private static func sanitizedFilename(for id: String) -> String {
        id.replacingOccurrences(of: "->", with: "_to_")
            .replacingOccurrences(of: "/", with: "_")
    }

    // MARK: - Persistence (LZFSE Disk + CFPreferences + Global Mirror for Sandboxed Apps)

    public func reloadAll() {
        loadAllFromDiskAndPrefs()
    }

    private func loadAllFromDiskAndPrefs() {
        let currentEpoch = OmniTranslateConfig.shared.cacheClearEpoch
        var loadedPacks: [String: OfflineLanguagePackPayload] = [:]
        var loadedPartials: [String: OfflineLanguagePackPayload] = [:]
        var loadedPackBytes: [String: Int] = [:]
        var diskBytes = 0
        let fm = FileManager.default
        let decoder = JSONDecoder()

        func ingestPackData(_ data: Data) {
            let rawData = (try? (data as NSData).decompressed(using: .lzfse) as Data) ?? data
            guard let payload = try? decoder.decode(OfflineLanguagePackPayload.self, from: rawData) else { return }
            if let existing = loadedPacks[payload.id], existing.updatedAt >= payload.updatedAt {
                return
            }
            loadedPacks[payload.id] = payload
            loadedPackBytes[payload.id] = data.count
        }

        // 1. Read from shared/local directories (.otpack and Partial/*.part)
        for dir in Self.candidateReadDirectories() {
            if let files = try? fm.contentsOfDirectory(atPath: dir) {
                for file in files where file.hasSuffix(".otpack") {
                    let full = (dir as NSString).appendingPathComponent(file)
                    if let data = try? Data(contentsOf: URL(fileURLWithPath: full)) {
                        diskBytes += data.count
                        ingestPackData(data)
                    }
                }
            }
            let partialDir = (dir as NSString).appendingPathComponent("Partial")
            if let pFiles = try? fm.contentsOfDirectory(atPath: partialDir) {
                for file in pFiles where file.hasSuffix(".part") {
                    let full = (partialDir as NSString).appendingPathComponent(file)
                    if let data = try? Data(contentsOf: URL(fileURLWithPath: full)),
                       let partial = try? decoder.decode(OfflineLanguagePackPayload.self, from: data)
                    {
                        if let existing = loadedPartials[partial.id], existing.updatedAt >= partial.updatedAt {
                            continue
                        }
                        loadedPartials[partial.id] = partial
                    }
                }
            }
        }

        // 2. Read from CFPreferences domain wiki.qaq.omnitranslate.packs
        CFPreferencesSynchronize(Self.packsSuiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        if let index = CFPreferencesCopyValue("PackIDs" as CFString, Self.packsSuiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] {
            for pid in index {
                if let data = CFPreferencesCopyValue("Pack_\(pid)" as CFString, Self.packsSuiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Data {
                    ingestPackData(data)
                }
            }
        }

        // 3. Read from kCFPreferencesAnyApplication mirror slots (accessible inside strict RootHide/App Store sandboxes)
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        for slot in 0 ..< Self.globalMirrorPackCount {
            let key = "\(Self.globalMirrorPackPrefix)\(slot)"
            if let data = (CFPreferencesCopyValue(key as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Data)
                ?? UserDefaults.standard.data(forKey: key)
            {
                ingestPackData(data)
            }
        }

        // 4. Load Offline Memory Cache
        var loadedMem = OfflineMemoryCacheRecord(order: [], map: [:], updatedAt: 0)
        if currentEpoch != lastCacheEpochSeen {
            lastCacheEpochSeen = currentEpoch
            clearMemoryCacheFilesOnly()
        } else {
            for dir in Self.candidateReadDirectories() {
                let memPath = (dir as NSString).appendingPathComponent("memory_cache.otcache")
                if let data = try? Data(contentsOf: URL(fileURLWithPath: memPath)) {
                    diskBytes += data.count
                    let raw = (try? (data as NSData).decompressed(using: .lzfse) as Data) ?? data
                    if let rec = try? decoder.decode(OfflineMemoryCacheRecord.self, from: raw),
                       rec.updatedAt >= loadedMem.updatedAt
                    {
                        loadedMem = rec
                    }
                }
            }
        }

        lock.lock()
        packsByID = loadedPacks
        var nextPartials: [String: OfflineLanguagePackPayload] = [:]
        for (pid, partial) in loadedPartials where packsByID[pid] == nil {
            nextPartials[pid] = partial
        }
        for (pid, partial) in partialPayloads where activeTaskTokens[pid] != nil && packsByID[pid] == nil && nextPartials[pid] == nil {
            nextPartials[pid] = partial
        }
        partialPayloads = nextPartials
        memoryCache = loadedMem
        let sortedPacks = packsByID.values.sorted { $0.id < $1.id }
        let activeIDs = Set(activeTaskTokens.keys)
        let waitingIDs = Set(waitingResumeSpecs.keys)
        var builtStates: [String: OfflinePackStatus] = [:]
        for (pid, payload) in packsByID {
            // Byte size comes from the compressed file already read above (no re-encode per load).
            let fileBytes = loadedPackBytes[pid] ?? (payload.entries.count * 40)
            builtStates[pid] = .downloaded(entryCount: payload.entries.count, byteSize: fileBytes, updatedAt: payload.updatedAt)
        }
        for (pid, partial) in partialPayloads where packsByID[pid] == nil && !activeIDs.contains(pid) {
            if waitingIDs.contains(pid) || partial.userPaused != true {
                builtStates[pid] = .waitingForNetwork(
                    completedChunks: partial.completedChunks,
                    totalChunks: partial.totalChunks,
                    entryCount: partial.entries.count
                )
            } else {
                builtStates[pid] = .paused(
                    completedChunks: partial.completedChunks,
                    totalChunks: partial.totalChunks,
                    entryCount: partial.entries.count
                )
            }
        }
        let memCount = memoryCache.map.count
        lock.unlock()

        DispatchQueue.main.async {
            var mergedStates = builtStates
            for activeID in activeIDs {
                if mergedStates[activeID] == nil, let existing = self.packStates[activeID] {
                    mergedStates[activeID] = existing
                }
            }
            self.downloadedPacks = sortedPacks
            self.packStates = mergedStates
            self.cachedMemoryCount = memCount
            self.totalStorageBytes = diskBytes
        }
    }

    private func persistCompletedPack(_ payload: OfflineLanguagePackPayload) {
        guard let jsonData = try? JSONEncoder().encode(payload) else { return }
        let compressed = (try? (jsonData as NSData).compressed(using: .lzfse) as Data) ?? jsonData
        let filename = Self.sanitizedFilename(for: payload.id) + ".otpack"
        let partFilename = Self.sanitizedFilename(for: payload.id) + ".part"
        let fm = FileManager.default

        for dir in Self.writableDirectories() {
            let fileURL = URL(fileURLWithPath: dir).appendingPathComponent(filename)
            if (try? compressed.write(to: fileURL, options: [.atomic])) != nil {
                _ = try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: fileURL.path)
            }
            let partPath = URL(fileURLWithPath: dir).appendingPathComponent("Partial").appendingPathComponent(partFilename).path
            try? fm.removeItem(atPath: partPath)
        }

        // Persist in packs CFPreferences domain
        lock.lock()
        packsByID[payload.id] = payload
        partialPayloads.removeValue(forKey: payload.id)
        let allIDs = Array(packsByID.keys).sorted()
        let recentPacks = packsByID.values.sorted { $0.updatedAt > $1.updatedAt }
        lock.unlock()

        CFPreferencesSetValue("PackIDs" as CFString, allIDs as CFArray, Self.packsSuiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSetValue("Pack_\(payload.id)" as CFString, compressed as CFData, Self.packsSuiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(Self.packsSuiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)

        // Mirror up to 2 most-recent compact packs into kCFPreferencesAnyApplication so strict sandboxed apps work offline too
        if Self.isPreferencesProcess {
            syncGlobalMirrors(recentPacks: recentPacks)
        }

        notifyPacksChanged()
        refreshPublishedMetadata(forUpdatedID: payload.id, status: .downloaded(entryCount: payload.entries.count, byteSize: compressed.count, updatedAt: payload.updatedAt))
    }

    private func syncGlobalMirrors(recentPacks: [OfflineLanguagePackPayload]) {
        let encoder = JSONEncoder()
        var slot = 0
        for pack in recentPacks {
            guard slot < Self.globalMirrorPackCount else { break }
            guard let jsonData = try? encoder.encode(pack) else { continue }
            let compressed = (try? (jsonData as NSData).compressed(using: .lzfse) as Data) ?? jsonData
            if compressed.count <= Self.maxMirrorCompressedBytes {
                let key = "\(Self.globalMirrorPackPrefix)\(slot)" as CFString
                CFPreferencesSetValue(key, compressed as CFData, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
                slot += 1
            }
        }
        while slot < Self.globalMirrorPackCount {
            let key = "\(Self.globalMirrorPackPrefix)\(slot)" as CFString
            CFPreferencesSetValue(key, nil, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            slot += 1
        }
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    private func persistPartialPack(_ partial: OfflineLanguagePackPayload) {
        guard let data = try? JSONEncoder().encode(partial) else { return }
        let partFilename = Self.sanitizedFilename(for: partial.id) + ".part"
        let fm = FileManager.default
        for dir in Self.writableDirectories() {
            let partialDir = URL(fileURLWithPath: dir).appendingPathComponent("Partial", isDirectory: true)
            if !fm.fileExists(atPath: partialDir.path) {
                try? fm.createDirectory(atPath: partialDir.path, withIntermediateDirectories: true)
            }
            let fileURL = partialDir.appendingPathComponent(partFilename)
            try? data.write(to: fileURL, options: [.atomic])
        }
        lock.lock()
        partialPayloads[partial.id] = partial
        lock.unlock()
    }

    private func notifyPacksChanged() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(Self.darwinPacksChangedName as CFString),
            nil, nil, true
        )
    }

    private func registerDarwinObserver() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let obs = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(
            center,
            obs,
            { _, observer, _, _, _ in
                guard let observer else { return }
                let mgr = Unmanaged<OfflineTranslationManager>.fromOpaque(observer).takeUnretainedValue()
                DispatchQueue.global(qos: .utility).async {
                    mgr.loadAllFromDiskAndPrefs()
                }
            },
            Self.darwinPacksChangedName as CFString,
            nil,
            .deliverImmediately
        )
    }

    private func refreshPublishedMetadata(forUpdatedID id: String? = nil, status: OfflinePackStatus? = nil) {
        var bytes = 0
        let fm = FileManager.default
        for dir in Self.candidateReadDirectories() {
            if let files = try? fm.contentsOfDirectory(atPath: dir) {
                for file in files where file.hasSuffix(".otpack") || file.hasSuffix(".otcache") {
                    let full = (dir as NSString).appendingPathComponent(file)
                    if let attrs = try? fm.attributesOfItem(atPath: full),
                       let sz = attrs[.size] as? NSNumber
                    {
                        bytes += sz.intValue
                    }
                }
            }
        }
        lock.lock()
        let sorted = packsByID.values.sorted { $0.id < $1.id }
        let memCount = memoryCache.map.count
        lock.unlock()

        DispatchQueue.main.async {
            if let id, let status {
                self.packStates[id] = status
            }
            self.downloadedPacks = sorted
            self.cachedMemoryCount = memCount
            self.totalStorageBytes = bytes
        }
    }

    // MARK: - Download, Pause, Resume, Cancel & Delete

    public func status(for spec: OfflineLanguagePackSpec) -> OfflinePackStatus {
        packStates[spec.id] ?? .notDownloaded
    }

    public func startOrResumeDownload(for spec: OfflineLanguagePackSpec) {
        let packID = spec.id
        let token = UUID()
        let chunks = Self.corpusChunks

        lock.lock()
        let existingPartial = partialPayloads[packID]
        activeTaskTokens[packID] = token
        waitingResumeSpecs.removeValue(forKey: packID)
        lock.unlock()

        let startChunk = existingPartial?.completedChunks ?? 0
        let currentEntries = existingPartial?.entries ?? [:]

        if !isNetworkAvailable {
            let partial = withoutPauseFlag(existingPartial) ?? OfflineLanguagePackPayload(
                id: packID,
                sourceLanguage: spec.sourceLanguage,
                targetLanguage: spec.targetLanguage,
                sourceCode: spec.sourceCode,
                targetCode: spec.targetCode,
                totalChunks: chunks.count,
                completedChunks: 0,
                entries: Self.starterBilingualSeed(sourceCode: spec.sourceCode, targetCode: spec.targetCode),
                updatedAt: Date().timeIntervalSince1970,
                version: Self.packVersion
            )
            persistPartialPack(partial)
            lock.lock()
            waitingResumeSpecs[packID] = spec
            activeTaskTokens.removeValue(forKey: packID)
            lock.unlock()
            DispatchQueue.main.async {
                self.packStates[packID] = .waitingForNetwork(
                    completedChunks: partial.completedChunks,
                    totalChunks: chunks.count,
                    entryCount: partial.entries.count
                )
            }
            return
        }

        DispatchQueue.main.async {
            self.packStates[packID] = .downloading(
                completedChunks: startChunk,
                totalChunks: chunks.count,
                entryCount: currentEntries.count
            )
        }

        downloadQueue.async { [weak self] in
            self?.runChunkDownloadLoop(spec: spec, token: token)
        }
    }

    public func pauseDownload(for spec: OfflineLanguagePackSpec) {
        let packID = spec.id
        lock.lock()
        activeTaskTokens.removeValue(forKey: packID)
        waitingResumeSpecs.removeValue(forKey: packID)
        var partial = partialPayloads[packID]
        if partial != nil {
            partial?.userPaused = true
            partialPayloads[packID] = partial
        }
        lock.unlock()
        if let partial { persistPartialPack(partial) }

        let done = partial?.completedChunks ?? 0
        let total = partial?.totalChunks ?? Self.corpusChunks.count
        let count = partial?.entries.count ?? 0
        DispatchQueue.main.async {
            self.packStates[packID] = .paused(completedChunks: done, totalChunks: total, entryCount: count)
        }
    }

    public func cancelDownload(for spec: OfflineLanguagePackSpec) {
        let packID = spec.id
        let partFilename = Self.sanitizedFilename(for: packID) + ".part"
        lock.lock()
        activeTaskTokens.removeValue(forKey: packID)
        waitingResumeSpecs.removeValue(forKey: packID)
        partialPayloads.removeValue(forKey: packID)
        lock.unlock()

        for dir in Self.writableDirectories() {
            let partPath = URL(fileURLWithPath: dir).appendingPathComponent("Partial").appendingPathComponent(partFilename).path
            try? FileManager.default.removeItem(atPath: partPath)
        }
        // Re-derive state from disk: cancelling an *update* must keep showing the still-installed pack
        // (it remains active for translation), not "Not downloaded".
        downloadQueue.async { [weak self] in
            self?.loadAllFromDiskAndPrefs()
        }
    }

    public func deletePack(for spec: OfflineLanguagePackSpec) {
        let packID = spec.id
        let filename = Self.sanitizedFilename(for: packID) + ".otpack"
        let partFilename = Self.sanitizedFilename(for: packID) + ".part"

        lock.lock()
        activeTaskTokens.removeValue(forKey: packID)
        waitingResumeSpecs.removeValue(forKey: packID)
        packsByID.removeValue(forKey: packID)
        partialPayloads.removeValue(forKey: packID)
        let allIDs = Array(packsByID.keys).sorted()
        let recent = packsByID.values.sorted { $0.updatedAt > $1.updatedAt }
        lock.unlock()

        for dir in Self.writableDirectories() {
            try? FileManager.default.removeItem(atPath: (dir as NSString).appendingPathComponent(filename))
            try? FileManager.default.removeItem(atPath: ((dir as NSString).appendingPathComponent("Partial") as NSString).appendingPathComponent(partFilename))
        }

        CFPreferencesSetValue("PackIDs" as CFString, allIDs as CFArray, Self.packsSuiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSetValue("Pack_\(packID)" as CFString, nil, Self.packsSuiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(Self.packsSuiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        if Self.isPreferencesProcess {
            syncGlobalMirrors(recentPacks: recent)
        }

        notifyPacksChanged()
        refreshPublishedMetadata(forUpdatedID: packID, status: .notDownloaded)
    }

    public func isPackEnabled(for spec: OfflineLanguagePackSpec) -> Bool {
        lock.lock()
        let enabled = packsByID[spec.id]?.effectiveEnabled ?? true
        lock.unlock()
        return enabled
    }

    public func setPackEnabled(_ enabled: Bool, for spec: OfflineLanguagePackSpec) {
        lock.lock()
        guard var payload = packsByID[spec.id] else {
            lock.unlock()
            return
        }
        payload.isEnabled = enabled
        payload.updatedAt = Date().timeIntervalSince1970
        packsByID[spec.id] = payload
        lock.unlock()
        persistCompletedPack(payload)
    }

    /// Interrupted partials (app killed, network lost, timeout) resume without user action.
    /// Explicitly paused partials stay paused. Only the tweak process auto-resumes, so the
    /// Settings process does not download the same pack in parallel.
    private func autoResumeInterruptedDownloads() {
        guard !Self.isPreferencesProcess else { return }
        lock.lock()
        let candidates = partialPayloads.values.filter { $0.userPaused != true && activeTaskTokens[$0.id] == nil }
        lock.unlock()
        for partial in candidates {
            startOrResumeDownload(for: OfflineLanguagePackSpec(
                sourceLanguage: partial.sourceLanguage,
                targetLanguage: partial.targetLanguage
            ))
        }
    }

    public func resumeWaitingDownloadsIfOnline() {
        guard isNetworkAvailable else { return }
        resumeWaitingDownloads()
    }

    private func resumeWaitingDownloads() {
        lock.lock()
        let specs = Array(waitingResumeSpecs.values)
        waitingResumeSpecs.removeAll()
        lock.unlock()
        for spec in specs {
            startOrResumeDownload(for: spec)
        }
    }

    private func runChunkDownloadLoop(spec: OfflineLanguagePackSpec, token: UUID) {
        let packID = spec.id
        let chunks = Self.corpusChunks

        lock.lock()
        var payload = withoutPauseFlag(partialPayloads[packID]) ?? OfflineLanguagePackPayload(
            id: packID,
            sourceLanguage: spec.sourceLanguage,
            targetLanguage: spec.targetLanguage,
            sourceCode: spec.sourceCode,
            targetCode: spec.targetCode,
            totalChunks: chunks.count,
            completedChunks: 0,
            entries: Self.starterBilingualSeed(sourceCode: spec.sourceCode, targetCode: spec.targetCode),
            updatedAt: Date().timeIntervalSince1970,
            version: Self.packVersion
        )
        lock.unlock()

        func isStillActive() -> Bool {
            lock.lock()
            let valid = (activeTaskTokens[packID] == token)
            lock.unlock()
            return valid
        }

        while payload.completedChunks < chunks.count {
            guard isStillActive() else { return }

            if !isNetworkAvailable {
                persistPartialPack(payload)
                lock.lock()
                if activeTaskTokens[packID] == token {
                    activeTaskTokens.removeValue(forKey: packID)
                    waitingResumeSpecs[packID] = spec
                }
                lock.unlock()
                DispatchQueue.main.async {
                    self.packStates[packID] = .waitingForNetwork(
                        completedChunks: payload.completedChunks,
                        totalChunks: chunks.count,
                        entryCount: payload.entries.count
                    )
                    // Connectivity may have returned between the check above and parking the spec.
                    if self.isNetworkAvailable { self.resumeWaitingDownloads() }
                }
                return
            }

            let idx = payload.completedChunks
            let englishChunk = chunks[idx]
            let result = fetchBilingualChunkWithRetry(
                englishItems: englishChunk,
                sourceLanguage: spec.sourceLanguage,
                sourceCode: spec.sourceCode,
                targetLanguage: spec.targetLanguage,
                targetCode: spec.targetCode,
                isStillActive: isStillActive
            )

            guard isStillActive() else { return }

            switch result {
            case let .success(pairs):
                for (src, dst) in pairs {
                    let cleanSrc = Self.normalizeLookupKey(src)
                    let cleanDst = dst.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleanSrc.isEmpty && !cleanDst.isEmpty {
                        payload.entries[cleanSrc] = cleanDst
                    }
                }
                payload.completedChunks = idx + 1
                payload.updatedAt = Date().timeIntervalSince1970
                persistPartialPack(payload)
                DispatchQueue.main.async {
                    if self.activeTaskTokens[packID] == token {
                        self.packStates[packID] = .downloading(
                            completedChunks: payload.completedChunks,
                            totalChunks: chunks.count,
                            entryCount: payload.entries.count
                        )
                    }
                }

            case let .failure(err):
                persistPartialPack(payload)
                let nsErr = err as NSError
                let isNetErr = !isNetworkAvailable
                    || (nsErr.domain == NSURLErrorDomain && (
                        nsErr.code == NSURLErrorNotConnectedToInternet
                            || nsErr.code == NSURLErrorNetworkConnectionLost
                            || nsErr.code == NSURLErrorTimedOut
                            || nsErr.code == NSURLErrorCannotConnectToHost
                            || nsErr.code == NSURLErrorDNSLookupFailed
                    ))

                lock.lock()
                if activeTaskTokens[packID] == token {
                    activeTaskTokens.removeValue(forKey: packID)
                    if isNetErr {
                        waitingResumeSpecs[packID] = spec
                    }
                }
                lock.unlock()

                DispatchQueue.main.async {
                    if isNetErr {
                        self.packStates[packID] = .waitingForNetwork(
                            completedChunks: payload.completedChunks,
                            totalChunks: chunks.count,
                            entryCount: payload.entries.count
                        )
                        if self.isNetworkAvailable {
                            // Timeout/reset while the path is still "satisfied": no monitor edge will
                            // fire, so retry the parked download after a short cool-down.
                            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
                                guard let self, self.isNetworkAvailable else { return }
                                self.resumeWaitingDownloads()
                            }
                        }
                    } else {
                        self.packStates[packID] = .failed(
                            completedChunks: payload.completedChunks,
                            totalChunks: chunks.count,
                            message: err.localizedDescription
                        )
                    }
                }
                return
            }
        }

        // Completed all chunks!
        lock.lock()
        activeTaskTokens.removeValue(forKey: packID)
        waitingResumeSpecs.removeValue(forKey: packID)
        lock.unlock()
        payload.updatedAt = Date().timeIntervalSince1970
        persistCompletedPack(payload)
    }

    private func fetchBilingualChunkWithRetry(
        englishItems: [String],
        sourceLanguage: String,
        sourceCode: String,
        targetLanguage: String,
        targetCode: String,
        isStillActive: () -> Bool
    ) -> Result<[(String, String)], Error> {
        var lastError: Error = NSError(domain: "OmniTranslateOffline", code: -1, userInfo: [NSLocalizedDescriptionKey: "Download failed"])

        for attempt in 0 ..< 4 {
            guard isStillActive() else {
                return .failure(NSError(domain: "OmniTranslateOffline", code: -999, userInfo: [NSLocalizedDescriptionKey: "Paused"]))
            }
            if attempt > 0 {
                let backoff = TimeInterval(1 << (attempt - 1)) * 1.15
                Thread.sleep(forTimeInterval: min(6.0, backoff))
            }

            let sourceItemsRes: Result<[String], Error>
            if sourceCode == "en" {
                sourceItemsRes = .success(englishItems)
            } else {
                sourceItemsRes = translateChunkSync(items: englishItems, sourceLangCode: "en", targetLangCode: sourceCode)
            }

            switch sourceItemsRes {
            case let .failure(err):
                lastError = err
                continue
            case let .success(srcItems):
                let targetItemsRes: Result<[String], Error>
                if targetCode == "en" {
                    targetItemsRes = .success(englishItems)
                } else if sourceCode == "en" {
                    targetItemsRes = translateChunkSync(items: englishItems, sourceLangCode: "en", targetLangCode: targetCode)
                } else {
                    targetItemsRes = translateChunkSync(items: srcItems, sourceLangCode: sourceCode, targetLangCode: targetCode)
                }

                switch targetItemsRes {
                case let .success(dstItems):
                    var pairs: [(String, String)] = []
                    let count = min(srcItems.count, dstItems.count)
                    pairs.reserveCapacity(count)
                    for i in 0 ..< count {
                        pairs.append((srcItems[i], dstItems[i]))
                    }
                    return .success(pairs)
                case let .failure(err):
                    lastError = err
                }
            }
        }
        return .failure(lastError)
    }

    private func translateChunkSync(items: [String], sourceLangCode: String, targetLangCode: String) -> Result<[String], Error> {
        let sem = DispatchSemaphore(value: 0)
        var outcome: Result<[String], Error> = .failure(NSError(domain: "OmniTranslateOffline", code: -1, userInfo: [NSLocalizedDescriptionKey: "Timeout"]))

        translateGoogleGTXSync(items: items, sl: sourceLangCode, tl: targetLangCode) { res in
            if case .success = res {
                outcome = res
                sem.signal()
            } else {
                self.translateGoogleWebSync(items: items, sl: sourceLangCode, tl: targetLangCode) { webRes in
                    if case .success = webRes {
                        outcome = webRes
                        sem.signal()
                    } else {
                        self.translateMicrosoftEdgeSync(items: items, sl: sourceLangCode, tl: targetLangCode) { msRes in
                            outcome = msRes
                            sem.signal()
                        }
                    }
                }
            }
        }
        _ = sem.wait(timeout: .now() + 26)
        return outcome
    }

    private func translateMicrosoftEdgeSync(
        items: [String],
        sl: String,
        tl: String,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        var authReq = URLRequest(url: URL(string: "https://edge.microsoft.com/translate/auth")!, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 10)
        authReq.httpMethod = "GET"
        authReq.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        Self.dlSession.dataTask(with: authReq) { data, response, error in
            if let error { completion(.failure(error)); return }
            let authStatus = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data, (200 ..< 300).contains(authStatus),
                  let token = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !token.isEmpty
            else {
                completion(.failure(NSError(domain: "OmniTranslateOffline", code: authStatus, userInfo: [NSLocalizedDescriptionKey: "Edge auth HTTP \(authStatus)"])))
                return
            }

            let mapEdge: (String) -> String = { code in
                if code == "zh" { return "zh-Hans" }
                return code
            }
            var comps = URLComponents(string: "https://api.cognitive.microsofttranslator.com/translate")
            comps?.queryItems = [
                URLQueryItem(name: "api-version", value: "3.0"),
                URLQueryItem(name: "from", value: mapEdge(sl)),
                URLQueryItem(name: "to", value: mapEdge(tl)),
            ]
            guard let url = comps?.url else {
                completion(.failure(NSError(domain: "OmniTranslateOffline", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid Edge URL"])))
                return
            }
            let bodyObjs = items.map { ["Text": $0] }
            guard let bodyData = try? JSONSerialization.data(withJSONObject: bodyObjs) else {
                completion(.failure(NSError(domain: "OmniTranslateOffline", code: -1, userInfo: [NSLocalizedDescriptionKey: "Edge JSON encode error"])))
                return
            }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 14)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = bodyData

            Self.dlSession.dataTask(with: req) { resData, resResp, resErr in
                if let resErr { completion(.failure(resErr)); return }
                let st = (resResp as? HTTPURLResponse)?.statusCode ?? 0
                guard let resData, (200 ..< 300).contains(st),
                      let arr = try? JSONSerialization.jsonObject(with: resData) as? [[String: Any]]
                else {
                    completion(.failure(NSError(domain: "OmniTranslateOffline", code: st, userInfo: [NSLocalizedDescriptionKey: "Edge translate HTTP \(st)"])))
                    return
                }
                let out: [String] = arr.map { item in
                    let trs = item["translations"] as? [[String: Any]]
                    return (trs?.first?["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                }
                guard out.count == items.count else {
                    completion(.failure(NSError(domain: "OmniTranslateOffline", code: -1, userInfo: [NSLocalizedDescriptionKey: "Edge count mismatch"])))
                    return
                }
                completion(.success(out))
            }.resume()
        }.resume()
    }

    private func translateGoogleGTXSync(
        items: [String],
        sl: String,
        tl: String,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        let joined = items.joined(separator: "\n===OTSEP===\n")
        var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
        comps?.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: sl),
            URLQueryItem(name: "tl", value: tl),
            URLQueryItem(name: "dt", value: "t"),
        ]
        guard let url = comps?.url else {
            completion(.failure(NSError(domain: "OmniTranslateOffline", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"])))
            return
        }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = joined.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 14)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        req.httpBody = "q=\(encoded)".data(using: .utf8)

        Self.dlSession.dataTask(with: req) { data, response, error in
            if let error { completion(.failure(error)); return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data, (200 ..< 300).contains(status),
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [Any],
                  let sentences = arr.first as? [Any]
            else {
                completion(.failure(NSError(domain: "OmniTranslateOffline", code: status, userInfo: [NSLocalizedDescriptionKey: "HTTP \(status)"])))
                return
            }
            let combined = sentences.compactMap { ($0 as? [Any])?.first as? String }.joined()
            let parts = Self.splitSeparated(combined, expectedCount: items.count)
            completion(.success(parts))
        }.resume()
    }

    private func translateGoogleWebSync(
        items: [String],
        sl: String,
        tl: String,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        var comps = URLComponents(string: "https://clients5.google.com/translate_a/t")
        comps?.queryItems = [
            URLQueryItem(name: "client", value: "dict-chrome-ex"),
            URLQueryItem(name: "sl", value: sl),
            URLQueryItem(name: "tl", value: tl),
        ]
        guard let url = comps?.url else {
            completion(.failure(NSError(domain: "OmniTranslateOffline", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"])))
            return
        }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let joined = items.joined(separator: "\n===OTSEP===\n")
        let encoded = joined.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 14)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        req.httpBody = "q=\(encoded)".data(using: .utf8)

        Self.dlSession.dataTask(with: req) { data, response, error in
            if let error { completion(.failure(error)); return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data, (200 ..< 300).contains(status),
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [Any]
            else {
                completion(.failure(NSError(domain: "OmniTranslateOffline", code: status, userInfo: [NSLocalizedDescriptionKey: "HTTP \(status)"])))
                return
            }
            let combined: String
            if let strings = arr as? [String] {
                combined = strings.joined(separator: " ")
            } else if let nested = arr.first as? [Any], let firstStr = nested.first as? String {
                combined = firstStr
            } else {
                combined = ""
            }
            completion(.success(Self.splitSeparated(combined, expectedCount: items.count)))
        }.resume()
    }

    private static let otSepRegex = try? NSRegularExpression(pattern: #"={2,}\s*O\s*T\s*S\s*E\s*P\s*={2,}"#, options: [.caseInsensitive])

    private static func splitSeparated(_ combined: String, expectedCount: Int) -> [String] {
        guard expectedCount > 1 else { return [combined.trimmingCharacters(in: .whitespacesAndNewlines)] }
        if let regex = otSepRegex {
            let norm = regex.stringByReplacingMatches(in: combined, range: NSRange(location: 0, length: combined.utf16.count), withTemplate: "===OTSEP===")
            let parts = norm.components(separatedBy: "===OTSEP===").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if parts.count >= expectedCount {
                return Array(parts.prefix(expectedCount))
            }
        }
        let lines = combined.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if lines.count >= expectedCount {
            return Array(lines.prefix(expectedCount))
        }
        return lines + Array(repeating: "", count: max(0, expectedCount - lines.count))
    }

    // MARK: - Persistent Offline Translation Memory Cache

    public func recordTranslations(_ pairs: [(original: String, translated: String)], targetLanguage: String) {
        let targetCode = Self.normalizedLanguageCode(for: targetLanguage)
        guard !pairs.isEmpty, !targetCode.isEmpty else { return }

        var added = false
        lock.lock()
        for (orig, trans) in pairs {
            let cleanOrig = orig.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanTrans = trans.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanOrig.isEmpty, !cleanTrans.isEmpty, cleanOrig.count <= 400, cleanOrig != cleanTrans else { continue }
            let key = "\(targetCode)|\(Self.normalizeLookupKey(cleanOrig))"
            if memoryCache.map[key] != cleanTrans {
                if memoryCache.map[key] == nil {
                    memoryCache.order.append(key)
                }
                memoryCache.map[key] = cleanTrans
                added = true
            }
        }
        if added {
            let overflow = memoryCache.order.count - Self.maxMemoryCacheEntries
            if overflow > 0 {
                // Single batched trim (one O(n) shift) instead of repeated removeFirst().
                for oldest in memoryCache.order.prefix(overflow) {
                    memoryCache.map.removeValue(forKey: oldest)
                }
                memoryCache.order.removeFirst(overflow)
            }
            memoryCache.updatedAt = Date().timeIntervalSince1970
        }
        let snapshot = memoryCache
        let memCount = memoryCache.map.count
        lock.unlock()

        if added {
            DispatchQueue.main.async { [weak self] in
                self?.cachedMemoryCount = memCount
            }
            scheduleMemoryCachePersist(snapshot)
        }
    }

    /// Coalesces bursts of `recordTranslations` into a single disk write (trailing debounce).
    private func scheduleMemoryCachePersist(_ snapshot: OfflineMemoryCacheRecord) {
        lock.lock()
        pendingMemoryPersist = snapshot
        let needsSchedule = memoryPersistWork == nil
        lock.unlock()
        guard needsSchedule else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let latest = self.pendingMemoryPersist
            self.pendingMemoryPersist = nil
            self.memoryPersistWork = nil
            self.lock.unlock()
            if let latest { self.persistMemoryCache(latest) }
        }
        lock.lock()
        memoryPersistWork = work
        lock.unlock()
        downloadQueue.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    private func persistMemoryCache(_ record: OfflineMemoryCacheRecord) {
        guard let data = try? JSONEncoder().encode(record) else { return }
        let compressed = (try? (data as NSData).compressed(using: .lzfse) as Data) ?? data
        let fm = FileManager.default
        for dir in Self.writableDirectories() {
            let fileURL = URL(fileURLWithPath: dir).appendingPathComponent("memory_cache.otcache")
            if (try? compressed.write(to: fileURL, options: [.atomic])) != nil {
                _ = try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: fileURL.path)
            }
        }
    }

    private func clearMemoryCacheFilesOnly() {
        for dir in Self.writableDirectories() {
            let path = (dir as NSString).appendingPathComponent("memory_cache.otcache")
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    private func cancelPendingMemoryPersist() {
        lock.lock()
        memoryPersistWork?.cancel()
        memoryPersistWork = nil
        pendingMemoryPersist = nil
        lock.unlock()
    }

    public func clearMemoryCache() {
        cancelPendingMemoryPersist()
        lock.lock()
        memoryCache = OfflineMemoryCacheRecord(order: [], map: [:], updatedAt: Date().timeIntervalSince1970)
        lock.unlock()
        clearMemoryCacheFilesOnly()
        refreshPublishedMetadata()
    }

    public func clearAllOfflineCache() {
        cancelPendingMemoryPersist()
        lock.lock()
        memoryCache = OfflineMemoryCacheRecord(order: [], map: [:], updatedAt: Date().timeIntervalSince1970)
        lock.unlock()
        clearMemoryCacheFilesOnly()
        OmniTranslateConfig.shared.bumpCacheClearEpoch()
        refreshPublishedMetadata()
    }

    // MARK: - Offline Translation Engine (Direct + Bidirectional Reverse + Pivot)

    private func buildReversePack(from pack: OfflineLanguagePackPayload) -> OfflineLanguagePackPayload {
        var reversed: [String: String] = [:]
        reversed.reserveCapacity(pack.entries.count)
        for (src, dst) in pack.entries {
            let key = Self.normalizeLookupKey(dst)
            guard !key.isEmpty, !src.isEmpty else { continue }
            if let existing = reversed[key], existing.count <= src.count {
                continue
            }
            reversed[key] = src
        }
        return OfflineLanguagePackPayload(
            id: "\(pack.targetCode)->\(pack.sourceCode)#rev",
            sourceLanguage: pack.targetLanguage,
            targetLanguage: pack.sourceLanguage,
            sourceCode: pack.targetCode,
            targetCode: pack.sourceCode,
            totalChunks: pack.totalChunks,
            completedChunks: pack.completedChunks,
            entries: reversed,
            updatedAt: pack.updatedAt,
            version: pack.version,
            isEnabled: pack.isEnabled
        )
    }

    /// Reverse packs are derived dictionaries; rebuilding them on every translation call was O(entries)
    /// per OCR batch. Cache by pack id and invalidate when the source pack's `updatedAt` changes.
    private func cachedReversePack(for pack: OfflineLanguagePackPayload) -> OfflineLanguagePackPayload {
        lock.lock()
        if let hit = reversePackCache[pack.id], hit.stamp == pack.updatedAt {
            let cached = hit.pack
            lock.unlock()
            return cached
        }
        lock.unlock()

        let built = buildReversePack(from: pack)  // built outside the lock

        lock.lock()
        reversePackCache[pack.id] = (stamp: pack.updatedAt, pack: built)
        lock.unlock()
        return built
    }

    private func candidateTargetPacks(forTargetCode tc: String) -> (direct: [OfflineLanguagePackPayload], reverse: [OfflineLanguagePackPayload], allEnabled: [OfflineLanguagePackPayload]) {
        lock.lock()
        let enabled = packsByID.values.filter { $0.effectiveEnabled }
        // Drop reverse caches for packs that are no longer enabled/installed.
        let enabledIDs = Set(enabled.map { $0.id })
        reversePackCache = reversePackCache.filter { enabledIDs.contains($0.key) }
        lock.unlock()

        let direct = enabled.filter { $0.targetCode == tc }
        let reverse = enabled
            .filter { pack in pack.sourceCode == tc && !direct.contains(where: { d in d.sourceCode == pack.targetCode }) }
            .map { cachedReversePack(for: $0) }
        return (direct, reverse, enabled)
    }

    public func hasPack(forTargetLanguage targetLanguage: String) -> Bool {
        let tc = Self.normalizedLanguageCode(for: targetLanguage)
        let candidates = candidateTargetPacks(forTargetCode: tc)
        if !candidates.direct.isEmpty || !candidates.reverse.isEmpty {
            return true
        }
        // Pivot check: any pack to "en" + any pack from "en" to tc
        let hasToEn = candidates.allEnabled.contains { $0.targetCode == "en" }
        let hasEnToTarget = candidates.allEnabled.contains { $0.sourceCode == "en" && $0.targetCode == tc }
        return hasToEn && hasEnToTarget
    }

    public func translateBatch(items: [String], targetLanguage: String) -> Result<[String], Error> {
        let tc = Self.normalizedLanguageCode(for: targetLanguage)
        lock.lock()
        let mem = memoryCache.map
        lock.unlock()

        let candidates = candidateTargetPacks(forTargetCode: tc)
        let matchingPacks = candidates.direct + candidates.reverse
        let pivotToEn = candidates.allEnabled.filter { $0.targetCode == "en" }
        let pivotFromEn = candidates.direct.filter { $0.sourceCode == "en" }
        let canPivot = !pivotToEn.isEmpty && !pivotFromEn.isEmpty

        var out: [String] = []
        out.reserveCapacity(items.count)
        var anyTranslated = false

        for item in items {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                out.append("")
                continue
            }

            // 1. Memory cache lookup (exact + stripped punctuation)
            let norm = Self.normalizeLookupKey(trimmed)
            if let hit = mem["\(tc)|\(norm)"] {
                out.append(hit)
                anyTranslated = true
                continue
            }
            let stripped = norm.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
            if !stripped.isEmpty, let hit = mem["\(tc)|\(stripped)"] {
                out.append(hit)
                anyTranslated = true
                continue
            }

            // 2. Direct & Reverse Pack translation
            if !matchingPacks.isEmpty {
                let srcGuess = Self.inferSourceCode(from: trimmed)
                let orderedPacks: [OfflineLanguagePackPayload] = {
                    if let srcGuess {
                        let exact = matchingPacks.filter { $0.sourceCode == srcGuess }
                        let rest = matchingPacks.filter { $0.sourceCode != srcGuess }
                        return exact + rest
                    }
                    return matchingPacks
                }()

                if let translated = translateTextUsingPacks(trimmed, packs: orderedPacks),
                   translated.caseInsensitiveCompare(trimmed) != .orderedSame
                {
                    out.append(translated)
                    anyTranslated = true
                    continue
                }
            }

            // 3. Pivot translation (e.g. Japanese -> English -> Vietnamese)
            if canPivot,
               let enMid = translateTextUsingPacks(trimmed, packs: pivotToEn),
               enMid.caseInsensitiveCompare(trimmed) != .orderedSame,
               let finalOut = translateTextUsingPacks(enMid, packs: pivotFromEn)
            {
                out.append(finalOut)
                anyTranslated = true
                continue
            }

            out.append(trimmed)
        }

        if matchingPacks.isEmpty && !canPivot && !anyTranslated {
            return .failure(NSError(
                domain: "OmniTranslateOffline",
                code: -2,
                userInfo: [NSLocalizedDescriptionKey: "Offline: No language pack downloaded for \(targetLanguage). Open Offline Language Packs to download."]
            ))
        }
        return .success(out)
    }

    private func translateTextUsingPacks(_ text: String, packs: [OfflineLanguagePackPayload]) -> String? {
        for pack in packs {
            let norm = Self.normalizeLookupKey(text)
            if let exact = pack.entries[norm] {
                return Self.preserveLeadingCapitalization(exact, original: text)
            }
            let stripped = norm.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
            if !stripped.isEmpty, let exact = pack.entries[stripped] {
                return Self.preserveLeadingCapitalization(exact, original: text)
            }
        }

        // Longest-match segmentation on primary matching pack
        guard let primary = packs.first else { return nil }
        let dict = primary.entries
        let isCJK = Self.isCJKCode(primary.sourceCode)
        let lines = text.components(separatedBy: .newlines)
        var translatedLines: [String] = []
        var matchedAny = false

        for line in lines {
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty {
                translatedLines.append("")
                continue
            }
            let (res, hits) = isCJK
                ? translateCJKLine(t, dict: dict)
                : translateSpaceDelimitedLine(t, dict: dict)
            if hits > 0 { matchedAny = true }
            translatedLines.append(res)
        }

        return matchedAny ? translatedLines.joined(separator: "\n") : text
    }

    private func translateSpaceDelimitedLine(_ line: String, dict: [String: String]) -> (String, Int) {
        let tokens = Self.tokenizeSpaceDelimited(line)
        guard !tokens.isEmpty else { return (line, 0) }

        var outputParts: [String] = []
        var hits = 0
        var i = 0

        while i < tokens.count {
            if tokens[i].isSeparatorOrNumber {
                outputParts.append(tokens[i].raw)
                i += 1
                continue
            }

            // Greedy longest match from 5 words down to 1 word
            var matchedLen = 0
            var matchedTranslation: String?

            let maxSpan = min(5, tokens.count - i)
            if maxSpan >= 2 {
                for span in stride(from: maxSpan, through: 2, by: -1) {
                    let slice = tokens[i ..< (i + span)]
                    if slice.contains(where: \.isPunctuation) { continue }
                    let phrase = slice.map(\.lower).joined(separator: " ")
                    if let tr = dict[phrase] {
                        matchedLen = span
                        matchedTranslation = tr
                        break
                    }
                }
            }

            if let matchedTranslation {
                let firstOrig = tokens[i].raw
                outputParts.append(Self.preserveLeadingCapitalization(matchedTranslation, original: firstOrig))
                hits += 1
                i += matchedLen
                continue
            }

            // Single word lookup with English morphological stemming fallback
            let tok = tokens[i]
            if let tr = lookupWordWithStemming(tok.lower, dict: dict) {
                outputParts.append(Self.preserveLeadingCapitalization(tr, original: tok.raw))
                hits += 1
            } else {
                outputParts.append(tok.raw)
            }
            i += 1
        }

        return (Self.joinTokensCleanly(outputParts), hits)
    }

    private func translateCJKLine(_ line: String, dict: [String: String]) -> (String, Int) {
        let chars = Array(line)
        var result = ""
        var hits = 0
        var i = 0

        while i < chars.count {
            var matchedLen = 0
            var matchedText: String?
            let maxLen = min(10, chars.count - i)
            for len in stride(from: maxLen, through: 1, by: -1) {
                let sub = String(chars[i ..< (i + len)])
                let key = Self.normalizeLookupKey(sub)
                if let tr = dict[key] {
                    matchedLen = len
                    matchedText = tr
                    break
                }
            }
            if let matchedText {
                if !result.isEmpty && !result.hasSuffix(" ") && !result.hasSuffix("\n") {
                    result += " "
                }
                result += matchedText
                hits += 1
                i += matchedLen
            } else {
                result.append(chars[i])
                i += 1
            }
        }
        return (result.trimmingCharacters(in: .whitespaces), hits)
    }

    private func lookupWordWithStemming(_ word: String, dict: [String: String]) -> String? {
        if let direct = dict[word] { return direct }
        if word.hasSuffix("'s"), word.count > 3 {
            let base = String(word.dropLast(2))
            if let tr = dict[base] { return tr }
        }
        if word.hasSuffix("ies"), word.count > 4 {
            let base = String(word.dropLast(3)) + "y"
            if let tr = dict[base] { return tr }
        }
        if word.hasSuffix("es"), word.count > 3 {
            let base = String(word.dropLast(2))
            if let tr = dict[base] { return tr }
        }
        if word.hasSuffix("s"), word.count > 2 {
            let base = String(word.dropLast(1))
            if let tr = dict[base] { return tr }
        }
        if word.hasSuffix("ed"), word.count > 3 {
            let b1 = String(word.dropLast(2))
            let b2 = String(word.dropLast(1))
            if let tr = dict[b1] ?? dict[b2] { return tr }
        }
        if word.hasSuffix("ing"), word.count > 4 {
            let b1 = String(word.dropLast(3))
            let b2 = b1 + "e"
            if let tr = dict[b1] ?? dict[b2] { return tr }
        }
        return nil
    }

    private struct SpaceToken {
        let raw: String
        let lower: String
        let isPunctuation: Bool
        let isSeparatorOrNumber: Bool
    }

    private static func tokenizeSpaceDelimited(_ text: String) -> [SpaceToken] {
        var tokens: [SpaceToken] = []
        var current = ""

        func flushCurrent() {
            guard !current.isEmpty else { return }
            let isNum = current.allSatisfy { $0.isNumber || $0 == "." || $0 == "," || $0 == "%" || $0 == "/" || $0 == "+" || $0 == "-" }
            tokens.append(SpaceToken(raw: current, lower: current.lowercased(), isPunctuation: false, isSeparatorOrNumber: isNum))
            current = ""
        }

        for ch in text {
            if ch.isWhitespace {
                flushCurrent()
            } else if ch.isPunctuation && ch != "'" && ch != "-" && ch != "%" && ch != "+" && ch != "/" {
                flushCurrent()
                tokens.append(SpaceToken(raw: String(ch), lower: String(ch), isPunctuation: true, isSeparatorOrNumber: true))
            } else {
                current.append(ch)
            }
        }
        flushCurrent()
        return tokens
    }

    private static func joinTokensCleanly(_ parts: [String]) -> String {
        let noLeadingSpace: Set<String> = [".", ",", "!", "?", ":", ";", ")", "]", "}", "…"]
        let noTrailingSpace: Set<String> = ["(", "[", "{", "\""]
        var out = ""
        for p in parts {
            guard !p.isEmpty else { continue }
            if out.isEmpty {
                out = p
            } else if noLeadingSpace.contains(p) || noTrailingSpace.contains(String(out.last!)) {
                out += p
            } else {
                out += " " + p
            }
        }
        return out
    }

    private static func normalizeLookupKey(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func preserveLeadingCapitalization(_ translated: String, original: String) -> String {
        guard let firstOrig = original.first, firstOrig.isUppercase,
              let firstTr = translated.first, firstTr.isLowercase
        else {
            return translated
        }
        return String(firstTr).uppercased() + translated.dropFirst()
    }

    // MARK: - Curated Starter Seed & Downloadable 16-Chunk Multi-Domain Corpus

    private static func starterBilingualSeed(sourceCode: String, targetCode: String) -> [String: String] {
        if sourceCode == "en" && targetCode == "vi" {
            return starterEnglishToVietnameseMap
        }
        if sourceCode == "vi" && targetCode == "en" {
            var reversed: [String: String] = [:]
            for (en, vi) in starterEnglishToVietnameseMap {
                reversed[normalizeLookupKey(vi)] = en
            }
            return reversed
        }
        return [:]
    }

    private static let starterEnglishToVietnameseMap: [String: String] = [
        "start": "Bắt đầu", "continue": "Tiếp tục", "resume": "Tiếp tục", "pause": "Tạm dừng",
        "stop": "Dừng", "cancel": "Hủy", "confirm": "Xác nhận", "ok": "Đồng ý", "yes": "Có", "no": "Không",
        "back": "Quay lại", "next": "Tiếp theo", "skip": "Bỏ qua", "close": "Đóng", "exit": "Thoát",
        "save": "Lưu", "load": "Tải", "delete": "Xóa", "remove": "Gỡ bỏ", "reset": "Đặt lại",
        "settings": "Cài đặt", "options": "Tùy chọn", "menu": "Bảng chọn", "help": "Trợ giúp",
        "loading": "Đang tải", "please wait": "Vui lòng đợi", "error": "Lỗi", "warning": "Cảnh báo",
        "success": "Thành công", "failed": "Thất bại", "retry": "Thử lại", "refresh": "Làm mới",
        "search": "Tìm kiếm", "select": "Chọn", "apply": "Áp dụng", "unlock": "Mở khóa", "locked": "Đã khóa",
        "upgrade": "Nâng cấp", "equip": "Trang bị", "unequip": "Tháo ra", "use": "Sử dụng", "sell": "Bán",
        "buy": "Mua", "shop": "Cửa hàng", "inventory": "Túi đồ", "bag": "Túi", "items": "Vật phẩm",
        "reward": "Phần thưởng", "claim": "Nhận", "claimed": "Đã nhận", "daily": "Hằng ngày",
        "quest": "Nhiệm vụ", "mission": "Nhiệm vụ", "quest complete": "Hoàn thành nhiệm vụ",
        "victory": "Chiến thắng", "defeat": "Thất bại", "win": "Thắng", "lose": "Thua",
        "attack": "Tấn công", "defense": "Phòng thủ", "health": "Máu", "mana": "Năng lượng",
        "stamina": "Thể lực", "speed": "Tốc độ", "damage": "Sát thương", "critical": "Chí mạng",
        "skill": "Kỹ năng", "skills": "Kỹ năng", "level": "Cấp độ", "exp": "Kinh nghiệm",
        "rank": "Hạng", "score": "Điểm", "guild": "Bang hội", "party": "Tổ đội", "friends": "Bạn bè",
        "map": "Bản đồ", "world": "Thế giới", "character": "Nhân vật", "profile": "Hồ sơ",
        "new": "Mới", "old": "Cũ", "free": "Miễn phí", "open": "Mở", "play": "Chơi",
        "hello": "Xin chào", "hi": "Chào", "thank you": "Cảm ơn", "thanks": "Cảm ơn",
        "sorry": "Xin lỗi", "please": "Làm ơn", "welcome": "Chào mừng", "goodbye": "Tạm biệt",
        "i": "Tôi", "you": "Bạn", "we": "Chúng ta", "they": "Họ", "he": "Anh ấy", "she": "Cô ấy",
        "it": "Nó", "this": "Cái này", "that": "Cái kia", "here": "Ở đây", "there": "Ở kia",
        "what": "Cái gì", "where": "Ở đâu", "when": "Khi nào", "why": "Tại sao", "who": "Ai", "how": "Như thế nào",
        "and": "và", "or": "hoặc", "but": "nhưng", "with": "với", "without": "không có",
        "for": "cho", "from": "từ", "to": "đến", "in": "trong", "on": "trên", "at": "tại",
        "is": "là", "are": "là", "was": "đã là", "will": "sẽ", "can": "có thể", "cannot": "không thể",
        "have": "có", "has": "có", "need": "cần", "want": "muốn", "go": "đi", "come": "đến",
        "good": "tốt", "bad": "tệ", "high": "cao", "low": "thấp", "fast": "nhanh", "slow": "chậm",
        "big": "lớn", "small": "nhỏ", "strong": "mạnh", "weak": "yếu", "easy": "dễ", "hard": "khó",
        "today": "hôm nay", "now": "bây giờ", "later": "sau", "always": "luôn luôn", "never": "không bao giờ",
        "all": "tất cả", "none": "không có", "more": "thêm", "less": "ít hơn", "only": "chỉ",
        "game over": "Trò chơi kết thúc", "new game": "Trò chơi mới", "press to start": "Nhấn để bắt đầu",
        "tap to continue": "Chạm để tiếp tục", "network error": "Lỗi kết nối mạng", "are you sure": "Bạn có chắc không",
    ]

    // 16 thematic chunks (~750+ core terms, UI controls, RPG terms, phrases & conversational vocabulary)
    private static let corpusChunks: [[String]] = [
        // 1. Essential UI & System Controls
        [
            "Start", "Continue", "New Game", "Load Game", "Save Game", "Quick Save", "Settings", "Options",
            "Controls", "Graphics", "Audio", "Sound", "Music", "Voice", "Language", "Subtitles",
            "Confirm", "Cancel", "Apply", "Reset to Default", "Back", "Next", "Previous", "Skip",
            "Close", "Exit", "Quit Game", "Help", "Tutorial", "Support", "Privacy", "Terms of Service",
            "Login", "Logout", "Sign In", "Sign Up", "Account", "Server", "Region", "Ping",
            "Downloading", "Updating", "Installing", "Completed", "Pending", "Unavailable", "Disabled", "Enabled",
        ],
        // 2. Game Prompts, Confirmations & Alerts
        [
            "Tap to continue", "Press any key", "Are you sure?", "Confirm purchase?", "Insufficient funds",
            "Not enough energy", "Inventory is full", "Connection lost", "Reconnecting...", "Server maintenance",
            "Update required", "Please try again later", "Operation successful", "Changes saved",
            "Discard unsaved changes?", "Exit to main menu?", "Do not show again", "Reward claimed",
            "Level Up!", "Mission Accomplished", "Objective Updated", "New Area Discovered", "Boss Approaching",
            "Low Health", "Out of Mana", "Skill on Cooldown", "Target out of range", "Cannot use here",
            "Item acquired", "Unlocked!", "Locked", "Coming soon", "Maintenance in progress",
        ],
        // 3. RPG & Combat Attributes
        [
            "Attack", "Defense", "Health", "Max HP", "Mana", "Stamina", "Energy", "Shield",
            "Critical Rate", "Critical Damage", "Accuracy", "Evasion", "Speed", "Agility", "Strength", "Intelligence",
            "Resistance", "Fire", "Water", "Ice", "Lightning", "Wind", "Earth", "Light", "Dark",
            "Physical", "Magical", "True Damage", "Heal", "Regeneration", "Poison", "Burn", "Freeze",
            "Stun", "Silence", "Slow", "Bleed", "Shielded", "Invincible", "Buff", "Debuff",
            "Cooldown", "Duration", "Range", "Area of Effect", "Passive", "Active", "Ultimate", "Combo",
        ],
        // 4. Equipment, Crafting & Inventory
        [
            "Inventory", "Equipment", "Weapon", "Armor", "Helmet", "Boots", "Accessory", "Ring",
            "Necklace", "Material", "Consumable", "Potion", "Key Item", "Quest Item", "Currency", "Gold",
            "Gems", "Coins", "Ticket", "Chest", "Box", "Equip", "Unequip", "Enhance",
            "Refine", "Craft", "Forge", "Dismantle", "Synthesize", "Fuse", "Ascend", "Awaken",
            "Rarity", "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Tier",
            "Bonus", "Set Effect", "Durability", "Quantity", "Sell All", "Sort", "Filter", "Lock Item",
        ],
        // 5. Quests, Story & Map Navigation
        [
            "Quest", "Main Story", "Side Quest", "Daily Mission", "Weekly Challenge", "Achievement", "Title", "Collection",
            "Map", "World Map", "Mini Map", "Location", "Destination", "Waypoint", "Teleport", "Fast Travel",
            "Track", "Untrack", "Abandon", "Complete", "In Progress", "Available", "Turn In", "Talk to",
            "Defeat", "Collect", "Explore", "Protect", "Escort", "Investigate", "Deliver", "Survive",
            "Chapter", "Episode", "Prologue", "Epilogue", "Dialogue", "Choice", "History", "Auto Play",
        ],
        // 6. Social, Multiplayer & Events
        [
            "Friends", "Add Friend", "Remove Friend", "Block", "Unblock", "Report", "Chat", "Global",
            "Guild", "Clan", "Alliance", "Leader", "Member", "Invite", "Join", "Leave",
            "Party", "Team", "Co-op", "PvP", "Arena", "Ranking", "Leaderboard", "Season",
            "Event", "Limited Time", "Notice", "Announcement", "Mail", "Inbox", "Read All", "Delete Read",
            "Online", "Offline", "Busy", "In Battle", "Ready", "Matchmaking", "Cancel Search", "Spectate",
        ],
        // 7. Pronouns, Determiners & Connectors
        [
            "I", "me", "my", "mine", "you", "your", "yours", "he", "him", "his",
            "she", "her", "hers", "we", "us", "our", "they", "them", "their", "it",
            "this", "that", "these", "those", "here", "there", "everywhere", "somewhere", "nowhere", "anywhere",
            "and", "or", "but", "because", "so", "if", "when", "while", "although", "however",
            "before", "after", "during", "until", "since", "with", "without", "about", "against", "between",
        ],
        // 8. Question Words & Common Conversation
        [
            "What", "Who", "Where", "When", "Why", "How", "Which", "Whose", "How much", "How many",
            "Hello", "Good morning", "Good evening", "Good night", "Welcome", "Goodbye", "See you later", "Take care",
            "Thank you", "You are welcome", "Excuse me", "I am sorry", "No problem", "Wait a moment", "Hurry up", "Be careful",
            "Follow me", "Let's go", "Help me", "Stop right there", "What happened?", "Are you okay?", "I understand", "I don't know",
            "Believe me", "Trust me", "Watch out!", "Good job", "Well done", "Never give up", "Don't worry", "Of course",
        ],
        // 9. Core Verbs (Part 1)
        [
            "be", "have", "do", "say", "go", "get", "make", "know", "think", "take",
            "see", "come", "want", "look", "use", "find", "give", "tell", "work", "call",
            "try", "ask", "need", "feel", "become", "leave", "put", "mean", "keep", "let",
            "begin", "seem", "help", "talk", "turn", "start", "show", "hear", "play", "run",
            "move", "like", "live", "believe", "hold", "bring", "happen", "write", "provide", "sit",
        ],
        // 10. Core Verbs (Part 2)
        [
            "stand", "lose", "pay", "meet", "include", "continue", "set", "learn", "change", "lead",
            "understand", "watch", "follow", "stop", "create", "speak", "read", "allow", "add", "spend",
            "grow", "open", "walk", "win", "offer", "remember", "love", "consider", "appear", "buy",
            "wait", "serve", "die", "send", "expect", "build", "stay", "fall", "cut", "reach",
            "kill", "remain", "suggest", "raise", "pass", "sell", "require", "report", "decide", "pull",
        ],
        // 11. Action & RPG Verbs
        [
            "fight", "battle", "defend", "dodge", "block", "parry", "counter", "strike", "shoot", "cast",
            "summon", "heal", "revive", "escape", "hide", "sneak", "search", "explore", "collect", "gather",
            "craft", "upgrade", "unlock", "destroy", "break", "repair", "protect", "save", "rescue", "capture",
            "defeat", "conquer", "challenge", "activate", "disable", "equip", "consume", "trade", "exchange", "claim",
        ],
        // 12. Adjectives & States
        [
            "good", "bad", "new", "old", "young", "big", "small", "long", "short", "high",
            "low", "strong", "weak", "fast", "slow", "easy", "hard", "difficult", "simple", "important",
            "special", "normal", "rare", "unique", "hidden", "secret", "dangerous", "safe", "powerful", "broken",
            "empty", "full", "open", "closed", "ready", "busy", "free", "expensive", "cheap", "dark",
            "bright", "hot", "cold", "warm", "cool", "true", "false", "wrong", "right", "real",
        ],
        // 13. Emotions & Character Traits
        [
            "happy", "sad", "angry", "afraid", "scared", "surprised", "excited", "nervous", "calm", "tired",
            "hungry", "thirsty", "sick", "injured", "alive", "dead", "brave", "coward", "clever", "foolish",
            "kind", "cruel", "honest", "loyal", "evil", "pure", "mysterious", "ancient", "eternal", "cursed",
            "blessed", "famous", "unknown", "alone", "together", "friendly", "hostile", "neutral", "silent", "loud",
        ],
        // 14. Nouns — World, People & Story
        [
            "person", "man", "woman", "child", "friend", "enemy", "ally", "stranger", "hero", "villain",
            "king", "queen", "prince", "princess", "knight", "warrior", "mage", "archer", "assassin", "merchant",
            "master", "student", "guard", "soldier", "captain", "god", "demon", "angel", "dragon", "monster",
            "world", "kingdom", "city", "town", "village", "castle", "temple", "dungeon", "forest", "mountain",
            "river", "ocean", "island", "sky", "sun", "moon", "star", "night", "day", "storm",
        ],
        // 15. Nouns — Abstract, Objects & System
        [
            "time", "year", "month", "week", "day", "hour", "minute", "second", "moment", "future",
            "past", "history", "story", "memory", "dream", "hope", "fear", "truth", "lie", "promise",
            "power", "magic", "soul", "spirit", "heart", "mind", "body", "blood", "life", "death",
            "war", "peace", "battle", "victory", "defeat", "fate", "destiny", "curse", "blessing", "law",
            "name", "word", "message", "letter", "book", "key", "door", "window", "light", "shadow",
        ],
        // 16. Numbers, Time, Frequency & Common Phrases
        [
            "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
            "ten", "hundred", "thousand", "million", "first", "second", "third", "last", "next", "previous",
            "now", "today", "tomorrow", "yesterday", "soon", "later", "already", "still", "yet", "again",
            "always", "often", "sometimes", "rarely", "never", "once", "twice", "every day", "all", "none",
            "left", "right", "up", "down", "front", "back", "inside", "outside", "near", "far",
        ],
    ]
}
