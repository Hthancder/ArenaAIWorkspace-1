//
//  RealtimeScreenTranslator.swift
//  OmniTranslateCore
//

import AVFoundation
import SwiftUI
import UIKit

enum RealtimeLayoutMode: String, CaseIterable {
    case tightInPlace = "tight"
    case subtitleDock = "subtitle"

    var displayTitle: String {
        switch self {
        case .tightInPlace: return "Tight Fit"
        case .subtitleDock: return "Subtitle Box"
        }
    }
}

struct RealtimeRegionBox: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var x: Double
    var y: Double
    var w: Double
    var h: Double
    var enabled: Bool

    init(
        id: UUID = UUID(),
        name: String,
        normalizedRect: CGRect,
        enabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.x = Double(max(0, min(1, normalizedRect.minX)))
        self.y = Double(max(0, min(1, normalizedRect.minY)))
        self.w = Double(max(0.02, min(1, normalizedRect.width)))
        self.h = Double(max(0.02, min(1, normalizedRect.height)))
        self.enabled = enabled
    }

    var normalizedRect: CGRect {
        CGRect(x: x, y: y, width: w, height: h)
    }

    func rect(in bounds: CGRect) -> CGRect {
        CGRect(
            x: bounds.minX + CGFloat(x) * bounds.width,
            y: bounds.minY + CGFloat(y) * bounds.height,
            width: CGFloat(w) * bounds.width,
            height: CGFloat(h) * bounds.height
        ).intersection(bounds)
    }
}

struct RealtimeTranslateOptions: Codable, Equatable {
    var targetLanguage: String = OmniTranslateConfig.shared.effectiveSettings().defaultTargetLanguage
    var intervalSeconds: Double = 1.0
    var bgStyleRaw: String = OmniTranslateConfig.shared.effectiveSettings().defaultOverlayStyle.rawValue
    var overlayAlpha: Double = OmniTranslateConfig.shared.effectiveSettings().bgOpacity
    var textAlpha: Double = OmniTranslateConfig.shared.effectiveSettings().textOpacity
    var layoutModeRaw: String = RealtimeLayoutMode.tightInPlace.rawValue
    var ignorePureNumbers: Bool = true
    var passThroughTouches: Bool = true
    var fontScale: Double = OmniTranslateConfig.shared.effectiveSettings().autoFontScale
    var matchOriginalInk: Bool = OmniTranslateConfig.shared.effectiveSettings().textColorMode == .autoOriginalInk
    var dualLanguageSubtitle: Bool = OmniTranslateConfig.shared.effectiveSettings().dualLanguageSubtitle
    var instantClearOnChange: Bool = OmniTranslateConfig.shared.effectiveSettings().instantClearOnChange
    var showRegionGuides: Bool = true

    var watchRegions: [RealtimeRegionBox] = []
    var excludeRegions: [RealtimeRegionBox] = []

    // Legacy single-region keys preserved for smooth decoding migration
    var watchRegionX: Double? = nil
    var watchRegionY: Double? = nil
    var watchRegionW: Double? = nil
    var watchRegionH: Double? = nil
    var excludeRegionX: Double? = nil
    var excludeRegionY: Double? = nil
    var excludeRegionW: Double? = nil
    var excludeRegionH: Double? = nil

    enum CodingKeys: String, CodingKey {
        case targetLanguage, intervalSeconds, bgStyleRaw, overlayAlpha, textAlpha
        case layoutModeRaw, ignorePureNumbers, passThroughTouches, fontScale
        case matchOriginalInk, dualLanguageSubtitle, instantClearOnChange, showRegionGuides
        case watchRegions, excludeRegions
        case watchRegionX, watchRegionY, watchRegionW, watchRegionH
        case excludeRegionX, excludeRegionY, excludeRegionW, excludeRegionH
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = RealtimeTranslateOptions()
        targetLanguage = (try? c.decode(String.self, forKey: .targetLanguage)) ?? d.targetLanguage
        intervalSeconds = (try? c.decode(Double.self, forKey: .intervalSeconds)) ?? d.intervalSeconds
        bgStyleRaw = (try? c.decode(String.self, forKey: .bgStyleRaw)) ?? d.bgStyleRaw
        overlayAlpha = (try? c.decode(Double.self, forKey: .overlayAlpha)) ?? d.overlayAlpha
        textAlpha = (try? c.decode(Double.self, forKey: .textAlpha)) ?? d.textAlpha
        layoutModeRaw = (try? c.decode(String.self, forKey: .layoutModeRaw)) ?? d.layoutModeRaw
        ignorePureNumbers = (try? c.decode(Bool.self, forKey: .ignorePureNumbers)) ?? d.ignorePureNumbers
        passThroughTouches = (try? c.decode(Bool.self, forKey: .passThroughTouches)) ?? d.passThroughTouches
        fontScale = (try? c.decode(Double.self, forKey: .fontScale)) ?? d.fontScale
        matchOriginalInk = (try? c.decode(Bool.self, forKey: .matchOriginalInk)) ?? d.matchOriginalInk
        dualLanguageSubtitle = (try? c.decode(Bool.self, forKey: .dualLanguageSubtitle)) ?? d.dualLanguageSubtitle
        instantClearOnChange = (try? c.decode(Bool.self, forKey: .instantClearOnChange)) ?? d.instantClearOnChange
        showRegionGuides = (try? c.decode(Bool.self, forKey: .showRegionGuides)) ?? d.showRegionGuides

        watchRegions = (try? c.decode([RealtimeRegionBox].self, forKey: .watchRegions)) ?? []
        excludeRegions = (try? c.decode([RealtimeRegionBox].self, forKey: .excludeRegions)) ?? []

        if watchRegions.isEmpty,
           let wx = try? c.decodeIfPresent(Double.self, forKey: .watchRegionX),
           let wy = try? c.decodeIfPresent(Double.self, forKey: .watchRegionY),
           let ww = try? c.decodeIfPresent(Double.self, forKey: .watchRegionW),
           let wh = try? c.decodeIfPresent(Double.self, forKey: .watchRegionH),
           ww > 0.04, wh > 0.04
        {
            watchRegions = [RealtimeRegionBox(name: "Watch 1", normalizedRect: CGRect(x: wx, y: wy, width: ww, height: wh))]
        }

        if excludeRegions.isEmpty,
           let ex = try? c.decodeIfPresent(Double.self, forKey: .excludeRegionX),
           let ey = try? c.decodeIfPresent(Double.self, forKey: .excludeRegionY),
           let ew = try? c.decodeIfPresent(Double.self, forKey: .excludeRegionW),
           let eh = try? c.decodeIfPresent(Double.self, forKey: .excludeRegionH),
           ew > 0.03, eh > 0.03
        {
            excludeRegions = [RealtimeRegionBox(name: "Exclude 1", normalizedRect: CGRect(x: ex, y: ey, width: ew, height: eh))]
        }
    }

    var bgStyle: OmniTranslateOverlayStyle {
        get { OmniTranslateOverlayStyle(rawValue: bgStyleRaw) ?? .seamlessInpaint }
        set { bgStyleRaw = newValue.rawValue }
    }

    var layoutMode: RealtimeLayoutMode {
        get {
            if layoutModeRaw == "subtitle" || layoutModeRaw == "subtitle_dock" {
                return .subtitleDock
            }
            return RealtimeLayoutMode(rawValue: layoutModeRaw) ?? .tightInPlace
        }
        set { layoutModeRaw = newValue.rawValue }
    }

    var hasActiveWatchRegions: Bool {
        watchRegions.contains(where: \.enabled)
    }

    var hasActiveExcludeRegions: Bool {
        excludeRegions.contains(where: \.enabled)
    }

    func activeWatchRects(in bounds: CGRect) -> [CGRect] {
        watchRegions.filter(\.enabled).map { $0.rect(in: bounds) }.filter { !$0.isEmpty && $0.width >= 12 && $0.height >= 12 }
    }

    func activeExcludeRects(in bounds: CGRect) -> [CGRect] {
        excludeRegions.filter(\.enabled).map { $0.rect(in: bounds) }.filter { !$0.isEmpty && $0.width >= 8 && $0.height >= 8 }
    }

    func unionActiveWatchRect(in bounds: CGRect) -> CGRect? {
        let rects = activeWatchRects(in: bounds)
        guard let first = rects.first else { return nil }
        return rects.dropFirst().reduce(first) { $0.union($1) }
    }
}

private struct LiveTranslatedItem {
    let id = UUID()
    let originalText: String
    let normalizedKey: String
    let sourceRect: CGRect
    var displayRect: CGRect
    let translatedText: String
    var fontSize: CGFloat
    var textAlignment: NSTextAlignment
    let topBgColor: UIColor
    let bottomBgColor: UIColor
    let fgColor: UIColor
    let needsStroke: Bool
    let strokeColor: UIColor
    let strokeWidth: CGFloat
    let inpaintedPatch: UIImage?

    var renderHash: String {
        let x = Int(round(displayRect.origin.x))
        let y = Int(round(displayRect.origin.y))
        let w = Int(round(displayRect.width))
        let h = Int(round(displayRect.height))
        let fs = Int(round(fontSize * 10))
        return "\(normalizedKey)|\(translatedText)|\(x),\(y),\(w),\(h)|\(fs)|\(textAlignment.rawValue)"
    }
}

private struct CachedRegionStyle {
    let topBg: UIColor
    let bottomBg: UIColor
    let fg: UIColor
    let needsStroke: Bool
    let strokeColor: UIColor
    let patch: UIImage?
}

private struct TranslationHistoryEntry {
    let timestamp: Date
    let original: String
    let translated: String
}

private struct DiskCachePayload: Codable {
    var epoch: Int
    var order: [String]
    var entries: [String: String]
}

final class RealtimeScreenTranslator: NSObject {
    static let shared = RealtimeScreenTranslator()

    private static let optionsPrefixKey = "OmniAIRealtimeTranslateOptionsV2_"
    private static let glossaryPrefixKey = "OmniAIGameGlossaryV1_"
    private static let sharedGraySpace = CGColorSpaceCreateDeviceGray()

    private(set) var isActive: Bool = false
    private(set) var isUIHiddenTemporarily: Bool = false
    private var isPaused: Bool = false
    private var wasPausedBeforeTempHide: Bool = false
    private var isCompareOriginal: Bool = false
    private var isCycleInFlight: Bool = false
    private var cycleStartedAt: Date = .distantPast
    private var isSelectingRegion: Bool = false
    private var autoPausedBySystem: Bool = false
    private var hasShownEmptyScreenHint: Bool = false

    private weak var sourceWindow: UIWindow?
    private var hudWindow: RealtimeGameOverlayWindow?
    private var hudController: RealtimeGameOverlayViewController?
    private var scanTimer: Timer?
    private var motionWatchdogTimer: Timer?
    private var typewriterDebounceWork: DispatchWorkItem?
    private var pendingTypewriterSignature: String = ""

    private var options: RealtimeTranslateOptions = RealtimeScreenTranslator.loadOptions()
    private var gameGlossary: String = RealtimeScreenTranslator.loadGlossary()

    private var lastFrameSignature: [UInt8]?
    private var lastWatchdogSignature: [UInt8]?
    private var lastOCRExecutedAt: Date = .distantPast
    private var lastSubmittedKeys: [String] = []
    private var currentItems: [LiveTranslatedItem] = []
    private var lastRawDetections: [DetectedScreenTextBlock] = []
    private var lastKnownWindowSize: CGSize = .zero
    private var activeSessionToken: UUID = UUID()
    private lazy var speechSynthesizer = AVSpeechSynthesizer()

    // Translation memory LRU cache (up to 2,000 entries persisted per game+language)
    private var translationCache: [String: String] = [:]
    private var fuzzyCache: [String: String] = [:]
    private var cacheOrder: [String] = []
    private var loadedCacheSignature: String = ""
    private var loadingCacheSignature: String = ""
    private var pendingDiskSaveWork: DispatchWorkItem?
    private var hasPendingDiskSave: Bool = false
    private let maxCacheEntries = 2000

    // Style/Inpaint LRU cache to eliminate redundant pixel work & UI flicker
    private var styleCache: [String: CachedRegionStyle] = [:]
    private var styleCacheOrder: [String] = []
    private let maxStyleCacheEntries = 140

    // Rolling dialogue context + ChatBox log
    private var recentDialogueHistory: [(original: String, translated: String)] = []
    private var sessionHistoryLog: [TranslationHistoryEntry] = []

    override private init() {
        super.init()
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(handleKeyboardShow), name: UIResponder.keyboardWillShowNotification, object: nil)
        nc.addObserver(self, selector: #selector(handleKeyboardHide), name: UIResponder.keyboardWillHideNotification, object: nil)
        nc.addObserver(self, selector: #selector(handleAppResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(handleAppDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(handleConfigDidUpdate), name: OmniTranslateConfig.settingsDidUpdateNotification, object: nil)
        nc.addObserver(self, selector: #selector(handleOrientationChange), name: UIDevice.orientationDidChangeNotification, object: nil)
        nc.addObserver(self, selector: #selector(handleMemoryWarning), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }

    @objc private func handleMemoryWarning() {
        styleCache.removeAll()
        styleCacheOrder.removeAll()
        lastRawDetections.removeAll()
    }

    @objc private func handleOrientationChange() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
            guard let self, self.isActive, let win = self.sourceWindow, let hudWin = self.hudWindow else { return }
            let sizeChanged = win.bounds.size != self.lastKnownWindowSize
            let frameOutOfSync = hudWin.frame.size != win.bounds.size || hudWin.frame.origin != win.bounds.origin
            guard sizeChanged || frameOutOfSync else { return }

            self.lastKnownWindowSize = win.bounds.size
            if frameOutOfSync {
                hudWin.frame = win.bounds
            }
            self.hudController?.view.setNeedsLayout()
            self.hudController?.view.layoutIfNeeded()
            self.styleCache.removeAll()
            self.styleCacheOrder.removeAll()
            self.lastFrameSignature = nil
            self.lastWatchdogSignature = nil
            self.lastSubmittedKeys = []
            if sizeChanged {
                self.clearDisplayedItemsImmediately()
            } else {
                self.relayoutCurrentItems()
            }
            if !self.isPaused && !self.isUIHiddenTemporarily {
                self.triggerScanCycle(force: true)
            }
        }
    }

    private static var currentGameID: String {
        Bundle.main.bundleIdentifier ?? "default"
    }

    private static func loadOptions() -> RealtimeTranslateOptions {
        let key = optionsPrefixKey + currentGameID
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode(RealtimeTranslateOptions.self, from: data)
        {
            return decoded
        }
        return RealtimeTranslateOptions()
    }

    private func saveOptions() {
        if let data = try? JSONEncoder().encode(options) {
            UserDefaults.standard.set(data, forKey: Self.optionsPrefixKey + Self.currentGameID)
        }
    }

    private static func loadGlossary() -> String {
        UserDefaults.standard.string(forKey: glossaryPrefixKey + currentGameID) ?? ""
    }

    private func saveGlossary(_ text: String) {
        let changed = (text != gameGlossary)
        gameGlossary = text
        UserDefaults.standard.set(text, forKey: Self.glossaryPrefixKey + Self.currentGameID)
        if changed {
            translationCache.removeAll()
            fuzzyCache.removeAll()
            cacheOrder.removeAll()
            lastSubmittedKeys.removeAll()
            lastFrameSignature = nil
            lastWatchdogSignature = nil
            scheduleDiskCacheSave()
        }
    }

    // MARK: - Persistent Disk Cache

    private static func cacheFileURL(for gameID: String, language: String) -> URL? {
        guard let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let safeGame = gameID.replacingOccurrences(of: "/", with: "_")
        let safeLang = language.lowercased().replacingOccurrences(of: " ", with: "_")
        return dir.appendingPathComponent("OmniTranslateCache_\(safeGame)_\(safeLang).json")
    }

    private func ensureDiskCacheLoaded() {
        let globalEpoch = OmniTranslateConfig.shared.cacheClearEpoch
        let targetLang = options.targetLanguage
        let gameID = Self.currentGameID
        let sig = "\(gameID)||\(targetLang)||\(globalEpoch)"
        guard loadedCacheSignature != sig, loadingCacheSignature != sig else { return }
        loadingCacheSignature = sig
        translationCache.removeAll()
        fuzzyCache.removeAll()
        cacheOrder.removeAll()

        guard OmniTranslateConfig.shared.effectiveSettings().persistentCacheEnabled,
              let url = Self.cacheFileURL(for: gameID, language: targetLang)
        else {
            loadedCacheSignature = sig
            loadingCacheSignature = ""
            return
        }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let data = try? Data(contentsOf: url),
                  let payload = try? JSONDecoder().decode(DiskCachePayload.self, from: data),
                  payload.epoch == globalEpoch
            else {
                DispatchQueue.main.async {
                    guard let self, self.loadingCacheSignature == sig else { return }
                    self.loadedCacheSignature = sig
                    self.loadingCacheSignature = ""
                }
                return
            }

            var prebuiltFuzzy: [String: String] = [:]
            let filteredOrder = payload.order.filter { payload.entries[$0] != nil }
            prebuiltFuzzy.reserveCapacity(filteredOrder.count)
            for k in filteredOrder {
                if let v = payload.entries[k], let fk = Self.fuzzyPunctuationKey(k) {
                    prebuiltFuzzy[fk] = v
                }
            }

            DispatchQueue.main.async {
                guard let self, self.loadingCacheSignature == sig else { return }
                self.loadedCacheSignature = sig
                self.loadingCacheSignature = ""
                if self.translationCache.isEmpty {
                    self.translationCache = payload.entries
                    self.cacheOrder = filteredOrder
                    self.fuzzyCache = prebuiltFuzzy
                } else {
                    for k in filteredOrder where self.translationCache[k] == nil {
                        if let v = payload.entries[k] {
                            self.translationCache[k] = v
                            self.cacheOrder.append(k)
                            if let fk = Self.fuzzyPunctuationKey(k), self.fuzzyCache[fk] == nil {
                                self.fuzzyCache[fk] = v
                            }
                        }
                    }
                }
            }
        }
    }

    private func scheduleDiskCacheSave() {
        guard OmniTranslateConfig.shared.effectiveSettings().persistentCacheEnabled,
              let url = Self.cacheFileURL(for: Self.currentGameID, language: options.targetLanguage)
        else { return }
        hasPendingDiskSave = true
        pendingDiskSaveWork?.cancel()
        // Snapshot is taken when the debounce fires (not on every store), so a burst of
        // N stores costs one dictionary copy instead of N full copy-on-write duplications.
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hasPendingDiskSave = false
            self.writeDiskCacheSnapshot(to: url)
        }
        pendingDiskSaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    /// Must be called on the main thread (reads live cache state).
    private func writeDiskCacheSnapshot(to url: URL) {
        let payload = DiskCachePayload(
            epoch: OmniTranslateConfig.shared.cacheClearEpoch,
            order: cacheOrder,
            entries: translationCache
        )
        DispatchQueue.global(qos: .utility).async {
            if let data = try? JSONEncoder().encode(payload) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private func flushDiskCacheSaveIfNeeded() {
        guard hasPendingDiskSave,
              OmniTranslateConfig.shared.effectiveSettings().persistentCacheEnabled,
              let url = Self.cacheFileURL(for: Self.currentGameID, language: options.targetLanguage)
        else { return }
        hasPendingDiskSave = false
        pendingDiskSaveWork?.cancel()
        pendingDiskSaveWork = nil
        writeDiskCacheSnapshot(to: url)
    }

    private func lookupCache(_ key: String) -> String? {
        ensureDiskCacheLoaded()
        if let exact = translationCache[key] {
            return exact
        }
        if let fk = Self.fuzzyPunctuationKey(key) {
            return fuzzyCache[fk]
        }
        return nil
    }

    private func storeCache(key: String, value: String) {
        ensureDiskCacheLoaded()
        if translationCache[key] != nil {
            if cacheOrder.last != key {
                cacheOrder.removeAll { $0 == key }
                cacheOrder.append(key)
            }
        } else {
            cacheOrder.append(key)
        }
        translationCache[key] = value
        if let fk = Self.fuzzyPunctuationKey(key) {
            fuzzyCache[fk] = value
        }
        while cacheOrder.count > maxCacheEntries {
            let evicted = cacheOrder.removeFirst()
            translationCache.removeValue(forKey: evicted)
            if let fk = Self.fuzzyPunctuationKey(evicted) {
                fuzzyCache.removeValue(forKey: fk)
            }
        }
        scheduleDiskCacheSave()
    }

    private static func fuzzyPunctuationKey(_ normalizedKey: String) -> String? {
        let trimChars = CharacterSet(charactersIn: " \t\n.,!?;:…~—–-`'\"()[]{}「」『』【】（）《》〈〉。！？、，；：")
        let core = normalizedKey.trimmingCharacters(in: trimChars)
        guard core.count >= 4 else { return nil }
        return core
    }

    private func clearCache() {
        translationCache.removeAll()
        fuzzyCache.removeAll()
        cacheOrder.removeAll()
        styleCache.removeAll()
        styleCacheOrder.removeAll()
        lastSubmittedKeys.removeAll()
        hasPendingDiskSave = false
        pendingDiskSaveWork?.cancel()
        pendingDiskSaveWork = nil
        if let url = Self.cacheFileURL(for: Self.currentGameID, language: options.targetLanguage) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func resetCacheAndRescan() {
        clearCache()
        lastFrameSignature = nil
        lastWatchdogSignature = nil
        if isActive && !isPaused {
            triggerScanCycle(force: true)
        }
    }

    func setWatchRegionNormalizedAndStart(_ norm: CGRect, in window: UIWindow) {
        let box = RealtimeRegionBox(name: "Watch \(options.watchRegions.count + 1)", normalizedRect: norm, enabled: true)
        options.watchRegions.append(box)
        saveOptions()
        lastFrameSignature = nil
        lastWatchdogSignature = nil
        lastSubmittedKeys = []
        start(in: window)
    }

    func openRegionManager(in window: UIWindow) {
        sourceWindow = sourceWindow ?? window
        presentRegionManager(in: window)
    }

    func openOCRInspector(in window: UIWindow) {
        sourceWindow = sourceWindow ?? window
        presentOCRInspector(in: window)
    }

    func openSettings(in window: UIWindow, presenterOverride: UIViewController? = nil, onApplied: (() -> Void)? = nil) {
        sourceWindow = sourceWindow ?? window
        OmniTranslateConfig.shared.reload()
        syncOptionsFromConfig()
        let presenter = presenterOverride ?? hudController ?? Self.findTopViewController(in: window)
        guard let presenter else { return }
        let sheet = RealtimeGameSettingsController(options: options, glossary: gameGlossary) { [weak self] updated, newGlossary in
            guard let self else {
                onApplied?()
                return
            }
            self.options = updated
            self.saveOptions()
            self.saveGlossary(newGlossary)
            self.ensureDiskCacheLoaded()
            self.styleCache.removeAll()
            self.styleCacheOrder.removeAll()
            if self.isActive {
                self.hudWindow?.isPassThrough = updated.passThroughTouches
                self.hudController?.applyVisualConfig(OmniTranslateConfig.shared.effectiveSettings())
                self.hudController?.updateState(
                    isPaused: self.isPaused,
                    isTranslating: self.isCycleInFlight,
                    isComparingOriginal: self.isCompareOriginal,
                    options: updated,
                    glossary: newGlossary
                )
                self.lastFrameSignature = nil
                self.lastSubmittedKeys = []
                if !self.isPaused {
                    self.scheduleTimers()
                    self.triggerScanCycle(force: true)
                }
            }
            onApplied?()
        }
        sheet.onOpenRegionManager = { [weak self] in
            self?.presentRegionManager(in: window)
        }
        sheet.onOpenOCRInspector = { [weak self] in
            self?.presentOCRInspector(in: window)
        }
        sheet.onClearCache = { [weak self] in
            self?.resetCacheAndRescan()
        }
        sheet.modalPresentationStyle = .pageSheet
        presenter.present(sheet, animated: true)
    }

    func openOfflinePacks(in window: UIWindow, presenterOverride: UIViewController? = nil) {
        sourceWindow = sourceWindow ?? window
        let presenter = presenterOverride ?? hudController ?? Self.findTopViewController(in: window)
        guard let presenter else { return }
        let host = UIHostingController(rootView: OmniTranslateOfflinePacksView())
        let nav = OfflinePacksNavController(rootViewController: host)
        host.navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done,
            target: nav,
            action: #selector(OfflinePacksNavController.dismissSelf)
        )
        nav.modalPresentationStyle = .pageSheet
        presenter.present(nav, animated: true)
    }

    private static func findTopViewController(in window: UIWindow) -> UIViewController? {
        var top = window.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    private func syncOptionsFromConfig() {
        OmniTranslateConfig.shared.reloadIfNeeded(maxAge: 0.2)
        let eff = OmniTranslateConfig.shared.effectiveSettings()
        options.targetLanguage = eff.defaultTargetLanguage
        options.bgStyle = eff.defaultOverlayStyle
        options.overlayAlpha = eff.bgOpacity
        options.textAlpha = eff.textOpacity
        options.fontScale = eff.autoFontScale
        options.matchOriginalInk = (eff.textColorMode == .autoOriginalInk)
        options.dualLanguageSubtitle = eff.dualLanguageSubtitle
        options.instantClearOnChange = eff.instantClearOnChange
        options.intervalSeconds = eff.defaultScanIntervalSeconds
        options.layoutModeRaw = eff.defaultLayoutModeRaw
        options.ignorePureNumbers = eff.ignorePureNumbers
        options.passThroughTouches = eff.defaultPassThroughTouches
        options.showRegionGuides = eff.showRegionGuides
    }

    // MARK: - System Auto-Pause & Config Sync

    @objc private func handleKeyboardShow() {
        guard isActive, OmniTranslateConfig.shared.effectiveSettings().autoPauseOnKeyboard else { return }
        if !isPaused {
            autoPausedBySystem = true
            stopTimers()
            hudController?.setHUDHiddenForRegionPick(true)
        }
    }

    @objc private func handleKeyboardHide() {
        guard isActive, autoPausedBySystem else { return }
        autoPausedBySystem = false
        if !isUIHiddenTemporarily {
            hudController?.setHUDHiddenForRegionPick(false)
            if !isPaused && !isSelectingRegion {
                scheduleTimers()
                triggerScanCycle(force: true)
            }
        }
    }

    @objc private func handleAppResignActive() {
        flushDiskCacheSaveIfNeeded()
        guard isActive, OmniTranslateConfig.shared.effectiveSettings().autoPauseOnBackground else { return }
        stopTimers()
    }

    @objc private func handleAppDidBecomeActive() {
        guard isActive, !isPaused, !isSelectingRegion, !autoPausedBySystem, !isUIHiddenTemporarily else { return }
        scheduleTimers()
        triggerScanCycle(force: false)
    }

    @objc private func handleConfigDidUpdate() {
        syncOptionsFromConfig()
        saveOptions()
        guard isActive else { return }
        let eff = OmniTranslateConfig.shared.effectiveSettings()
        styleCache.removeAll()
        styleCacheOrder.removeAll()
        lastFrameSignature = nil
        lastWatchdogSignature = nil
        lastSubmittedKeys.removeAll()
        ensureDiskCacheLoaded()
        hudWindow?.isPassThrough = options.passThroughTouches
        hudController?.applyVisualConfig(eff)
        hudController?.updateState(
            isPaused: isPaused,
            isTranslating: isCycleInFlight,
            isComparingOriginal: isCompareOriginal,
            options: options,
            glossary: gameGlossary
        )
        hudController?.render(items: isCompareOriginal ? [] : currentItems, options: options, settings: eff)
        if !isUIHiddenTemporarily {
            scheduleTimers()
            if !isPaused && !isSelectingRegion {
                triggerScanCycle(force: true)
            }
        }
    }

    // MARK: - Lifecycle

    func start(in window: UIWindow) {
        syncOptionsFromConfig()
        let eff = OmniTranslateConfig.shared.effectiveSettings()

        if isActive {
            if sourceWindow !== window {
                stop()
            } else {
                isPaused = false
                isCompareOriginal = false
                if isUIHiddenTemporarily {
                    setTemporaryUIHidden(false)
                }
                hudController?.updateState(
                    isPaused: isPaused,
                    isTranslating: isCycleInFlight,
                    isComparingOriginal: isCompareOriginal,
                    options: options,
                    glossary: gameGlossary
                )
                hudController?.showStatusToast("Auto Translate Resumed · Scanning...", isError: false)
                NotificationCenter.default.post(name: OmniTranslateCoordinator.realtimeStateChangedNotification, object: nil)
                scheduleTimers()
                triggerScanCycle(force: true)
                return
            }
        }

        InPlaceTextReplacementManager.shared.clearAll()

        sourceWindow = window
        lastKnownWindowSize = window.bounds.size
        isActive = true
        isUIHiddenTemporarily = false
        wasPausedBeforeTempHide = false
        isPaused = false
        isCompareOriginal = false
        isCycleInFlight = false
        autoPausedBySystem = false
        hasShownEmptyScreenHint = false
        lastFrameSignature = nil
        lastWatchdogSignature = nil
        lastOCRExecutedAt = .distantPast
        lastSubmittedKeys = []
        currentItems = []
        lastRawDetections = []
        styleCache.removeAll()
        styleCacheOrder.removeAll()
        recentDialogueHistory.removeAll()
        sessionHistoryLog.removeAll()
        activeSessionToken = UUID()
        ensureDiskCacheLoaded()

        let vc = RealtimeGameOverlayViewController(
            sourceWindow: window,
            options: options,
            glossary: gameGlossary
        )
        vc.onTogglePause = { [weak self] in self?.togglePause() }
        vc.onTranslateOnce = { [weak self] in
            guard let self else { return }
            if self.isCompareOriginal {
                self.isCompareOriginal = false
                self.hudController?.updateState(
                    isPaused: self.isPaused,
                    isTranslating: self.isCycleInFlight,
                    isComparingOriginal: false,
                    options: self.options,
                    glossary: self.gameGlossary
                )
            }
            self.triggerScanCycle(force: true)
        }
        vc.onToggleCompare = { [weak self] in self?.toggleCompareOriginal() }
        vc.onShowHistory = { [weak self] in self?.presentHistoryLog() }
        vc.onManageRegions = { [weak self] in
            guard let self, let win = self.sourceWindow else { return }
            self.presentRegionManager(in: win)
        }
        vc.onInspectOCR = { [weak self] in
            guard let self, let win = self.sourceWindow else { return }
            self.presentOCRInspector(in: win)
        }
        vc.onTogglePassThrough = { [weak self] in
            guard let self else { return }
            self.options.passThroughTouches.toggle()
            self.saveOptions()
            self.hudWindow?.isPassThrough = self.options.passThroughTouches
            self.hudController?.updateState(
                isPaused: self.isPaused,
                isTranslating: self.isCycleInFlight,
                isComparingOriginal: self.isCompareOriginal,
                options: self.options,
                glossary: self.gameGlossary
            )
        }
        vc.onUpdateOptions = { [weak self] updated, newGlossary in
            guard let self else { return }
            let langChanged = self.options.targetLanguage != updated.targetLanguage
            let styleChanged = self.options.bgStyleRaw != updated.bgStyleRaw
                || abs(self.options.overlayAlpha - updated.overlayAlpha) > 0.01
                || abs(self.options.textAlpha - updated.textAlpha) > 0.01
                || self.options.matchOriginalInk != updated.matchOriginalInk
            self.options = updated
            self.saveOptions()
            self.saveGlossary(newGlossary)
            self.hudWindow?.isPassThrough = updated.passThroughTouches
            self.hudController?.applyVisualConfig(OmniTranslateConfig.shared.effectiveSettings())
            if langChanged {
                self.ensureDiskCacheLoaded()
                self.clearDisplayedItemsImmediately()
                self.lastFrameSignature = nil
                self.lastSubmittedKeys = []
                self.recentDialogueHistory.removeAll()
                self.triggerScanCycle(force: true)
            } else if styleChanged {
                self.styleCache.removeAll()
                self.styleCacheOrder.removeAll()
                self.lastFrameSignature = nil
                self.triggerScanCycle(force: true)
            } else {
                self.styleCache.removeAll()
                self.styleCacheOrder.removeAll()
                self.relayoutCurrentItems()
                if !self.isPaused {
                    self.lastFrameSignature = nil
                    self.triggerScanCycle(force: true)
                }
            }
            if !self.isPaused {
                self.scheduleTimers()
            }
        }
        vc.onInspectItem = { [weak self] item in
            self?.presentInspectAlert(for: item)
        }
        vc.onSwitchTargetLanguage = { [weak self] newLang in
            guard let self else { return }
            let trimmed = newLang.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed != self.options.targetLanguage else { return }
            self.options.targetLanguage = trimmed
            self.saveOptions()
            let bid = Bundle.main.bundleIdentifier ?? ""
            let hasLangOv = !bid.isEmpty && OmniTranslateConfig.shared.settings.appOverrides.contains {
                $0.bundleID.caseInsensitiveCompare(bid) == .orderedSame && !($0.targetLanguage ?? "").isEmpty
            }
            if hasLangOv {
                OmniTranslateConfig.shared.updateCurrentAppOverride { $0.targetLanguage = trimmed }
            } else {
                OmniTranslateConfig.shared.update { $0.defaultTargetLanguage = trimmed }
            }
            self.lastSubmittedKeys.removeAll()
            self.lastFrameSignature = nil
            self.clearDisplayedItemsImmediately()
            self.hudController?.updateState(
                isPaused: self.isPaused,
                isTranslating: false,
                isComparingOriginal: self.isCompareOriginal,
                options: self.options,
                glossary: self.gameGlossary
            )
            self.hudController?.showStatusToast("Language → \(trimmed)", isError: false)
            if !self.isPaused {
                self.triggerScanCycle(force: true)
            }
        }
        vc.onSpeakText = { [weak self] text, lang in
            self?.speakText(text, targetLanguage: lang)
        }
        vc.onToggleTempHide = { [weak self] in
            self?.toggleTemporaryUIHidden()
        }
        vc.onStop = { [weak self] in
            self?.stop()
        }

        let win: RealtimeGameOverlayWindow
        if let scene = window.windowScene {
            win = RealtimeGameOverlayWindow(windowScene: scene)
        } else {
            win = RealtimeGameOverlayWindow(frame: window.bounds)
        }
        win.frame = window.bounds
        win.backgroundColor = .clear
        win.isOpaque = false
        win.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.statusBar.rawValue + 30)
        win.rootViewController = vc
        win.isPassThrough = options.passThroughTouches
        win.isHidden = false

        hudWindow = win
        hudController = vc

        NotificationCenter.default.post(name: OmniTranslateCoordinator.realtimeStateChangedNotification, object: nil)
        vc.showStatusToast("Auto Translate ON (\(eff.engineKind.shortName)) · Scanning...", isError: false)

        scheduleTimers()
        triggerScanCycle(force: true)
    }

    func stop() {
        flushDiskCacheSaveIfNeeded()
        activeSessionToken = UUID()
        typewriterDebounceWork?.cancel()
        typewriterDebounceWork = nil
        stopTimers()
        isActive = false
        isUIHiddenTemporarily = false
        wasPausedBeforeTempHide = false
        NotificationCenter.default.post(name: OmniTranslateCoordinator.realtimeStateChangedNotification, object: nil)
        isPaused = false
        isCompareOriginal = false
        isCycleInFlight = false
        isSelectingRegion = false
        autoPausedBySystem = false
        currentItems.removeAll()
        lastRawDetections.removeAll()
        styleCache.removeAll()
        styleCacheOrder.removeAll()
        lastFrameSignature = nil
        lastWatchdogSignature = nil
        lastSubmittedKeys.removeAll()

        hudWindow?.isHidden = true
        hudWindow?.rootViewController = nil
        hudWindow = nil
        hudController = nil
        sourceWindow = nil
    }

    func setTemporaryUIHidden(_ hidden: Bool) {
        guard isActive, isUIHiddenTemporarily != hidden else { return }
        isUIHiddenTemporarily = hidden
        if hidden {
            wasPausedBeforeTempHide = isPaused
            stopTimers()
            typewriterDebounceWork?.cancel()
            hudController?.setTemporarilyHidden(true)
        } else {
            hudController?.setTemporarilyHidden(false)
            if !wasPausedBeforeTempHide && !isPaused {
                lastFrameSignature = nil
                lastWatchdogSignature = nil
                scheduleTimers()
                triggerScanCycle(force: true)
            }
            hudController?.showStatusToast("Realtime UI Restored", isError: false)
        }
        NotificationCenter.default.post(name: OmniTranslateCoordinator.realtimeStateChangedNotification, object: nil)
    }

    func toggleTemporaryUIHidden() {
        setTemporaryUIHidden(!isUIHiddenTemporarily)
    }

    private func togglePause() {
        isPaused.toggle()
        if isPaused {
            stopTimers()
            typewriterDebounceWork?.cancel()
        } else {
            isCompareOriginal = false
            lastFrameSignature = nil
            lastWatchdogSignature = nil
            scheduleTimers()
            triggerScanCycle(force: true)
        }
        hudController?.updateState(
            isPaused: isPaused,
            isTranslating: isCycleInFlight,
            isComparingOriginal: isCompareOriginal,
            options: options,
            glossary: gameGlossary
        )
    }

    private func toggleCompareOriginal() {
        isCompareOriginal.toggle()
        hudController?.render(
            items: isCompareOriginal ? [] : currentItems,
            options: options,
            settings: OmniTranslateConfig.shared.effectiveSettings()
        )
        hudController?.updateState(
            isPaused: isPaused,
            isTranslating: isCycleInFlight,
            isComparingOriginal: isCompareOriginal,
            options: options,
            glossary: gameGlossary
        )
    }

    private func clearDisplayedItemsImmediately() {
        guard !currentItems.isEmpty else { return }
        currentItems.removeAll()
        hudController?.render(items: [], options: options, settings: OmniTranslateConfig.shared.effectiveSettings())
    }

    private func pruneStaleDisplayedItems(matching newBlocks: [DetectedScreenTextBlock]) {
        guard !currentItems.isEmpty else { return }
        let kept = currentItems.filter { item in
            let itemRect = item.sourceRect.insetBy(dx: -18, dy: -14)
            return newBlocks.contains { blk in
                guard blk.rectInWindow.intersects(itemRect) else { return false }
                let key = Self.normalizeCacheKey(blk.text)
                if key == item.normalizedKey { return true }
                return Self.bigramSimilarity(key, item.normalizedKey) >= 0.86
            }
        }
        if kept.count != currentItems.count {
            currentItems = kept
            hudController?.render(
                items: isCompareOriginal ? [] : kept,
                options: options,
                settings: OmniTranslateConfig.shared.effectiveSettings()
            )
        }
    }

    // MARK: - Alerts / History / Multi-Region Manager / OCR Inspector

    private func presentInspectAlert(for item: LiveTranslatedItem) {
        guard let hudVC = hudController else { return }
        let wasPaused = isPaused
        isPaused = true
        stopTimers()
        hudVC.updateState(
            isPaused: true,
            isTranslating: false,
            isComparingOriginal: isCompareOriginal,
            options: options,
            glossary: gameGlossary
        )

        let bounds = sourceWindow?.bounds ?? hudVC.view.bounds
        let lineCount = max(1, item.originalText.components(separatedBy: .newlines).count)
        let lineH = item.sourceRect.height / CGFloat(lineCount)
        let pct = bounds.height > 1 ? Double(lineH / bounds.height) * 100.0 : 0.0
        let estPt = Int(round(lineH * 0.78))

        let alert = UIAlertController(
            title: String(format: "Text (~%dpt · %.1f%% height)", estPt, pct),
            message: "Original:\n\(item.originalText)\n\nTranslated:\n\(item.translatedText)",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Copy Translation", style: .default) { _ in
            UIPasteboard.general.string = item.translatedText
        })
        alert.addAction(UIAlertAction(title: "Copy Original", style: .default) { _ in
            UIPasteboard.general.string = item.originalText
        })
        alert.addAction(UIAlertAction(title: "Speak Translation (TTS)", style: .default) { [weak self] _ in
            guard let self else { return }
            self.speakText(item.translatedText, targetLanguage: self.options.targetLanguage)
            if !wasPaused { self.togglePause() }
        })
        alert.addAction(UIAlertAction(title: "Block Text ≥ \(String(format: "%.1f", max(1.0, pct - 0.2)))% (This Game)", style: .destructive) { [weak self] _ in
            guard let self else { return }
            let cutoff = max(1.0, pct - 0.2)
            OmniTranslateConfig.shared.updateCurrentAppOverride { ov in
                ov.maxTextHeightPercent = cutoff
            }
            self.isPaused = false
            self.scheduleTimers()
            self.triggerScanCycle(force: true)
        })
        alert.addAction(UIAlertAction(title: "Ignore Phrase (This Game)", style: .destructive) { [weak self] _ in
            guard let self else { return }
            OmniTranslateConfig.shared.updateCurrentAppOverride { ov in
                var list = ov.ignorePhrases ?? []
                if !list.contains(where: { $0.caseInsensitiveCompare(item.originalText) == .orderedSame }) {
                    list.append(item.originalText)
                }
                ov.ignorePhrases = list
            }
            self.isPaused = false
            self.scheduleTimers()
            self.triggerScanCycle(force: true)
        })
        alert.addAction(UIAlertAction(title: "Add Exclude Region Here", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.addExcludeRegionFromWindowRect(item.sourceRect.insetBy(dx: -6, dy: -6), in: bounds)
            self.isPaused = false
            self.scheduleTimers()
            self.triggerScanCycle(force: true)
        })
        alert.addAction(UIAlertAction(title: "Add to Game Glossary", style: .default) { [weak self] _ in
            self?.promptAddToGlossary(original: item.originalText, suggested: item.translatedText, key: item.normalizedKey)
        })
        alert.addAction(UIAlertAction(title: wasPaused ? "Close" : "Resume", style: .cancel) { [weak self] _ in
            if !wasPaused { self?.togglePause() }
        })
        hudVC.present(alert, animated: true)
    }

    private func promptAddToGlossary(original: String, suggested: String, key: String) {
        guard let hudVC = hudController else { return }
        let editor = UIAlertController(
            title: "Add Glossary Term",
            message: "Define exact translation for future frames (Original = Translation):",
            preferredStyle: .alert
        )
        editor.addTextField { tf in
            tf.text = "\(original.prefix(36)) = \(suggested.prefix(36))"
        }
        editor.addAction(UIAlertAction(title: "Save & Retranslate", style: .default) { [weak self] _ in
            guard let self else { return }
            let entry = editor.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !entry.isEmpty {
                let updated = self.gameGlossary.isEmpty ? entry : "\(self.gameGlossary)\n\(entry)"
                self.saveGlossary(updated)
                self.translationCache.removeValue(forKey: key)
                self.cacheOrder.removeAll { $0 == key }
                self.scheduleDiskCacheSave()
            }
            self.isPaused = false
            self.scheduleTimers()
            self.triggerScanCycle(force: true)
        })
        editor.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        hudVC.present(editor, animated: true)
    }

    private func presentHistoryLog() {
        guard let hudVC = hudController else { return }
        let recent = Array(sessionHistoryLog.suffix(25).reversed())
        let body: String
        if recent.isEmpty {
            body = "No translated lines recorded yet in this session."
        } else {
            body = recent.map { "• \($0.translated)\n  (\($0.original))" }.joined(separator: "\n\n")
        }
        let alert = UIAlertController(title: "Translation History (\(sessionHistoryLog.count))", message: body, preferredStyle: .alert)
        if !recent.isEmpty {
            alert.addAction(UIAlertAction(title: "Copy Latest 10", style: .default) { _ in
                UIPasteboard.general.string = recent.prefix(10).map(\.translated).joined(separator: "\n")
            })
            if sessionHistoryLog.count > 10 {
                alert.addAction(UIAlertAction(title: "Copy All (\(sessionHistoryLog.count))", style: .default) { [weak self] _ in
                    guard let self else { return }
                    UIPasteboard.general.string = self.sessionHistoryLog.map(\.translated).joined(separator: "\n")
                })
            }
            alert.addAction(UIAlertAction(title: "Clear Log", style: .destructive) { [weak self] _ in
                self?.sessionHistoryLog.removeAll()
            })
        }
        alert.addAction(UIAlertAction(title: "Close", style: .cancel))
        hudVC.present(alert, animated: true)
    }

    private func speakText(_ text: String, targetLanguage: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if speechSynthesizer.isSpeaking {
            speechSynthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: trimmed)
        let lower = targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let bcp47: String
        switch lower {
        case "vietnamese", "vi": bcp47 = "vi-VN"
        case "english", "en": bcp47 = "en-US"
        case "chinese", "zh", "zh-cn", "zh-hans": bcp47 = "zh-CN"
        case "japanese", "ja": bcp47 = "ja-JP"
        case "korean", "ko": bcp47 = "ko-KR"
        case "thai", "th": bcp47 = "th-TH"
        case "indonesian", "id": bcp47 = "id-ID"
        case "french", "fr": bcp47 = "fr-FR"
        case "german", "de": bcp47 = "de-DE"
        case "spanish", "es": bcp47 = "es-ES"
        case "russian", "ru": bcp47 = "ru-RU"
        case "portuguese", "pt": bcp47 = "pt-BR"
        default: bcp47 = "en-US"
        }
        utterance.voice = AVSpeechSynthesisVoice(language: bcp47)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        speechSynthesizer.speak(utterance)
    }

    private func addExcludeRegionFromWindowRect(_ rect: CGRect, in bounds: CGRect) {
        guard bounds.width > 1, bounds.height > 1 else { return }
        let clamped = rect.intersection(bounds)
        guard clamped.width >= 10, clamped.height >= 10 else { return }
        let norm = CGRect(
            x: clamped.minX / bounds.width,
            y: clamped.minY / bounds.height,
            width: clamped.width / bounds.width,
            height: clamped.height / bounds.height
        )
        options.excludeRegions.append(
            RealtimeRegionBox(name: "Exclude \(options.excludeRegions.count + 1)", normalizedRect: norm, enabled: true)
        )
        saveOptions()
    }

    private func addWatchRegionFromWindowRect(_ rect: CGRect, in bounds: CGRect) {
        guard bounds.width > 1, bounds.height > 1 else { return }
        let clamped = rect.intersection(bounds)
        guard clamped.width >= 10, clamped.height >= 10 else { return }
        let norm = CGRect(
            x: clamped.minX / bounds.width,
            y: clamped.minY / bounds.height,
            width: clamped.width / bounds.width,
            height: clamped.height / bounds.height
        )
        options.watchRegions.append(
            RealtimeRegionBox(name: "Watch \(options.watchRegions.count + 1)", normalizedRect: norm, enabled: true)
        )
        saveOptions()
    }

    private func presentRegionManager(in window: UIWindow) {
        guard !isSelectingRegion else { return }
        isSelectingRegion = true
        let wasPaused = isPaused
        stopTimers()
        hudController?.setHUDHiddenForRegionPick(true)

        let managerVC = RealtimeRegionManagerViewController(
            sourceWindow: window,
            watchRegions: options.watchRegions,
            excludeRegions: options.excludeRegions
        ) { [weak self] newWatch, newExclude in
            guard let self else { return }
            self.isSelectingRegion = false
            self.hudController?.setHUDHiddenForRegionPick(false)
            if let newWatch, let newExclude {
                self.options.watchRegions = newWatch
                self.options.excludeRegions = newExclude
                self.saveOptions()
                self.clearDisplayedItemsImmediately()
                self.lastFrameSignature = nil
                self.lastWatchdogSignature = nil
                self.lastSubmittedKeys = []
            }
            self.hudController?.updateState(
                isPaused: self.isPaused,
                isTranslating: self.isCycleInFlight,
                isComparingOriginal: self.isCompareOriginal,
                options: self.options,
                glossary: self.gameGlossary
            )
            if self.isActive && !wasPaused {
                self.scheduleTimers()
                self.triggerScanCycle(force: true)
            }
        }

        let pickerWin: UIWindow
        if let scene = window.windowScene {
            pickerWin = UIWindow(windowScene: scene)
        } else {
            pickerWin = UIWindow(frame: window.bounds)
        }
        pickerWin.frame = window.bounds
        pickerWin.backgroundColor = .clear
        pickerWin.isOpaque = false
        pickerWin.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.statusBar.rawValue + 60)
        pickerWin.rootViewController = managerVC
        pickerWin.makeKeyAndVisible()
        managerVC.ownedWindow = pickerWin
    }

    private func presentOCRInspector(in window: UIWindow) {
        guard !isSelectingRegion else { return }
        isSelectingRegion = true
        let wasPaused = isPaused
        stopTimers()
        hudController?.setHUDHiddenForRegionPick(true)

        let launchInspector: ([DetectedScreenTextBlock]) -> Void = { [weak self] blocks in
            guard let self else { return }
            let inspectorVC = RealtimeOCRInspectorViewController(
                sourceWindow: window,
                blocks: blocks,
                windowBounds: window.bounds,
                options: self.options
            ) { [weak self] updatedOptions, shouldRescan in
                guard let self else { return }
                self.isSelectingRegion = false
                self.hudController?.setHUDHiddenForRegionPick(false)
                if let updatedOptions {
                    self.options = updatedOptions
                    self.saveOptions()
                }
                self.hudController?.updateState(
                    isPaused: self.isPaused,
                    isTranslating: self.isCycleInFlight,
                    isComparingOriginal: self.isCompareOriginal,
                    options: self.options,
                    glossary: self.gameGlossary
                )
                if self.isActive && !wasPaused {
                    self.scheduleTimers()
                    if shouldRescan {
                        self.lastFrameSignature = nil
                        self.lastSubmittedKeys = []
                        self.triggerScanCycle(force: true)
                    }
                }
            }

            let win: UIWindow
            if let scene = window.windowScene {
                win = UIWindow(windowScene: scene)
            } else {
                win = UIWindow(frame: window.bounds)
            }
            win.frame = window.bounds
            win.backgroundColor = .clear
            win.isOpaque = false
            win.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.statusBar.rawValue + 62)
            win.rootViewController = inspectorVC
            win.makeKeyAndVisible()
            inspectorVC.ownedWindow = win
        }

        if !lastRawDetections.isEmpty {
            launchInspector(lastRawDetections)
            return
        }

        guard let snap = ScreenTextScanner.captureFastSnapshot(of: window, scale: 1.0) else {
            launchInspector([])
            return
        }
        let eff = OmniTranslateConfig.shared.effectiveSettings()
        let watchRects = options.activeWatchRects(in: window.bounds)
        ScreenTextScanner.recognizeText(
            in: snap,
            windowBounds: window.bounds,
            regionsInWindow: watchRects,
            preferredLanguages: eff.ocrPreferredLanguages,
            tightParagraphMerge: true,
            ocrEngine: eff.ocrEngine,
            sourceWindow: window
        ) { [weak self] blocks in
            guard let self, self.isActive else {
                self?.isSelectingRegion = false
                return
            }
            self.lastRawDetections = blocks
            launchInspector(blocks)
        }
    }

    // MARK: - Scan Timers & Fast Scene-Cut Motion Watchdog

    private func stopTimers() {
        scanTimer?.invalidate()
        scanTimer = nil
        motionWatchdogTimer?.invalidate()
        motionWatchdogTimer = nil
    }

    private func scheduleTimers() {
        stopTimers()
        let interval = max(0.45, min(3.5, options.intervalSeconds))
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self, self.isActive, !self.isPaused, !self.isSelectingRegion, !self.autoPausedBySystem else { return }
            self.triggerScanCycle(force: false)
        }
        timer.tolerance = min(0.15, interval * 0.15)
        scanTimer = timer

        // Lightweight 0.68s watchdog at 0.45x scale (only needed when scan interval > 0.75s)
        if options.instantClearOnChange && interval > 0.75 {
            let wd = Timer.scheduledTimer(withTimeInterval: 0.68, repeats: true) { [weak self] _ in
                self?.runFastMotionWatchdog()
            }
            wd.tolerance = 0.14
            motionWatchdogTimer = wd
        }
    }

    private func runFastMotionWatchdog() {
        guard isActive, !isPaused, !isSelectingRegion, !autoPausedBySystem, !isUIHiddenTemporarily,
              hudController?.presentedViewController == nil,
              options.instantClearOnChange, (!currentItems.isEmpty || isCycleInFlight),
              Date().timeIntervalSince(lastOCRExecutedAt) >= 0.35,
              UIApplication.shared.applicationState == .active,
              let win = sourceWindow,
              let snapshot = ScreenTextScanner.captureFastSnapshot(of: win, scale: 0.45, avoidMainThreadStall: true),
              let cgImage = snapshot.cgImage
        else { return }

        let watchUnion = options.unionActiveWatchRect(in: win.bounds)
        guard let sig = Self.computeFrameSignature(of: cgImage, windowBounds: win.bounds, regionInWindow: watchUnion) else { return }
        defer { lastWatchdogSignature = sig }

        let eff = OmniTranslateConfig.shared.effectiveSettings()
        let clearThreshold = max(2.2, eff.sceneCutClearThreshold)
        if let ref = lastFrameSignature ?? lastWatchdogSignature {
            let mad = Self.meanAbsoluteDiff(ref, sig)
            if mad >= clearThreshold {
                clearDisplayedItemsImmediately()
                if isCycleInFlight {
                    // Supersede stale in-flight translation immediately so old dialogue never flashes on new scene
                    activeSessionToken = UUID()
                    isCycleInFlight = false
                }
                lastFrameSignature = nil
                triggerScanCycle(force: true)
            }
        }
    }

    // MARK: - Scan Cycle (Apple Vision OCR OR Direct Vision AI)

    private func triggerScanCycle(force: Bool) {
        guard isActive, !isSelectingRegion, !isUIHiddenTemporarily,
              hudController?.presentedViewController == nil,
              let win = sourceWindow
        else { return }

        let now = Date()
        if isCycleInFlight {
            if now.timeIntervalSince(cycleStartedAt) > 25.0 {
                // Recover cleanly if a prior network/OCR request hung unexpectedly
                isCycleInFlight = false
                activeSessionToken = UUID()
            } else {
                return
            }
        }

        if let hudWin = hudWindow, hudWin.bounds.size != win.bounds.size {
            hudWin.frame = win.bounds
        }

        guard let snapshot = ScreenTextScanner.captureFastSnapshot(of: win, scale: force ? 1.0 : 0.78, avoidMainThreadStall: !force),
              let cgImage = snapshot.cgImage
        else { return }

        let eff = OmniTranslateConfig.shared.effectiveSettings()
        let watchRects = options.activeWatchRects(in: win.bounds)
        let watchUnion = options.unionActiveWatchRect(in: win.bounds)
        let sig = Self.computeFrameSignature(of: cgImage, windowBounds: win.bounds, regionInWindow: watchUnion)
        let madLimit = max(0.5, min(8.0, eff.madThreshold))

        if !force,
           let prevSig = lastFrameSignature,
           let sig,
           now.timeIntervalSince(lastOCRExecutedAt) < 2.6
        {
            let mad = Self.meanAbsoluteDiff(prevSig, sig)
            if mad < madLimit {
                return
            }
            if options.instantClearOnChange && mad >= max(2.2, eff.sceneCutClearThreshold) {
                clearDisplayedItemsImmediately()
            }
        }

        lastFrameSignature = sig
        lastWatchdogSignature = sig
        lastOCRExecutedAt = now
        cycleStartedAt = now
        isCycleInFlight = true
        let token = activeSessionToken

        if eff.recognitionMode == .visionAIDirect {
            runDirectVisionAICycle(
                snapshot: snapshot,
                windowBounds: win.bounds,
                watchRect: watchUnion,
                settings: eff,
                token: token
            )
            return
        }

        ScreenTextScanner.recognizeText(
            in: snapshot,
            windowBounds: win.bounds,
            regionsInWindow: watchRects,
            preferredLanguages: eff.ocrPreferredLanguages,
            tightParagraphMerge: true,
            ocrEngine: eff.ocrEngine,
            sourceWindow: win
        ) { [weak self] rawBlocks in
            guard let self, self.isActive, self.activeSessionToken == token else { return }
            self.lastRawDetections = rawBlocks

            if rawBlocks.isEmpty && eff.recognitionMode == .hybridVision {
                self.runDirectVisionAICycle(
                    snapshot: snapshot,
                    windowBounds: win.bounds,
                    watchRect: watchUnion,
                    settings: eff,
                    token: token
                )
                return
            }
            self.handleRecognizedBlocks(rawBlocks, snapshot: snapshot, windowBounds: win.bounds, force: force, token: token)
        }
    }

    private func runDirectVisionAICycle(
        snapshot: UIImage,
        windowBounds: CGRect,
        watchRect: CGRect?,
        settings: OmniTranslateSettings,
        token: UUID
    ) {
        let targetArea = watchRect ?? windowBounds
        let croppedImg: UIImage
        if let watchRect, let sub = Self.cropImage(snapshot, regionInWindow: watchRect, windowBounds: windowBounds) {
            croppedImg = sub
        } else {
            croppedImg = snapshot
        }

        guard let jpeg = croppedImg.jpegData(compressionQuality: 0.72) else {
            isCycleInFlight = false
            return
        }

        hudController?.updateState(isPaused: isPaused, isTranslating: true, isComparingOriginal: isCompareOriginal, options: options, glossary: gameGlossary)
        let targetLang = options.targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveLang = targetLang.isEmpty ? "Vietnamese" : targetLang

        OmniTranslateClient.visionTranslateScreen(
            imageJPEGData: jpeg,
            targetLanguage: effectiveLang,
            glossary: gameGlossary,
            recentHistory: recentDialogueHistory,
            settings: settings
        ) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.isActive else { return }
                let curLang = self.options.targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
                let sameLanguage = (curLang.isEmpty ? "Vietnamese" : curLang) == effectiveLang
                let isCurrentCycle = (self.activeSessionToken == token)

                switch result {
                case let .success(detections):
                    let excludeRects = self.options.activeExcludeRects(in: windowBounds)
                    let activeWatches = self.options.activeWatchRects(in: windowBounds)
                    var matchedBlocks: [(block: DetectedScreenTextBlock, translated: String)] = []

                    for det in detections {
                        let winRect = CGRect(
                            x: targetArea.minX + det.normalizedRect.minX * targetArea.width,
                            y: targetArea.minY + det.normalizedRect.minY * targetArea.height,
                            width: max(48, det.normalizedRect.width * targetArea.width),
                            height: max(22, det.normalizedRect.height * targetArea.height)
                        ).intersection(windowBounds)

                        if Self.isRectInsideAnyExclude(winRect, excludeRects: excludeRects) {
                            continue
                        }
                        if !activeWatches.isEmpty && !Self.isRectInsideAnyWatch(winRect, watchRects: activeWatches) {
                            continue
                        }
                        let blk = DetectedScreenTextBlock(
                            text: det.originalText,
                            rectInWindow: winRect,
                            sourceView: nil,
                            sourceKind: .ocr,
                            confidence: 1.0,
                            lineCount: max(1, det.originalText.components(separatedBy: .newlines).count)
                        )
                        if det.originalText != "(Vision AI)" {
                            guard Self.shouldKeepBlock(blk, windowBounds: windowBounds, ignorePureNumbers: self.options.ignorePureNumbers, settings: settings) else {
                                continue
                            }
                            if sameLanguage {
                                let key = Self.normalizeCacheKey(det.originalText)
                                self.storeCache(key: key, value: det.translatedText)
                            }
                        }
                        if isCurrentCycle {
                            self.recordHistory(original: det.originalText, translated: det.translatedText)
                            matchedBlocks.append((blk, det.translatedText))
                        }
                    }

                    guard isCurrentCycle else { return }
                    self.buildDisplayItemsAsync(
                        fromPairs: matchedBlocks,
                        snapshot: snapshot,
                        windowBounds: windowBounds,
                        settings: settings
                    ) { [weak self] laidOut in
                        guard let self, self.isActive, self.activeSessionToken == token else { return }
                        self.isCycleInFlight = false
                        self.currentItems = laidOut
                        self.hudController?.render(items: self.isCompareOriginal ? [] : laidOut, options: self.options, settings: settings)
                        self.hudController?.updateState(isPaused: self.isPaused, isTranslating: false, isComparingOriginal: self.isCompareOriginal, options: self.options, glossary: self.gameGlossary)
                    }

                case let .failure(err):
                    guard isCurrentCycle else { return }
                    self.isCycleInFlight = false
                    self.hudController?.showErrorBanner(err.localizedDescription)
                    self.hudController?.updateState(isPaused: self.isPaused, isTranslating: false, isComparingOriginal: self.isCompareOriginal, options: self.options, glossary: self.gameGlossary)
                }
            }
        }
    }

    private func handleRecognizedBlocks(
        _ rawBlocks: [DetectedScreenTextBlock],
        snapshot: UIImage,
        windowBounds: CGRect,
        force: Bool,
        token: UUID
    ) {
        let cfg = OmniTranslateConfig.shared.effectiveSettings()
        let excludeRects = options.activeExcludeRects(in: windowBounds)
        let activeWatches = options.activeWatchRects(in: windowBounds)

        let filtered = rawBlocks.filter { block in
            if Self.isRectInsideAnyExclude(block.rectInWindow, excludeRects: excludeRects) {
                return false
            }
            if !activeWatches.isEmpty && !Self.isRectInsideAnyWatch(block.rectInWindow, watchRects: activeWatches) {
                return false
            }
            return Self.shouldKeepBlock(
                block,
                windowBounds: windowBounds,
                ignorePureNumbers: options.ignorePureNumbers,
                settings: cfg
            )
        }

        guard !filtered.isEmpty else {
            isCycleInFlight = false
            clearDisplayedItemsImmediately()
            lastSubmittedKeys.removeAll()
            hudController?.updateState(isPaused: isPaused, isTranslating: false, isComparingOriginal: isCompareOriginal, options: options, glossary: gameGlossary)
            if force && !hasShownEmptyScreenHint {
                hasShownEmptyScreenHint = true
                if rawBlocks.isEmpty {
                    hudController?.showStatusToast("Auto Translate ON · No text on screen yet", isError: false)
                } else {
                    hudController?.showStatusToast("Detected \(rawBlocks.count) text(s) filtered by min/max size or Watch Region", isError: false)
                }
            }
            return
        }
        hasShownEmptyScreenHint = true

        let limited = Array(filtered.prefix(18))
        let newKeys = limited.map { Self.normalizeCacheKey($0.text) }

        if options.instantClearOnChange {
            pruneStaleDisplayedItems(matching: limited)
        }

        if !force && Self.blockSetsAreEquivalent(lastSubmittedKeys, newKeys) && !currentItems.isEmpty {
            isCycleInFlight = false
            hudController?.updateState(isPaused: isPaused, isTranslating: false, isComparingOriginal: isCompareOriginal, options: options, glossary: gameGlossary)
            return
        }

        // Typewriter / rolling dialogue stabilization debounce
        let combinedSig = newKeys.joined(separator: "|")
        var bypassTypewriterPrefixHold = false
        if !force && cfg.typewriterDebounceEnabled && !pendingTypewriterSignature.isEmpty {
            let isGrowing = combinedSig.count > pendingTypewriterSignature.count && combinedSig.hasPrefix(pendingTypewriterSignature)
            if isGrowing {
                pendingTypewriterSignature = combinedSig
                isCycleInFlight = false
                typewriterDebounceWork?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    self?.pendingTypewriterSignature = ""
                    self?.triggerScanCycle(force: true)
                }
                typewriterDebounceWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.38, execute: work)
                return
            } else if combinedSig == pendingTypewriterSignature {
                // Text stopped growing across 2 consecutive frames -> translate immediately!
                bypassTypewriterPrefixHold = true
            }
        }

        if !force && !bypassTypewriterPrefixHold && cfg.typewriterDebounceEnabled && !lastSubmittedKeys.isEmpty {
            let prevJoined = lastSubmittedKeys.joined(separator: "|")
            if combinedSig.count > prevJoined.count + 1 && combinedSig.hasPrefix(prevJoined) {
                pendingTypewriterSignature = combinedSig
                isCycleInFlight = false
                typewriterDebounceWork?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    self?.pendingTypewriterSignature = ""
                    self?.triggerScanCycle(force: true)
                }
                typewriterDebounceWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.38, execute: work)
                return
            }
        }
        pendingTypewriterSignature = ""
        typewriterDebounceWork?.cancel()

        lastSubmittedKeys = newKeys

        var uncachedIndices: [Int] = []
        for (idx, key) in newKeys.enumerated() {
            if lookupCache(key) == nil {
                uncachedIndices.append(idx)
            }
        }

        if uncachedIndices.isEmpty {
            buildDisplayItemsAsync(from: limited, snapshot: snapshot, windowBounds: windowBounds, settings: cfg) { [weak self] built in
                guard let self, self.isActive, self.activeSessionToken == token else { return }
                self.isCycleInFlight = false
                self.currentItems = built
                self.hudController?.render(items: self.isCompareOriginal ? [] : built, options: self.options, settings: cfg)
                self.hudController?.updateState(isPaused: self.isPaused, isTranslating: false, isComparingOriginal: self.isCompareOriginal, options: self.options, glossary: self.gameGlossary)
            }
            return
        }

        // Show already-cached blocks immediately while uncached new blocks wait for API
        buildDisplayItemsAsync(from: limited, snapshot: snapshot, windowBounds: windowBounds, settings: cfg) { [weak self] partialCached in
            guard let self, self.isActive, self.activeSessionToken == token else { return }
            self.currentItems = partialCached
            self.hudController?.render(items: self.isCompareOriginal ? [] : partialCached, options: self.options, settings: cfg)
            self.hudController?.updateState(isPaused: self.isPaused, isTranslating: true, isComparingOriginal: self.isCompareOriginal, options: self.options, glossary: self.gameGlossary)
        }

        let uncachedBlocks = uncachedIndices.map { limited[$0] }
        let numberedInput = uncachedBlocks.enumerated().map { idx, blk in
            "[\(idx + 1)] \(Self.joinOCRBlockLinesForTranslation(blk.text))"
        }.joined(separator: "\n")

        let targetLang = options.targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveLang = targetLang.isEmpty ? "Vietnamese" : targetLang
        let sysPrompt = OmniTranslateClient.buildGameSystemPrompt(
            targetLanguage: effectiveLang,
            glossary: gameGlossary,
            recentHistory: recentDialogueHistory,
            settings: cfg,
            numberedBatch: true
        )

        OmniTranslateClient.chatCompletion(
            systemPrompt: sysPrompt,
            userPrompt: numberedInput,
            targetLanguageForFreeFallback: effectiveLang,
            settings: cfg
        ) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.isActive else { return }
                let curLang = self.options.targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
                let sameLanguage = (curLang.isEmpty ? "Vietnamese" : curLang) == effectiveLang
                let isCurrentCycle = (self.activeSessionToken == token)

                switch result {
                case let .success(raw):
                    let parsed = Self.parseNumberedTranslations(raw, expectedCount: uncachedBlocks.count)
                    if sameLanguage {
                        for (localIdx, blk) in uncachedBlocks.enumerated() {
                            if let translated = parsed[localIdx], !translated.isEmpty {
                                let key = Self.normalizeCacheKey(blk.text)
                                self.storeCache(key: key, value: translated)
                                if isCurrentCycle {
                                    self.recordHistory(original: blk.text, translated: translated)
                                }
                            }
                        }
                    }
                    guard isCurrentCycle else { return }
                    self.buildDisplayItemsAsync(from: limited, snapshot: snapshot, windowBounds: windowBounds, settings: cfg) { [weak self] finalItems in
                        guard let self, self.isActive, self.activeSessionToken == token else { return }
                        self.isCycleInFlight = false
                        self.currentItems = finalItems
                        self.hudController?.render(items: self.isCompareOriginal ? [] : finalItems, options: self.options, settings: cfg)
                        self.hudController?.updateState(isPaused: self.isPaused, isTranslating: false, isComparingOriginal: self.isCompareOriginal, options: self.options, glossary: self.gameGlossary)
                    }

                case let .failure(err):
                    guard isCurrentCycle else { return }
                    self.isCycleInFlight = false
                    self.hudController?.showErrorBanner(err.localizedDescription)
                    self.hudController?.updateState(isPaused: self.isPaused, isTranslating: false, isComparingOriginal: self.isCompareOriginal, options: self.options, glossary: self.gameGlossary)
                }
            }
        }
    }

    private func recordHistory(original: String, translated: String) {
        let cleanOrig = original.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTrans = translated.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanOrig.isEmpty, !cleanTrans.isEmpty else { return }
        if recentDialogueHistory.last?.original != cleanOrig {
            recentDialogueHistory.append((cleanOrig, cleanTrans))
            if recentDialogueHistory.count > 10 {
                recentDialogueHistory.removeFirst(recentDialogueHistory.count - 10)
            }
        }
        if sessionHistoryLog.last?.original != cleanOrig {
            sessionHistoryLog.append(TranslationHistoryEntry(timestamp: Date(), original: cleanOrig, translated: cleanTrans))
            if sessionHistoryLog.count > 150 {
                sessionHistoryLog.removeFirst(sessionHistoryLog.count - 150)
            }
        }
    }

    private func relayoutCurrentItems() {
        let cfg = OmniTranslateConfig.shared.effectiveSettings()
        guard !currentItems.isEmpty, let win = sourceWindow else {
            hudController?.render(items: [], options: options, settings: cfg)
            return
        }
        let recomputed = Self.solveTightNonOverlappingLayout(
            rawItems: currentItems,
            bounds: win.bounds,
            safeInsets: win.safeAreaInsets,
            options: options,
            settings: cfg
        )
        currentItems = recomputed
        hudController?.render(items: isCompareOriginal ? [] : recomputed, options: options, settings: cfg)
    }

    /// Runs SeamlessInpainter off the Main Thread for uncached rects, then solves layout cleanly on Main Thread.
    private func buildDisplayItemsAsync(
        from blocks: [DetectedScreenTextBlock],
        snapshot: UIImage,
        windowBounds: CGRect,
        settings: OmniTranslateSettings,
        completion: @escaping ([LiveTranslatedItem]) -> Void
    ) {
        var pairs: [(block: DetectedScreenTextBlock, translated: String)] = []
        pairs.reserveCapacity(blocks.count)
        for blk in blocks {
            let key = Self.normalizeCacheKey(blk.text)
            guard let translated = lookupCache(key), !translated.isEmpty else { continue }
            if Self.normalizeCacheKey(translated) == key {
                // Source line is already in target language: keep cached to avoid re-querying, skip covering crisp native UI
                continue
            }
            pairs.append((blk, translated))
        }
        buildDisplayItemsAsync(fromPairs: pairs, snapshot: snapshot, windowBounds: windowBounds, settings: settings, completion: completion)
    }

    private func buildDisplayItemsAsync(
        fromPairs pairs: [(block: DetectedScreenTextBlock, translated: String)],
        snapshot: UIImage,
        windowBounds: CGRect,
        settings: OmniTranslateSettings,
        completion: @escaping ([LiveTranslatedItem]) -> Void
    ) {
        let currentOpts = options
        var resolvedPairs: [(block: DetectedScreenTextBlock, key: String, styleKey: String, translated: String, cachedStyle: CachedRegionStyle?)] = []
        resolvedPairs.reserveCapacity(pairs.count)
        for pair in pairs {
            let key = Self.normalizeCacheKey(pair.block.text)
            let sKey = Self.makeStyleCacheKey(
                key: key,
                rect: pair.block.rectInWindow,
                windowBounds: windowBounds,
                options: currentOpts,
                settings: settings
            )
            resolvedPairs.append((pair.block, key, sKey, pair.translated, styleCache[sKey]))
        }

        let safeInsets = sourceWindow?.safeAreaInsets ?? .zero

        if resolvedPairs.allSatisfy({ $0.cachedStyle != nil }) {
            let rawItems = resolvedPairs.compactMap { pair -> LiveTranslatedItem? in
                guard let style = pair.cachedStyle else { return nil }
                return Self.assembleLiveItem(
                    original: pair.block.text,
                    key: pair.key,
                    rectInWindow: pair.block.rectInWindow,
                    translated: pair.translated,
                    style: style,
                    windowBounds: windowBounds,
                    settings: settings
                )
            }
            let laidOut = Self.solveTightNonOverlappingLayout(
                rawItems: rawItems,
                bounds: windowBounds,
                safeInsets: safeInsets,
                options: currentOpts,
                settings: settings
            )
            completion(laidOut)
            return
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var computedStyles = [(sKey: String, style: CachedRegionStyle)?](repeating: nil, count: resolvedPairs.count)
            let writeLock = NSLock()
            let uncachedCount = resolvedPairs.reduce(0) { $0 + ($1.cachedStyle == nil ? 1 : 0) }

            if uncachedCount >= 2 {
                DispatchQueue.concurrentPerform(iterations: resolvedPairs.count) { idx in
                    let pair = resolvedPairs[idx]
                    let entry: (sKey: String, style: CachedRegionStyle)
                    if let cached = pair.cachedStyle {
                        entry = ("", cached)
                    } else {
                        let computed = Self.computeRegionStyle(
                            rectInWindow: pair.block.rectInWindow,
                            snapshot: snapshot,
                            windowBounds: windowBounds,
                            options: currentOpts,
                            settings: settings
                        )
                        entry = (pair.styleKey, computed)
                    }
                    writeLock.lock()
                    computedStyles[idx] = entry
                    writeLock.unlock()
                }
            } else {
                for (idx, pair) in resolvedPairs.enumerated() {
                    if let cached = pair.cachedStyle {
                        computedStyles[idx] = ("", cached)
                    } else {
                        let computed = Self.computeRegionStyle(
                            rectInWindow: pair.block.rectInWindow,
                            snapshot: snapshot,
                            windowBounds: windowBounds,
                            options: currentOpts,
                            settings: settings
                        )
                        computedStyles[idx] = (pair.styleKey, computed)
                    }
                }
            }

            let finalized = computedStyles.compactMap { $0 }
            DispatchQueue.main.async {
                if let self {
                    for (sKey, st) in finalized where !sKey.isEmpty {
                        self.storeStyleCache(key: sKey, style: st)
                    }
                }
                let rawItems: [LiveTranslatedItem] = zip(resolvedPairs, finalized).map { pair, st in
                    Self.assembleLiveItem(
                        original: pair.block.text,
                        key: pair.key,
                        rectInWindow: pair.block.rectInWindow,
                        translated: pair.translated,
                        style: st.style,
                        windowBounds: windowBounds,
                        settings: settings
                    )
                }

                let laidOut = Self.solveTightNonOverlappingLayout(
                    rawItems: rawItems,
                    bounds: windowBounds,
                    safeInsets: safeInsets,
                    options: currentOpts,
                    settings: settings
                )
                completion(laidOut)
            }
        }
    }

    private static func makeStyleCacheKey(
        key: String,
        rect: CGRect,
        windowBounds: CGRect,
        options: RealtimeTranslateOptions,
        settings: OmniTranslateSettings
    ) -> String {
        "\(key)|\(Int(round(rect.minX / 4)))_\(Int(round(rect.minY / 4)))_\(Int(round(rect.width / 4)))_\(Int(round(rect.height / 4)))|\(Int(windowBounds.width))x\(Int(windowBounds.height))|\(options.bgStyleRaw)|\(Int(round(options.overlayAlpha * 20)))|\(Int(round(options.textAlpha * 20)))|\(options.matchOriginalInk ? 1 : 0)|\(settings.textColorMode.rawValue)|\(settings.customBgColorHex)|\(settings.customTextColorHex)|\(settings.strokeMode.rawValue)|\(settings.strokeColorHex)"
    }

    private func storeStyleCache(key: String, style: CachedRegionStyle) {
        if styleCache[key] != nil {
            if styleCacheOrder.last != key {
                styleCacheOrder.removeAll { $0 == key }
                styleCacheOrder.append(key)
            }
        } else {
            styleCacheOrder.append(key)
        }
        styleCache[key] = style
        while styleCacheOrder.count > maxStyleCacheEntries {
            let old = styleCacheOrder.removeFirst()
            styleCache.removeValue(forKey: old)
        }
    }

    private static func computeRegionStyle(
        rectInWindow: CGRect,
        snapshot: UIImage,
        windowBounds: CGRect,
        options: RealtimeTranslateOptions,
        settings: OmniTranslateSettings
    ) -> CachedRegionStyle {
        let matchInk = options.matchOriginalInk && settings.textColorMode != .custom
        let sampled = SeamlessInpainter.analyzeAndInpaint(
            in: snapshot,
            rectInWindow: rectInWindow,
            windowBounds: windowBounds,
            matchOriginalInk: matchInk,
            generatePatch: options.bgStyle == .seamlessInpaint
        )

        let bgAlpha = CGFloat(max(0.0, min(1.0, options.overlayAlpha)))
        let textAlpha = CGFloat(max(0.15, min(1.0, options.textAlpha)))

        let topBg: UIColor
        let bottomBg: UIColor
        let patch: UIImage?

        switch options.bgStyle {
        case .transparentOutline:
            topBg = .clear
            bottomBg = .clear
            patch = nil
        case .darkGlass:
            topBg = UIColor(red: 0.05, green: 0.06, blue: 0.09, alpha: bgAlpha)
            bottomBg = topBg
            patch = nil
        case .customColor:
            let custom = (UIColor(otHex: settings.customBgColorHex) ?? .black).withAlphaComponent(bgAlpha)
            topBg = custom
            bottomBg = custom
            patch = nil
        case .adaptiveGradient:
            topBg = sampled.topBg.withAlphaComponent(bgAlpha)
            bottomBg = sampled.bottomBg.withAlphaComponent(bgAlpha)
            patch = nil
        case .seamlessInpaint:
            topBg = sampled.topBg.withAlphaComponent(bgAlpha)
            bottomBg = sampled.bottomBg.withAlphaComponent(bgAlpha)
            patch = sampled.inpaintedPatch
        }

        let fg: UIColor
        switch settings.textColorMode {
        case .custom:
            fg = (UIColor(otHex: settings.customTextColorHex) ?? .white).withAlphaComponent(textAlpha)
        case .autoContrast:
            let refBg: UIColor = options.bgStyle == .transparentOutline ? sampled.primaryBg : topBg
            let contrastFg = SeamlessInpainter.contrastRatio(refBg, .white) >= SeamlessInpainter.contrastRatio(refBg, .black) ? UIColor.white : UIColor.black
            fg = contrastFg.withAlphaComponent(textAlpha)
        case .autoOriginalInk:
            if options.bgStyle == .darkGlass {
                fg = UIColor.white.withAlphaComponent(textAlpha)
            } else {
                fg = sampled.textColor.withAlphaComponent(textAlpha)
            }
        }

        let strokeColor = UIColor(otHex: settings.strokeColorHex) ?? sampled.strokeColor
        let needsStroke: Bool
        switch settings.strokeMode {
        case .alwaysOn: needsStroke = true
        case .off: needsStroke = false
        case .auto: needsStroke = sampled.needsStroke || options.bgStyle == .transparentOutline
        }

        return CachedRegionStyle(
            topBg: topBg,
            bottomBg: bottomBg,
            fg: fg,
            needsStroke: needsStroke,
            strokeColor: strokeColor,
            patch: patch
        )
    }

    private static func assembleLiveItem(
        original: String,
        key: String,
        rectInWindow: CGRect,
        translated: String,
        style: CachedRegionStyle,
        windowBounds: CGRect,
        settings: OmniTranslateSettings
    ) -> LiveTranslatedItem {
        let isCentered = rectInWindow.width < windowBounds.width * 0.72
            && abs(rectInWindow.midX - windowBounds.midX) <= 28
        return LiveTranslatedItem(
            originalText: original,
            normalizedKey: key,
            sourceRect: rectInWindow,
            displayRect: rectInWindow,
            translatedText: translated,
            fontSize: 14.0,
            textAlignment: isCentered ? .center : .left,
            topBgColor: style.topBg,
            bottomBgColor: style.bottomBg,
            fgColor: style.fg,
            needsStroke: style.needsStroke,
            strokeColor: style.strokeColor,
            strokeWidth: CGFloat(max(0.8, min(5.0, settings.strokeWidth))),
            inpaintedPatch: style.patch
        )
    }

    // MARK: - Tight-Fit, Size-Matched & Non-Overlapping Collision Solver

    private static func solveTightNonOverlappingLayout(
        rawItems: [LiveTranslatedItem],
        bounds: CGRect,
        safeInsets: UIEdgeInsets,
        options: RealtimeTranslateOptions,
        settings: OmniTranslateSettings
    ) -> [LiveTranslatedItem] {
        guard !rawItems.isEmpty, bounds.width > 40, bounds.height > 40 else { return [] }

        let safeRect = CGRect(
            x: max(6, safeInsets.left + 6),
            y: max(8, safeInsets.top + 8),
            width: max(60, bounds.width - max(12, safeInsets.left + safeInsets.right + 12)),
            height: max(80, bounds.height - max(16, safeInsets.top + safeInsets.bottom + 16))
        )

        let sorted = rawItems.sorted {
            if abs($0.sourceRect.minY - $1.sourceRect.minY) > 10 {
                return $0.sourceRect.minY < $1.sourceRect.minY
            }
            return $0.sourceRect.minX < $1.sourceRect.minX
        }

        var placed: [LiveTranslatedItem] = []
        let minGap: CGFloat = 3.0
        let pad = CGFloat(max(1, min(12, settings.boxPadding)))

        for var item in sorted {
            let lineCount = max(1, item.originalText.components(separatedBy: .newlines).count)
            let estLineH = item.sourceRect.height / CGFloat(lineCount)
            let scale = CGFloat(max(0.70, min(2.20, options.fontScale)))
            let startingFont: CGFloat
            if settings.fontSizeMode == .fixed {
                startingFont = CGFloat(max(9.0, min(48.0, settings.fixedFontSize)))
            } else {
                startingFont = min(64.0, max(11.0, estLineH * 0.84)) * scale
            }

            // Preserve original column width for multi-line paragraphs; allow balanced expansion for 1-line UI/headers
            let maxAllowedW: CGFloat
            if lineCount >= 2 {
                maxAllowedW = min(safeRect.width, max(item.sourceRect.width * 1.16, min(safeRect.width * 0.88, item.sourceRect.width + 44)))
            } else {
                let extraW: CGFloat = estLineH >= 22 ? 120.0 : 64.0
                let widthFactor: CGFloat = estLineH >= 22 ? 1.55 : 1.35
                maxAllowedW = min(safeRect.width, max(item.sourceRect.width + extraW, min(safeRect.width * 0.86, item.sourceRect.width * widthFactor)))
            }
            let maxAllowedH = max(item.sourceRect.height * 1.48, estLineH * 2.2)

            let (fitSize, chosenFont) = measureTightBox(
                text: item.translatedText,
                preferredWidth: max(item.sourceRect.width, 36),
                maxWidth: maxAllowedW,
                maxPreferredHeight: maxAllowedH,
                startingFontSize: startingFont,
                minFontFloor: max(9.5, min(startingFont, estLineH * 0.56)),
                fixedMode: settings.fontSizeMode == .fixed,
                padding: pad,
                needsStroke: item.needsStroke,
                settings: settings
            )

            // Any background-filled mode must completely cover the original source text bounds
            let mustCoverSource = (options.bgStyle != .transparentOutline)
            let boxW = mustCoverSource
                ? min(safeRect.width, max(item.sourceRect.width + 4, fitSize.width))
                : min(safeRect.width, max(fitSize.width, 28))
            let boxH = mustCoverSource
                ? min(safeRect.height * 0.52, max(item.sourceRect.height + 2, fitSize.height))
                : min(safeRect.height * 0.52, max(fitSize.height, 18))

            let desiredX: CGFloat
            if item.textAlignment == .center && boxW > item.sourceRect.width {
                desiredX = item.sourceRect.midX - boxW * 0.5
            } else {
                desiredX = item.sourceRect.minX
            }
            let desiredY: CGFloat = (lineCount == 1 && boxH > item.sourceRect.height)
                ? (item.sourceRect.midY - boxH * 0.5)
                : item.sourceRect.minY

            let clampedX = max(safeRect.minX, min(safeRect.maxX - boxW, desiredX))
            let clampedY = max(safeRect.minY, min(safeRect.maxY - boxH, desiredY))
            var rect = CGRect(x: clampedX, y: clampedY, width: boxW, height: boxH)

            var safety = 0
            while safety < 18 {
                safety += 1
                let overlapping = placed.filter { $0.displayRect.insetBy(dx: -1.5, dy: -minGap * 0.5).intersects(rect) }
                guard !overlapping.isEmpty else { break }
                let maxBottom = overlapping.map(\.displayRect.maxY).max() ?? rect.minY
                let nextY = maxBottom + minGap
                if nextY + rect.height <= safeRect.maxY {
                    rect.origin.y = nextY
                } else {
                    let minTop = overlapping.map(\.displayRect.minY).min() ?? rect.maxY
                    let upY = minTop - rect.height - minGap
                    if upY >= safeRect.minY {
                        rect.origin.y = upY
                    } else {
                        let maxRight = overlapping.map(\.displayRect.maxX).max() ?? rect.minX
                        if maxRight + minGap + rect.width <= safeRect.maxX {
                            rect.origin.x = maxRight + minGap
                        } else {
                            rect.origin.y = max(safeRect.minY, min(safeRect.maxY - rect.height, nextY))
                            break
                        }
                    }
                }
            }

            item.displayRect = rect
            item.fontSize = chosenFont
            placed.append(item)
        }

        return placed
    }

    private static func measureTightBox(
        text: String,
        preferredWidth: CGFloat,
        maxWidth: CGFloat,
        maxPreferredHeight: CGFloat,
        startingFontSize: CGFloat,
        minFontFloor: CGFloat,
        fixedMode: Bool,
        padding: CGFloat,
        needsStroke: Bool,
        settings: OmniTranslateSettings
    ) -> (size: CGSize, fontSize: CGFloat) {
        let strokePad: CGFloat = needsStroke ? 3.0 : 0.0
        let padH = max(4, padding * 2) + strokePad
        let padV = max(4, padding * 0.8 + 2) + strokePad
        let weight = settings.overlayFontWeight.uiFontWeight

        let nsText = text as NSString
        func measure(for fontSize: CGFloat) -> CGSize {
            let font = settings.fontFamily.makeUIFont(size: fontSize, weight: weight, customName: settings.customFontName)
            let singleRect = nsText.boundingRect(
                with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: 120),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font],
                context: nil
            )
            let targetW = min(maxWidth, max(preferredWidth, ceil(singleRect.width) + padH))
            let measured = nsText.boundingRect(
                with: CGSize(width: max(24, targetW - padH), height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font],
                context: nil
            )
            return CGSize(width: targetW, height: ceil(measured.height) + padV)
        }

        if fixedMode {
            return (measure(for: startingFontSize), startingFontSize)
        }

        let lowerBound = min(startingFontSize, max(9.2, minFontFloor))
        let topSize = measure(for: startingFontSize)
        if topSize.height <= maxPreferredHeight || startingFontSize <= lowerBound + 0.2 {
            return (topSize, startingFontSize)
        }

        var lo = lowerBound
        var hi = startingFontSize
        var chosenFont = lowerBound
        var bestSize = measure(for: lowerBound)

        for _ in 0 ..< 7 {
            let mid = (lo + hi) * 0.5
            let sz = measure(for: mid)
            if sz.height <= maxPreferredHeight {
                chosenFont = mid
                bestSize = sz
                lo = mid
            } else {
                hi = mid
            }
        }
        return (bestSize, chosenFont)
    }

    // MARK: - Helpers: Filters, Regions, Crop, Similarity, Pixel Diff

    static func blockFilterReason(
        _ block: DetectedScreenTextBlock,
        windowBounds: CGRect,
        ignorePureNumbers: Bool,
        excludeRects: [CGRect],
        watchRects: [CGRect],
        settings: OmniTranslateSettings
    ) -> String? {
        if isRectInsideAnyExclude(block.rectInWindow, excludeRects: excludeRects) {
            return "Excluded Zone"
        }
        if !watchRects.isEmpty && !isRectInsideAnyWatch(block.rectInWindow, watchRects: watchRects) {
            return "Outside Watch"
        }
        let pct = block.heightPercent(in: windowBounds)
        if settings.minTextHeightPercent > 0.05 && pct < settings.minTextHeightPercent {
            return String(format: "Too Small (<%.1f%%)", settings.minTextHeightPercent)
        }
        if settings.maxTextHeightPercent < 34.5 && pct > settings.maxTextHeightPercent {
            return String(format: "Too Large (>%.1f%%)", settings.maxTextHeightPercent)
        }
        if Double(block.confidence) < settings.minOCRConfidence {
            return String(format: "Low Clarity (%d%%)", Int(block.confidence * 100))
        }
        if !isTranslatableGameText(block.text, ignorePureNumbers: ignorePureNumbers, ignorePhrases: settings.ignorePhrases) {
            return "Ignored Noise"
        }
        return nil
    }

    private static func shouldKeepBlock(
        _ block: DetectedScreenTextBlock,
        windowBounds: CGRect,
        ignorePureNumbers: Bool,
        settings: OmniTranslateSettings
    ) -> Bool {
        let pct = block.heightPercent(in: windowBounds)
        if settings.minTextHeightPercent > 0.05 && pct < settings.minTextHeightPercent {
            return false
        }
        if settings.maxTextHeightPercent < 34.5 && pct > settings.maxTextHeightPercent {
            return false
        }
        if Double(block.confidence) < settings.minOCRConfidence {
            return false
        }
        return isTranslatableGameText(block.text, ignorePureNumbers: ignorePureNumbers, ignorePhrases: settings.ignorePhrases)
    }

    private static func isRectInsideAnyExclude(_ rect: CGRect, excludeRects: [CGRect]) -> Bool {
        guard !excludeRects.isEmpty else { return false }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let area = max(1.0, rect.width * rect.height)
        for ex in excludeRects {
            if ex.contains(center) { return true }
            let inter = rect.intersection(ex)
            if !inter.isEmpty && (inter.width * inter.height) / area >= 0.42 {
                return true
            }
        }
        return false
    }

    private static func isRectInsideAnyWatch(_ rect: CGRect, watchRects: [CGRect]) -> Bool {
        guard !watchRects.isEmpty else { return true }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let area = max(1.0, rect.width * rect.height)
        for w in watchRects {
            if w.contains(center) { return true }
            let inter = rect.intersection(w)
            if !inter.isEmpty && (inter.width * inter.height) / area >= 0.42 {
                return true
            }
        }
        return false
    }

    private static func cropImage(_ image: UIImage, regionInWindow: CGRect, windowBounds: CGRect) -> UIImage? {
        guard let cg = image.cgImage, windowBounds.width > 0, windowBounds.height > 0 else { return nil }
        let sx = CGFloat(cg.width) / windowBounds.width
        let sy = CGFloat(cg.height) / windowBounds.height
        let pxRect = CGRect(
            x: max(0, regionInWindow.minX * sx),
            y: max(0, regionInWindow.minY * sy),
            width: min(CGFloat(cg.width), regionInWindow.width * sx),
            height: min(CGFloat(cg.height), regionInWindow.height * sy)
        ).integral
        guard let cropped = cg.cropping(to: pxRect) else { return nil }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }

    private static func isTranslatableGameText(
        _ raw: String,
        ignorePureNumbers: Bool,
        ignorePhrases: [String]
    ) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        for phrase in ignorePhrases {
            let p = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
            if !p.isEmpty && trimmed.caseInsensitiveCompare(p) == .orderedSame {
                return false
            }
        }

        let hasLetters = trimmed.unicodeScalars.contains { CharacterSet.letters.contains($0) }
        if !hasLetters {
            return false
        }

        if ignorePureNumbers {
            let lowered = trimmed.lowercased()
            let stripped = lowered
                .replacingOccurrences(of: "fps", with: "")
                .replacingOccurrences(of: "ms", with: "")
                .replacingOccurrences(of: "ping", with: "")
                .replacingOccurrences(of: "hp", with: "")
                .replacingOccurrences(of: "mp", with: "")
                .replacingOccurrences(of: "lv.", with: "")
                .replacingOccurrences(of: "lv", with: "")
                .trimmingCharacters(in: CharacterSet.decimalDigits.union(.whitespaces).union(.punctuationCharacters).union(.symbols))
            if stripped.isEmpty {
                return false
            }
        }

        if trimmed.count == 1 {
            let scalar = trimmed.unicodeScalars.first!
            let isCJK = (0x4E00 ... 0x9FFF).contains(scalar.value)
                || (0x3040 ... 0x30FF).contains(scalar.value)
                || (0xAC00 ... 0xD7AF).contains(scalar.value)
            if !isCJK { return false }
        }
        return true
    }

    private static func joinOCRBlockLinesForTranslation(_ raw: String) -> String {
        OmniTranslateClient.joinLinesForTranslation(raw)
    }

    private static func normalizeCacheKey(_ raw: String) -> String {
        var out = String()
        out.reserveCapacity(raw.count)
        var pendingSpace = false
        for scalar in raw.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                if !out.isEmpty { pendingSpace = true }
            } else {
                if pendingSpace {
                    out.append(" ")
                    pendingSpace = false
                }
                out.unicodeScalars.append(scalar)
            }
        }
        return out.lowercased()
    }

    private static func blockSetsAreEquivalent(_ prev: [String], _ next: [String]) -> Bool {
        guard prev.count == next.count, !prev.isEmpty else { return false }
        for (a, b) in zip(prev, next) {
            if a == b { continue }
            if bigramSimilarity(a, b) < 0.90 {
                return false
            }
        }
        return true
    }

    private static func bigramSimilarity(_ a: String, _ b: String) -> Double {
        let c1 = Array(a)
        let c2 = Array(b)
        if c1.count < 2 || c2.count < 2 {
            return a == b ? 1.0 : 0.0
        }
        var b1: [String: Int] = [:]
        for i in 0 ..< (c1.count - 1) {
            let bg = String(c1[i ... i + 1])
            b1[bg, default: 0] += 1
        }
        var intersection = 0
        for i in 0 ..< (c2.count - 1) {
            let bg = String(c2[i ... i + 1])
            if let cnt = b1[bg], cnt > 0 {
                intersection += 1
                b1[bg] = cnt - 1
            }
        }
        let total = (c1.count - 1) + (c2.count - 1)
        return total > 0 ? (2.0 * Double(intersection)) / Double(total) : 0.0
    }

    private static func computeFrameSignature(
        of cgImage: CGImage,
        windowBounds: CGRect,
        regionInWindow: CGRect?
    ) -> [UInt8]? {
        let cropCG: CGImage
        if let region = regionInWindow, region.width > 16, region.height > 16, windowBounds.width > 0, windowBounds.height > 0 {
            let scaleX = CGFloat(cgImage.width) / windowBounds.width
            let scaleY = CGFloat(cgImage.height) / windowBounds.height
            let pxRect = CGRect(
                x: max(0, region.minX * scaleX),
                y: max(0, region.minY * scaleY),
                width: min(CGFloat(cgImage.width), region.width * scaleX),
                height: min(CGFloat(cgImage.height), region.height * scaleY)
            ).integral
            cropCG = cgImage.cropping(to: pxRect) ?? cgImage
        } else {
            cropCG = cgImage
        }

        let grid = 16
        var pixels = [UInt8](repeating: 0, count: grid * grid)
        guard let ctx = CGContext(
            data: &pixels,
            width: grid,
            height: grid,
            bitsPerComponent: 8,
            bytesPerRow: grid,
            space: sharedGraySpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .low
        ctx.draw(cropCG, in: CGRect(x: 0, y: 0, width: grid, height: grid))
        return pixels
    }

    private static func meanAbsoluteDiff(_ a: [UInt8], _ b: [UInt8]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 255.0 }
        var sum = 0
        for i in 0 ..< a.count {
            sum += abs(Int(a[i]) - Int(b[i]))
        }
        return Double(sum) / Double(a.count)
    }

    private static func parseNumberedTranslations(_ raw: String, expectedCount: Int) -> [Int: String] {
        OmniTranslateClient.parseNumberedLines(raw, expectedCount: expectedCount)
    }
}

// MARK: - Overlay Window (Selective Pass-Through)

private final class RealtimeGameOverlayWindow: UIWindow {
    var isPassThrough: Bool = true

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        if hit === self || hit === rootViewController?.view {
            return nil
        }
        if hit.isHidden || hit.alpha < 0.02 {
            return nil
        }
        return hit
    }
}

// MARK: - Game Overlay View Controller & HUD (Fast Surface + Diff Pill Reuse)

private final class RealtimeGameOverlayViewController: UIViewController {
    private weak var sourceWindow: UIWindow?
    private var options: RealtimeTranslateOptions
    private var glossary: String
    private var isPaused: Bool = false
    private var isTranslating: Bool = false
    private var isComparingOriginal: Bool = false
    private var isMinimized: Bool = false
    private var isTemporarilyHidden: Bool = false

    var onTogglePause: (() -> Void)?
    var onTranslateOnce: (() -> Void)?
    var onToggleCompare: (() -> Void)?
    var onToggleTempHide: (() -> Void)?
    var onShowHistory: (() -> Void)?
    var onManageRegions: (() -> Void)?
    var onInspectOCR: (() -> Void)?
    var onTogglePassThrough: (() -> Void)?
    var onUpdateOptions: ((RealtimeTranslateOptions, String) -> Void)?
    var onInspectItem: ((LiveTranslatedItem) -> Void)?
    var onSwitchTargetLanguage: ((String) -> Void)?
    var onSpeakText: ((String, String) -> Void)?
    var onStop: (() -> Void)?

    private let overlayLayerView = PassthroughOverlayContainerView()
    private let regionGuideLayer = CAShapeLayer()
    private let excludeGuideLayer = CAShapeLayer()
    private var pillViews: [LiveTranslatedPillView] = []
    private var lastRenderConfigSig: String = ""
    private var lastSubtitleRenderSig: String = ""

    private let subtitleDock = UIView()
    private var subtitleBlurView: UIVisualEffectView?
    private let subtitleGrabber = UIView()
    private let subtitleOrigLabel = UILabel()
    private let subtitleDivider = UIView()
    private let subtitleLabel = UILabel()
    private var subtitleCenterXConstraint: NSLayoutConstraint?
    private var subtitleBottomConstraint: NSLayoutConstraint?
    private var lastSubtitleOriginal: String = ""
    private var lastSubtitleTranslated: String = ""

    private let hudContainer = UIView()
    private var hudBlurView: UIVisualEffectView?
    private let statusDot = UIView()
    private let playPauseBtn = UIButton(type: .system)
    private let onceBtn = UIButton(type: .system)
    private let compareBtn = UIButton(type: .system)
    private let langPillBtn = UIButton(type: .system)
    private let toolsBtn = UIButton(type: .system)
    private let settingsBtn = UIButton(type: .system)
    private let minimizeBtn = UIButton(type: .system)
    private let hideTempBtn = UIButton(type: .system)
    private let closeBtn = UIButton(type: .system)
    private var lastToolsMenuSig: String = ""
    private var lastLangMenuSig: String = ""

    private let miniBubbleBtn = UIButton(type: .custom)
    private var miniDimWork: DispatchWorkItem?

    private let restoreEdgePill = UIButton(type: .system)
    private var restoreEdgeFadeWork: DispatchWorkItem?

    private let toastContainer = UIView()
    private let errorToastLabel = UILabel()
    private var errorHideWork: DispatchWorkItem?

    init(sourceWindow: UIWindow, options: RealtimeTranslateOptions, glossary: String) {
        self.sourceWindow = sourceWindow
        self.options = options
        self.glossary = glossary
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        overlayLayerView.frame = view.bounds
        overlayLayerView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlayLayerView.isPassThrough = options.passThroughTouches
        view.addSubview(overlayLayerView)

        regionGuideLayer.fillColor = UIColor.clear.cgColor
        regionGuideLayer.strokeColor = UIColor.systemCyan.withAlphaComponent(0.36).cgColor
        regionGuideLayer.lineDashPattern = [5, 4]
        regionGuideLayer.lineWidth = 1.2
        overlayLayerView.layer.addSublayer(regionGuideLayer)

        excludeGuideLayer.fillColor = UIColor.systemRed.withAlphaComponent(0.06).cgColor
        excludeGuideLayer.strokeColor = UIColor.systemRed.withAlphaComponent(0.45).cgColor
        excludeGuideLayer.lineDashPattern = [4, 4]
        excludeGuideLayer.lineWidth = 1.1
        overlayLayerView.layer.addSublayer(excludeGuideLayer)

        setupSubtitleDock()
        setupHUD()
        setupMiniBubble()
        setupRestoreEdgePill()
        applyVisualConfig(OmniTranslateConfig.shared.effectiveSettings())
        updateRegionGuides()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        regionGuideLayer.frame = overlayLayerView.bounds
        excludeGuideLayer.frame = overlayLayerView.bounds
        updateRegionGuides()
        clampHUDInsideBounds()

        if hudContainer.bounds.width > 0 {
            hudContainer.layer.shadowPath = UIBezierPath(roundedRect: hudContainer.bounds, cornerRadius: hudContainer.layer.cornerRadius).cgPath
        }
        if subtitleDock.bounds.width > 0 {
            subtitleDock.layer.shadowPath = UIBezierPath(roundedRect: subtitleDock.bounds, cornerRadius: subtitleDock.layer.cornerRadius).cgPath
        }
        if toastContainer.bounds.width > 0 {
            toastContainer.layer.shadowPath = UIBezierPath(roundedRect: toastContainer.bounds, cornerRadius: toastContainer.layer.cornerRadius).cgPath
        }
        if miniBubbleBtn.bounds.width > 0 {
            miniBubbleBtn.layer.shadowPath = UIBezierPath(roundedRect: miniBubbleBtn.bounds, cornerRadius: miniBubbleBtn.layer.cornerRadius).cgPath
        }
    }

    func applyVisualConfig(_ settings: OmniTranslateSettings) {
        let useBlur = settings.enableOverlayBlur
        if useBlur {
            if hudBlurView == nil {
                let bv = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
                bv.frame = hudContainer.bounds
                bv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                bv.layer.cornerRadius = 20
                bv.clipsToBounds = true
                bv.isUserInteractionEnabled = false
                hudContainer.insertSubview(bv, at: 0)
                hudBlurView = bv
            }
            hudContainer.backgroundColor = .clear

            if subtitleBlurView == nil {
                let sbv = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
                sbv.frame = subtitleDock.bounds
                sbv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                sbv.layer.cornerRadius = 16
                sbv.clipsToBounds = true
                sbv.isUserInteractionEnabled = false
                subtitleDock.insertSubview(sbv, at: 0)
                subtitleBlurView = sbv
            }
            subtitleDock.backgroundColor = .clear
        } else {
            hudBlurView?.removeFromSuperview()
            hudBlurView = nil
            hudContainer.backgroundColor = UIColor(red: 0.06, green: 0.09, blue: 0.14, alpha: 0.90)

            subtitleBlurView?.removeFromSuperview()
            subtitleBlurView = nil
            subtitleDock.backgroundColor = UIColor(red: 0.05, green: 0.07, blue: 0.12, alpha: 0.90)
        }
    }

    private func setupSubtitleDock() {
        subtitleDock.isHidden = true
        subtitleDock.backgroundColor = UIColor(red: 0.05, green: 0.07, blue: 0.12, alpha: 0.90)
        subtitleDock.layer.cornerRadius = 16
        subtitleDock.layer.cornerCurve = .continuous
        subtitleDock.layer.borderWidth = 0.7
        subtitleDock.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        subtitleDock.layer.shadowColor = UIColor.black.cgColor
        subtitleDock.layer.shadowOpacity = 0.28
        subtitleDock.layer.shadowRadius = 10
        subtitleDock.layer.shadowOffset = CGSize(width: 0, height: 4)
        subtitleDock.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(subtitleDock)

        subtitleGrabber.backgroundColor = UIColor.white.withAlphaComponent(0.26)
        subtitleGrabber.layer.cornerRadius = 1.5
        subtitleGrabber.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            subtitleGrabber.widthAnchor.constraint(equalToConstant: 28),
            subtitleGrabber.heightAnchor.constraint(equalToConstant: 3),
        ])
        let grabberRow = UIStackView(arrangedSubviews: [UIView(), subtitleGrabber, UIView()])
        grabberRow.axis = .horizontal
        grabberRow.distribution = .equalCentering

        subtitleOrigLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        subtitleOrigLabel.textColor = UIColor.white.withAlphaComponent(0.70)
        subtitleOrigLabel.numberOfLines = 2
        subtitleOrigLabel.textAlignment = .center
        subtitleOrigLabel.isHidden = true

        subtitleDivider.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        subtitleDivider.isHidden = true
        subtitleDivider.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            subtitleDivider.heightAnchor.constraint(equalToConstant: 0.6),
        ])

        subtitleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        subtitleLabel.textColor = .white
        subtitleLabel.numberOfLines = 4
        subtitleLabel.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [grabberRow, subtitleOrigLabel, subtitleDivider, subtitleLabel])
        stack.axis = .vertical
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        subtitleDock.addSubview(stack)

        let cx = subtitleDock.centerXAnchor.constraint(equalTo: view.centerXAnchor)
        let bot = subtitleDock.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16)
        subtitleCenterXConstraint = cx
        subtitleBottomConstraint = bot

        NSLayoutConstraint.activate([
            bot,
            cx,
            subtitleDock.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.90),
            stack.topAnchor.constraint(equalTo: subtitleDock.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: subtitleDock.bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: subtitleDock.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: subtitleDock.trailingAnchor, constant: -16),
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleSubtitlePan(_:)))
        subtitleDock.addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleSubtitleTap))
        subtitleDock.addGestureRecognizer(tap)
    }

    private func setupHUD() {
        hudContainer.backgroundColor = UIColor(red: 0.06, green: 0.09, blue: 0.14, alpha: 0.92)
        hudContainer.layer.cornerRadius = 20
        hudContainer.layer.cornerCurve = .continuous
        hudContainer.layer.borderWidth = 0.8
        hudContainer.layer.borderColor = UIColor.systemCyan.withAlphaComponent(0.45).cgColor
        hudContainer.layer.shadowColor = UIColor.black.cgColor
        hudContainer.layer.shadowOpacity = 0.32
        hudContainer.layer.shadowRadius = 10
        hudContainer.layer.shadowOffset = CGSize(width: 0, height: 4)
        let hudW: CGFloat = min(376, max(312, view.bounds.width - 14))
        hudContainer.frame = CGRect(x: max(7, view.bounds.midX - hudW / 2), y: max(46, view.safeAreaInsets.top + 8), width: hudW, height: 40)
        view.addSubview(hudContainer)

        statusDot.layer.cornerRadius = 4
        statusDot.backgroundColor = .systemGreen
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8),
        ])

        for b in [playPauseBtn, onceBtn, compareBtn, toolsBtn, settingsBtn, minimizeBtn, hideTempBtn, closeBtn] {
            b.layer.cornerRadius = 13
            b.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                b.widthAnchor.constraint(equalToConstant: 26),
                b.heightAnchor.constraint(equalToConstant: 26),
            ])
        }

        let symCfg = UIImage.SymbolConfiguration(pointSize: 12.5, weight: .semibold)
        playPauseBtn.setPreferredSymbolConfiguration(symCfg, forImageIn: .normal)
        onceBtn.setPreferredSymbolConfiguration(symCfg, forImageIn: .normal)
        compareBtn.setPreferredSymbolConfiguration(symCfg, forImageIn: .normal)
        toolsBtn.setPreferredSymbolConfiguration(symCfg, forImageIn: .normal)
        settingsBtn.setPreferredSymbolConfiguration(symCfg, forImageIn: .normal)
        minimizeBtn.setPreferredSymbolConfiguration(symCfg, forImageIn: .normal)
        hideTempBtn.setPreferredSymbolConfiguration(symCfg, forImageIn: .normal)
        closeBtn.setPreferredSymbolConfiguration(symCfg, forImageIn: .normal)

        playPauseBtn.setImage(UIImage(systemName: "pause.fill"), for: .normal)
        playPauseBtn.tintColor = .systemGreen
        playPauseBtn.backgroundColor = UIColor.systemGreen.withAlphaComponent(0.16)
        playPauseBtn.addTarget(self, action: #selector(didTapPlayPause), for: .touchUpInside)

        onceBtn.setImage(UIImage(systemName: "bolt.fill"), for: .normal)
        onceBtn.tintColor = .systemYellow
        onceBtn.addTarget(self, action: #selector(didTapOnce), for: .touchUpInside)

        compareBtn.setImage(UIImage(systemName: "doc.plaintext"), for: .normal)
        compareBtn.tintColor = .white
        compareBtn.addTarget(self, action: #selector(didTapCompare), for: .touchUpInside)

        toolsBtn.setImage(UIImage(systemName: "wrench.and.screwdriver.fill"), for: .normal)
        toolsBtn.tintColor = .white
        toolsBtn.showsMenuAsPrimaryAction = true
        toolsBtn.menu = buildToolsMenu()

        langPillBtn.setTitle(Self.shortLanguageCode(options.targetLanguage), for: .normal)
        langPillBtn.titleLabel?.font = .systemFont(ofSize: 10.5, weight: .bold)
        langPillBtn.tintColor = .systemCyan
        langPillBtn.backgroundColor = UIColor.systemCyan.withAlphaComponent(0.16)
        langPillBtn.layer.cornerRadius = 10
        langPillBtn.layer.borderWidth = 0.6
        langPillBtn.layer.borderColor = UIColor.systemCyan.withAlphaComponent(0.38).cgColor
        langPillBtn.showsMenuAsPrimaryAction = true
        langPillBtn.menu = buildLanguageMenu()
        langPillBtn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            langPillBtn.widthAnchor.constraint(equalToConstant: 28),
            langPillBtn.heightAnchor.constraint(equalToConstant: 22),
        ])

        settingsBtn.setImage(UIImage(systemName: "slider.horizontal.3"), for: .normal)
        settingsBtn.tintColor = .white
        settingsBtn.addTarget(self, action: #selector(didTapSettings), for: .touchUpInside)

        minimizeBtn.setImage(UIImage(systemName: "minus"), for: .normal)
        minimizeBtn.tintColor = UIColor.white.withAlphaComponent(0.85)
        minimizeBtn.addTarget(self, action: #selector(didTapMinimize), for: .touchUpInside)

        hideTempBtn.setImage(UIImage(systemName: "eye.slash"), for: .normal)
        hideTempBtn.tintColor = UIColor.white.withAlphaComponent(0.88)
        hideTempBtn.addTarget(self, action: #selector(didTapHideTemporarily), for: .touchUpInside)

        closeBtn.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeBtn.tintColor = .systemOrange
        closeBtn.addTarget(self, action: #selector(didTapClose), for: .touchUpInside)

        let divider = UIView()
        divider.backgroundColor = UIColor.white.withAlphaComponent(0.20)
        divider.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.heightAnchor.constraint(equalToConstant: 16),
        ])

        let stack = UIStackView(arrangedSubviews: [
            statusDot, playPauseBtn, onceBtn, compareBtn, langPillBtn, divider, toolsBtn, settingsBtn, minimizeBtn, hideTempBtn, closeBtn,
        ])
        stack.axis = .horizontal
        stack.distribution = .equalSpacing
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        hudContainer.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: hudContainer.leadingAnchor, constant: 11),
            stack.trailingAnchor.constraint(equalTo: hudContainer.trailingAnchor, constant: -9),
            stack.topAnchor.constraint(equalTo: hudContainer.topAnchor),
            stack.bottomAnchor.constraint(equalTo: hudContainer.bottomAnchor),
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleHUDPan(_:)))
        hudContainer.addGestureRecognizer(pan)

        toastContainer.isHidden = true
        toastContainer.isUserInteractionEnabled = false
        toastContainer.layer.cornerRadius = 12
        toastContainer.layer.cornerCurve = .continuous
        toastContainer.layer.borderWidth = 0.6
        toastContainer.layer.borderColor = UIColor.white.withAlphaComponent(0.20).cgColor
        toastContainer.layer.shadowColor = UIColor.black.cgColor
        toastContainer.layer.shadowOpacity = 0.25
        toastContainer.layer.shadowRadius = 8
        toastContainer.layer.shadowOffset = CGSize(width: 0, height: 3)
        toastContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toastContainer)

        errorToastLabel.textColor = .white
        errorToastLabel.font = .systemFont(ofSize: 11.5, weight: .semibold)
        errorToastLabel.textAlignment = .center
        errorToastLabel.numberOfLines = 2
        errorToastLabel.translatesAutoresizingMaskIntoConstraints = false
        toastContainer.addSubview(errorToastLabel)

        NSLayoutConstraint.activate([
            toastContainer.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 58),
            toastContainer.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toastContainer.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.86),

            errorToastLabel.topAnchor.constraint(equalTo: toastContainer.topAnchor, constant: 6),
            errorToastLabel.bottomAnchor.constraint(equalTo: toastContainer.bottomAnchor, constant: -6),
            errorToastLabel.leadingAnchor.constraint(equalTo: toastContainer.leadingAnchor, constant: 12),
            errorToastLabel.trailingAnchor.constraint(equalTo: toastContainer.trailingAnchor, constant: -12),
        ])
    }

    private func buildToolsMenu() -> UIMenu {
        let regionSubtitle: String = {
            if options.hasActiveWatchRegions && options.hasActiveExcludeRegions { return "Watch & Exclude Active" }
            if options.hasActiveWatchRegions { return "\(options.watchRegions.filter(\.enabled).count) Watch Zone(s)" }
            if options.hasActiveExcludeRegions { return "\(options.excludeRegions.filter(\.enabled).count) Exclude Zone(s)" }
            return "Full Screen"
        }()

        let hideTempAction = UIAction(
            title: "Hide All UI Temporarily",
            subtitle: "Hides HUD & translations to an edge pill",
            image: UIImage(systemName: "eye.slash.fill")
        ) { [weak self] _ in
            self?.onToggleTempHide?()
        }

        let inspectAction = UIAction(
            title: "Inspect OCR Sizes & Filter",
            image: UIImage(systemName: "doc.text.magnifyingglass")
        ) { [weak self] _ in
            self?.onInspectOCR?()
        }

        let regionAction = UIAction(
            title: "Watch / Exclude Regions",
            subtitle: regionSubtitle,
            image: UIImage(systemName: "crop")
        ) { [weak self] _ in
            self?.onManageRegions?()
        }

        let historyAction = UIAction(
            title: "Translation History",
            image: UIImage(systemName: "list.bullet.rectangle")
        ) { [weak self] _ in
            self?.onShowHistory?()
        }

        let passAction = UIAction(
            title: options.passThroughTouches ? "Touch-Through: ON (Game)" : "Touch-Through: OFF (Inspect)",
            image: UIImage(systemName: options.passThroughTouches ? "hand.raised.slash.fill" : "hand.tap.fill"),
            state: options.passThroughTouches ? .on : .off
        ) { [weak self] _ in
            self?.onTogglePassThrough?()
        }

        let nextLayout: RealtimeLayoutMode = (options.layoutMode == .subtitleDock) ? .tightInPlace : .subtitleDock
        let layoutAction = UIAction(
            title: "Switch to \(nextLayout.displayTitle)",
            image: UIImage(systemName: nextLayout == .subtitleDock ? "rectangle.bottomhalf.inset.filled" : "square.on.square")
        ) { [weak self] _ in
            guard let self else { return }
            var updated = self.options
            updated.layoutMode = nextLayout
            self.onUpdateOptions?(updated, self.glossary)
        }

        let clearCacheAction = UIAction(
            title: "Clear Cache & Rescan",
            image: UIImage(systemName: "arrow.clockwise"),
            attributes: .destructive
        ) { _ in
            RealtimeScreenTranslator.shared.resetCacheAndRescan()
        }

        return UIMenu(title: "Live Tools", children: [layoutAction, hideTempAction, inspectAction, regionAction, historyAction, passAction, clearCacheAction])
    }

    private func buildLanguageMenu() -> UIMenu {
        let current = options.targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        let actions = OmniTranslateConfig.supportedLanguages.map { lang in
            UIAction(
                title: lang,
                state: (current.caseInsensitiveCompare(lang) == .orderedSame) ? .on : .off
            ) { [weak self] _ in
                self?.onSwitchTargetLanguage?(lang)
            }
        }
        return UIMenu(title: "Target Language", children: actions)
    }

    private static func shortLanguageCode(_ language: String) -> String {
        let lower = language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "vietnamese", "vi": return "VI"
        case "english", "en": return "EN"
        case "japanese", "ja": return "JA"
        case "korean", "ko": return "KO"
        case "thai", "th": return "TH"
        case "indonesian", "id": return "ID"
        case "french", "fr": return "FR"
        case "german", "de": return "DE"
        case "spanish", "es": return "ES"
        case "russian", "ru": return "RU"
        case "portuguese", "pt": return "PT"
        default:
            if lower.contains("traditional") { return "TW" }
            if lower.contains("chinese") || lower.hasPrefix("zh") { return "ZH" }
            return String(language.prefix(2)).uppercased()
        }
    }

    private func setupMiniBubble() {
        miniBubbleBtn.isHidden = true
        miniBubbleBtn.frame = CGRect(x: max(12, view.bounds.width - 52), y: max(80, view.safeAreaInsets.top + 16), width: 38, height: 38)
        miniBubbleBtn.layer.cornerRadius = 19
        miniBubbleBtn.backgroundColor = UIColor(red: 0.06, green: 0.09, blue: 0.14, alpha: 0.88)
        miniBubbleBtn.layer.borderWidth = 1.0
        miniBubbleBtn.layer.borderColor = UIColor.systemCyan.withAlphaComponent(0.75).cgColor
        miniBubbleBtn.layer.shadowColor = UIColor.black.cgColor
        miniBubbleBtn.layer.shadowOpacity = 0.28
        miniBubbleBtn.layer.shadowRadius = 6
        miniBubbleBtn.layer.shadowOffset = CGSize(width: 0, height: 2)
        miniBubbleBtn.setImage(UIImage(systemName: "character.bubble.fill"), for: .normal)
        miniBubbleBtn.tintColor = .systemCyan
        miniBubbleBtn.addTarget(self, action: #selector(didTapRestoreFromMini), for: .touchUpInside)

        let lp = UILongPressGestureRecognizer(target: self, action: #selector(handleMiniLongPress(_:)))
        lp.minimumPressDuration = 0.35
        miniBubbleBtn.addGestureRecognizer(lp)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleMiniPan(_:)))
        miniBubbleBtn.addGestureRecognizer(pan)
        view.addSubview(miniBubbleBtn)
    }

    private func setupRestoreEdgePill() {
        restoreEdgePill.isHidden = true
        restoreEdgePill.frame = CGRect(
            x: max(12, view.bounds.width - 30),
            y: max(100, view.bounds.midY - 24),
            width: 30,
            height: 48
        )
        restoreEdgePill.layer.cornerRadius = 15
        restoreEdgePill.backgroundColor = UIColor(red: 0.06, green: 0.09, blue: 0.14, alpha: 0.78)
        restoreEdgePill.layer.borderWidth = 0.7
        restoreEdgePill.layer.borderColor = UIColor.white.withAlphaComponent(0.28).cgColor
        restoreEdgePill.setImage(UIImage(systemName: "eye.fill"), for: .normal)
        restoreEdgePill.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(pointSize: 12.5, weight: .semibold), forImageIn: .normal)
        restoreEdgePill.tintColor = UIColor.white.withAlphaComponent(0.92)
        restoreEdgePill.addTarget(self, action: #selector(didTapRestoreFromTempHide), for: .touchUpInside)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleRestoreEdgePan(_:)))
        restoreEdgePill.addGestureRecognizer(pan)
        view.addSubview(restoreEdgePill)
    }

    private func scheduleMiniBubbleDim() {
        miniDimWork?.cancel()
        miniBubbleBtn.alpha = 1.0
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.miniBubbleBtn.isHidden else { return }
            UIView.animate(withDuration: 0.35) {
                self.miniBubbleBtn.alpha = 0.62
            }
        }
        miniDimWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: work)
    }

    private func scheduleRestoreEdgeFade() {
        restoreEdgeFadeWork?.cancel()
        restoreEdgePill.alpha = 0.92
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.restoreEdgePill.isHidden else { return }
            UIView.animate(withDuration: 0.4) {
                self.restoreEdgePill.alpha = 0.28
            }
        }
        restoreEdgeFadeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    func setTemporarilyHidden(_ hidden: Bool) {
        isTemporarilyHidden = hidden
        if hidden {
            hudContainer.isHidden = true
            miniBubbleBtn.isHidden = true
            overlayLayerView.isHidden = true
            subtitleDock.isHidden = true
            toastContainer.isHidden = true
            restoreEdgePill.isHidden = false
            clampHUDInsideBounds()
            scheduleRestoreEdgeFade()
        } else {
            restoreEdgeFadeWork?.cancel()
            restoreEdgePill.isHidden = true
            hudContainer.isHidden = isMinimized
            miniBubbleBtn.isHidden = !isMinimized
            overlayLayerView.isHidden = false
            subtitleDock.isHidden = (options.layoutMode != .subtitleDock) || subtitleLabel.text?.isEmpty != false
            if isMinimized {
                scheduleMiniBubbleDim()
            }
        }
    }

    func setHUDHiddenForRegionPick(_ hidden: Bool) {
        if isTemporarilyHidden {
            restoreEdgePill.isHidden = hidden
            hudContainer.isHidden = true
            miniBubbleBtn.isHidden = true
            overlayLayerView.isHidden = true
            subtitleDock.isHidden = true
            return
        }
        hudContainer.isHidden = hidden || isMinimized
        miniBubbleBtn.isHidden = hidden || !isMinimized
        overlayLayerView.isHidden = hidden
        subtitleDock.isHidden = hidden || (options.layoutMode != .subtitleDock) || subtitleLabel.text?.isEmpty != false
    }

    func updateState(
        isPaused: Bool,
        isTranslating: Bool,
        isComparingOriginal: Bool,
        options: RealtimeTranslateOptions,
        glossary: String
    ) {
        self.isPaused = isPaused
        self.isTranslating = isTranslating
        self.isComparingOriginal = isComparingOriginal
        self.options = options
        self.glossary = glossary

        overlayLayerView.isPassThrough = options.passThroughTouches
        subtitleDock.isUserInteractionEnabled = !options.passThroughTouches
        subtitleGrabber.backgroundColor = options.passThroughTouches
            ? UIColor.white.withAlphaComponent(0.24)
            : UIColor.systemCyan.withAlphaComponent(0.75)
        playPauseBtn.setImage(UIImage(systemName: isPaused ? "play.fill" : "pause.fill"), for: .normal)
        playPauseBtn.tintColor = isPaused ? .systemOrange : .systemGreen
        playPauseBtn.backgroundColor = (isPaused ? UIColor.systemOrange : UIColor.systemGreen).withAlphaComponent(0.16)

        if isComparingOriginal {
            statusDot.layer.removeAnimation(forKey: "otHudPulse")
            statusDot.backgroundColor = .systemPurple
            hudContainer.layer.borderColor = UIColor.systemPurple.withAlphaComponent(0.65).cgColor
        } else if isPaused {
            statusDot.layer.removeAnimation(forKey: "otHudPulse")
            statusDot.backgroundColor = .systemOrange
            hudContainer.layer.borderColor = UIColor.systemOrange.withAlphaComponent(0.55).cgColor
        } else if isTranslating {
            statusDot.backgroundColor = .systemYellow
            hudContainer.layer.borderColor = UIColor.systemYellow.withAlphaComponent(0.65).cgColor
            if statusDot.layer.animation(forKey: "otHudPulse") == nil {
                let pulse = CABasicAnimation(keyPath: "opacity")
                pulse.fromValue = 1.0
                pulse.toValue = 0.35
                pulse.duration = 0.45
                pulse.autoreverses = true
                pulse.repeatCount = .infinity
                statusDot.layer.add(pulse, forKey: "otHudPulse")
            }
        } else {
            statusDot.layer.removeAnimation(forKey: "otHudPulse")
            statusDot.backgroundColor = .systemGreen
            hudContainer.layer.borderColor = UIColor.systemCyan.withAlphaComponent(0.45).cgColor
        }

        let langSig = options.targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        if langSig != lastLangMenuSig {
            lastLangMenuSig = langSig
            langPillBtn.setTitle(Self.shortLanguageCode(langSig), for: .normal)
            langPillBtn.menu = buildLanguageMenu()
        }

        compareBtn.setImage(UIImage(systemName: isComparingOriginal ? "doc.plaintext.fill" : "doc.plaintext"), for: .normal)
        compareBtn.tintColor = isComparingOriginal ? .systemPurple : .white
        compareBtn.backgroundColor = isComparingOriginal ? UIColor.systemPurple.withAlphaComponent(0.24) : .clear

        if !options.passThroughTouches {
            toolsBtn.tintColor = .systemYellow
        } else if options.hasActiveWatchRegions && options.hasActiveExcludeRegions {
            toolsBtn.tintColor = .systemTeal
        } else if options.hasActiveWatchRegions {
            toolsBtn.tintColor = .systemCyan
        } else if options.hasActiveExcludeRegions {
            toolsBtn.tintColor = .systemRed
        } else {
            toolsBtn.tintColor = .white
        }
        let menuSig = "\(options.layoutModeRaw)|\(options.passThroughTouches)|\(options.watchRegions.filter(\.enabled).count)|\(options.excludeRegions.filter(\.enabled).count)"
        if menuSig != lastToolsMenuSig {
            lastToolsMenuSig = menuSig
            toolsBtn.menu = buildToolsMenu()
        }

        updateRegionGuides()
    }

    func render(items: [LiveTranslatedItem], options: RealtimeTranslateOptions, settings: OmniTranslateSettings) {
        self.options = options
        overlayLayerView.isPassThrough = options.passThroughTouches
        subtitleDock.isUserInteractionEnabled = !options.passThroughTouches

        if options.layoutMode == .subtitleDock {
            if !pillViews.isEmpty {
                pillViews.forEach { $0.removeFromSuperview() }
                pillViews.removeAll()
            }
            lastRenderConfigSig = ""

            let combinedTrans = items.map(\.translatedText).joined(separator: "\n")
            let combinedOrig = items.map(\.originalText).joined(separator: " / ")
            lastSubtitleOriginal = combinedOrig
            lastSubtitleTranslated = combinedTrans
            let subSig = "\(combinedTrans)|\(combinedOrig)|\(options.dualLanguageSubtitle)|\(Int(options.fontScale * 20))|\(Int(options.overlayAlpha * 20))|\(Int(options.textAlpha * 20))|\(settings.fontFamily.rawValue)|\(settings.customFontName)|\(settings.fontSizeMode.rawValue)|\(Int(settings.fixedFontSize))|\(isTemporarilyHidden)"
            if subSig == lastSubtitleRenderSig {
                return
            }
            lastSubtitleRenderSig = subSig
            if combinedTrans.isEmpty {
                subtitleDock.isHidden = true
                subtitleLabel.text = nil
                subtitleOrigLabel.text = nil
                subtitleDivider.isHidden = true
            } else {
                let sz = settings.fontSizeMode == .fixed
                    ? CGFloat(max(11, min(32, settings.fixedFontSize)))
                    : (15 * CGFloat(options.fontScale))
                subtitleLabel.font = settings.fontFamily.makeUIFont(
                    size: sz,
                    weight: settings.overlayFontWeight.uiFontWeight,
                    customName: settings.customFontName
                )
                subtitleLabel.text = combinedTrans
                subtitleLabel.alpha = CGFloat(max(0.2, min(1.0, options.textAlpha)))
                if options.dualLanguageSubtitle && !combinedOrig.isEmpty {
                    subtitleOrigLabel.text = combinedOrig
                    subtitleOrigLabel.isHidden = false
                    subtitleDivider.isHidden = false
                } else {
                    subtitleOrigLabel.isHidden = true
                    subtitleDivider.isHidden = true
                }
                let wasHidden = subtitleDock.isHidden
                subtitleDock.isHidden = isTemporarilyHidden
                if wasHidden && !isTemporarilyHidden {
                    let targetAlpha = CGFloat(max(0.15, min(1.0, options.overlayAlpha)))
                    subtitleDock.alpha = 0
                    UIView.animate(withDuration: 0.14, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
                        self.subtitleDock.alpha = targetAlpha
                    }
                } else {
                    subtitleDock.alpha = CGFloat(max(0.15, min(1.0, options.overlayAlpha)))
                }
            }
            return
        }

        lastSubtitleRenderSig = ""
        subtitleDock.isHidden = true

        let corner = CGFloat(max(0, min(18, settings.overlayCornerRadius)))
        let pad = CGFloat(max(1, min(12, settings.boxPadding)))
        let cfgSig = "\(options.bgStyleRaw)|\(Int(corner))|\(Int(pad))|\(settings.fontFamily.rawValue)|\(settings.customFontName)|\(settings.overlayFontWeight.rawValue)|\(Int(options.overlayAlpha * 20))|\(Int(options.textAlpha * 20))|\(settings.enableOverlayBlur)"

        // Fast diff-based pill reuse: avoid tearing down unchanged pills
        if cfgSig == lastRenderConfigSig && pillViews.count == items.count {
            var allSame = true
            for (v, item) in zip(pillViews, items) where v.renderHash != item.renderHash {
                allSame = false
                break
            }
            if allSame {
                return
            }
        }
        lastRenderConfigSig = cfgSig

        var reusableByHash: [String: [LiveTranslatedPillView]] = [:]
        for v in pillViews {
            reusableByHash[v.renderHash, default: []].append(v)
        }

        var nextPills: [LiveTranslatedPillView] = []
        nextPills.reserveCapacity(items.count)

        for item in items {
            let h = item.renderHash
            if var bucket = reusableByHash[h], !bucket.isEmpty {
                let reused = bucket.removeFirst()
                reusableByHash[h] = bucket
                reused.updateItem(item)
                nextPills.append(reused)
            } else {
                let pill = LiveTranslatedPillView(
                    item: item,
                    bgStyle: options.bgStyle,
                    overlayAlpha: CGFloat(max(0.0, min(1.0, options.overlayAlpha))),
                    cornerRadius: corner,
                    padding: pad,
                    settings: settings
                )
                pill.onTap = { [weak self] tapped in
                    self?.onInspectItem?(tapped)
                }
                pill.alpha = 0
                overlayLayerView.addSubview(pill)
                UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
                    pill.alpha = 1
                }
                nextPills.append(pill)
            }
        }

        for bucket in reusableByHash.values {
            for leftover in bucket {
                leftover.removeFromSuperview()
            }
        }
        pillViews = nextPills
    }

    func showStatusToast(_ message: String, isError: Bool) {
        guard !isTemporarilyHidden else { return }
        errorHideWork?.cancel()
        toastContainer.backgroundColor = (isError ? UIColor.systemRed : UIColor(red: 0.05, green: 0.45, blue: 0.35, alpha: 1.0)).withAlphaComponent(0.92)
        errorToastLabel.text = message
        toastContainer.alpha = 0
        toastContainer.isHidden = false
        UIView.animate(withDuration: 0.18) {
            self.toastContainer.alpha = 1.0
        }
        let work = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.22, animations: {
                self?.toastContainer.alpha = 0
            }, completion: { _ in
                self?.toastContainer.isHidden = true
            })
        }
        errorHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (isError ? 3.5 : 2.2), execute: work)
    }

    func showErrorBanner(_ message: String) {
        showStatusToast(message, isError: true)
    }

    private func updateRegionGuides() {
        let bounds = overlayLayerView.bounds
        guard options.showRegionGuides, bounds.width > 10, bounds.height > 10 else {
            regionGuideLayer.isHidden = true
            excludeGuideLayer.isHidden = true
            return
        }

        let watches = options.activeWatchRects(in: bounds)
        if watches.isEmpty {
            regionGuideLayer.path = nil
            regionGuideLayer.isHidden = true
        } else {
            let path = UIBezierPath()
            for r in watches {
                path.append(UIBezierPath(roundedRect: r, cornerRadius: 8))
            }
            regionGuideLayer.path = path.cgPath
            regionGuideLayer.isHidden = false
        }

        let excludes = options.activeExcludeRects(in: bounds)
        if excludes.isEmpty {
            excludeGuideLayer.path = nil
            excludeGuideLayer.isHidden = true
        } else {
            let path = UIBezierPath()
            for r in excludes {
                path.append(UIBezierPath(roundedRect: r, cornerRadius: 8))
            }
            excludeGuideLayer.path = path.cgPath
            excludeGuideLayer.isHidden = false
        }
    }

    private func clampHUDInsideBounds() {
        let safe = view.safeAreaInsets
        var f = hudContainer.frame
        f.origin.x = max(8 + safe.left, min(view.bounds.width - f.width - 8 - safe.right, f.origin.x))
        f.origin.y = max(8 + safe.top, min(view.bounds.height - f.height - 8 - safe.bottom, f.origin.y))
        hudContainer.frame = f

        miniBubbleBtn.center = CGPoint(
            x: max(safe.left + 22, min(view.bounds.width - safe.right - 22, miniBubbleBtn.center.x)),
            y: max(safe.top + 22, min(view.bounds.height - safe.bottom - 22, miniBubbleBtn.center.y))
        )

        restoreEdgePill.center = CGPoint(
            x: max(safe.left + 15, min(view.bounds.width - safe.right - 15, restoreEdgePill.center.x)),
            y: max(safe.top + 32, min(view.bounds.height - safe.bottom - 32, restoreEdgePill.center.y))
        )

        clampSubtitleConstraints()
    }

    private func clampSubtitleConstraints() {
        guard let cx = subtitleCenterXConstraint, let bot = subtitleBottomConstraint else { return }
        let safe = view.safeAreaInsets
        let dockW = max(80, subtitleDock.bounds.width)
        let dockH = max(40, subtitleDock.bounds.height)
        let maxOffsetX = max(0, (view.bounds.width - safe.left - safe.right - dockW) * 0.5 - 8)
        cx.constant = max(-maxOffsetX, min(maxOffsetX, cx.constant))

        let safeBottomY = view.bounds.height - safe.bottom
        let minTopY = safe.top + 8
        let minBotConstant = min(-6, -(safeBottomY - minTopY - dockH))
        bot.constant = max(minBotConstant, min(-6, bot.constant))
    }

    @objc private func didTapPlayPause() { onTogglePause?() }
    @objc private func didTapOnce() { onTranslateOnce?() }
    @objc private func didTapCompare() { onToggleCompare?() }
    @objc private func didTapHideTemporarily() { onToggleTempHide?() }
    @objc private func didTapRestoreFromTempHide() { onToggleTempHide?() }

    @objc private func didTapSettings() {
        OmniTranslateConfig.shared.reload()
        let sheet = RealtimeGameSettingsController(options: options, glossary: glossary) { [weak self] updated, newGlossary in
            guard let self else { return }
            self.options = updated
            self.glossary = newGlossary
            self.onUpdateOptions?(updated, newGlossary)
            self.updateState(
                isPaused: self.isPaused,
                isTranslating: self.isTranslating,
                isComparingOriginal: self.isComparingOriginal,
                options: updated,
                glossary: newGlossary
            )
        }
        sheet.onOpenRegionManager = { [weak self] in
            self?.onManageRegions?()
        }
        sheet.onOpenOCRInspector = { [weak self] in
            self?.onInspectOCR?()
        }
        sheet.onClearCache = {
            RealtimeScreenTranslator.shared.resetCacheAndRescan()
        }
        sheet.modalPresentationStyle = .pageSheet
        present(sheet, animated: true)
    }

    @objc private func didTapMinimize() {
        isMinimized = true
        hudContainer.isHidden = true
        miniBubbleBtn.isHidden = false
        scheduleMiniBubbleDim()
    }

    @objc private func didTapRestoreFromMini() {
        miniDimWork?.cancel()
        isMinimized = false
        miniBubbleBtn.isHidden = true
        hudContainer.isHidden = false
    }

    @objc private func handleMiniLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        miniDimWork?.cancel()
        miniBubbleBtn.alpha = 1.0
        let sheet = UIAlertController(title: "Realtime HUD", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Restore HUD Bar", style: .default) { [weak self] _ in
            self?.didTapRestoreFromMini()
        })
        sheet.addAction(UIAlertAction(title: "Hide All UI Temporarily", style: .default) { [weak self] _ in
            self?.onToggleTempHide?()
        })
        sheet.addAction(UIAlertAction(title: "Stop Auto Translate", style: .destructive) { [weak self] _ in
            self?.onStop?()
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
            self?.scheduleMiniBubbleDim()
        })
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = miniBubbleBtn
            pop.sourceRect = miniBubbleBtn.bounds
        }
        present(sheet, animated: true)
    }

    @objc private func didTapClose() { onStop?() }

    @objc private func handleHUDPan(_ gesture: UIPanGestureRecognizer) {
        let delta = gesture.translation(in: view)
        gesture.setTranslation(.zero, in: view)
        hudContainer.center = CGPoint(x: hudContainer.center.x + delta.x, y: hudContainer.center.y + delta.y)
        clampHUDInsideBounds()
    }

    @objc private func handleMiniPan(_ gesture: UIPanGestureRecognizer) {
        miniDimWork?.cancel()
        miniBubbleBtn.alpha = 1.0
        let delta = gesture.translation(in: view)
        gesture.setTranslation(.zero, in: view)
        let safe = view.safeAreaInsets
        miniBubbleBtn.center = CGPoint(
            x: max(safe.left + 22, min(view.bounds.width - safe.right - 22, miniBubbleBtn.center.x + delta.x)),
            y: max(safe.top + 22, min(view.bounds.height - safe.bottom - 22, miniBubbleBtn.center.y + delta.y))
        )
        if gesture.state == .ended || gesture.state == .cancelled {
            let snapLeft = miniBubbleBtn.center.x < view.bounds.midX
            let targetX = snapLeft ? (safe.left + 23) : (view.bounds.width - safe.right - 23)
            UIView.animate(withDuration: 0.24, delay: 0, options: [.curveEaseOut]) {
                self.miniBubbleBtn.center.x = targetX
            }
            scheduleMiniBubbleDim()
        }
    }

    @objc private func handleRestoreEdgePan(_ gesture: UIPanGestureRecognizer) {
        restoreEdgeFadeWork?.cancel()
        restoreEdgePill.alpha = 0.92
        let delta = gesture.translation(in: view)
        gesture.setTranslation(.zero, in: view)
        let safe = view.safeAreaInsets
        restoreEdgePill.center = CGPoint(
            x: max(safe.left + 15, min(view.bounds.width - safe.right - 15, restoreEdgePill.center.x + delta.x)),
            y: max(safe.top + 32, min(view.bounds.height - safe.bottom - 32, restoreEdgePill.center.y + delta.y))
        )
        if gesture.state == .ended || gesture.state == .cancelled {
            let snapLeft = restoreEdgePill.center.x < view.bounds.midX
            let targetX = snapLeft ? (safe.left + 15) : (view.bounds.width - safe.right - 15)
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
                self.restoreEdgePill.center.x = targetX
            }
            scheduleRestoreEdgeFade()
        }
    }

    @objc private func handleSubtitlePan(_ gesture: UIPanGestureRecognizer) {
        let delta = gesture.translation(in: view)
        gesture.setTranslation(.zero, in: view)
        guard let cx = subtitleCenterXConstraint, let bot = subtitleBottomConstraint else { return }
        cx.constant += delta.x
        bot.constant += delta.y
        clampSubtitleConstraints()
        view.layoutIfNeeded()
    }

    @objc private func handleSubtitleTap() {
        let trans = lastSubtitleTranslated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trans.isEmpty else { return }
        let orig = lastSubtitleOriginal.trimmingCharacters(in: .whitespacesAndNewlines)
        let sheet = UIAlertController(title: "Subtitle Actions", message: trans, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Copy Translation", style: .default) { _ in
            UIPasteboard.general.string = trans
        })
        if !orig.isEmpty {
            sheet.addAction(UIAlertAction(title: "Copy Original", style: .default) { _ in
                UIPasteboard.general.string = orig
            })
        }
        sheet.addAction(UIAlertAction(title: "Speak Translation (TTS)", style: .default) { [weak self] _ in
            guard let self else { return }
            self.onSpeakText?(trans, self.options.targetLanguage)
        })
        sheet.addAction(UIAlertAction(title: "Switch to Tight Fit Overlay", style: .default) { [weak self] _ in
            guard let self else { return }
            var next = self.options
            next.layoutMode = .tightInPlace
            self.onUpdateOptions?(next, self.glossary)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = subtitleDock
            pop.sourceRect = subtitleDock.bounds
        }
        present(sheet, animated: true)
    }
}

private final class PassthroughOverlayContainerView: UIView {
    var isPassThrough: Bool = true

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if isPassThrough {
            return nil
        }
        return super.hitTest(point, with: event)
    }
}

private final class LiveTranslatedPillView: UIView {
    private var item: LiveTranslatedItem
    private let patchImageView = UIImageView()
    private let gradientLayer = CAGradientLayer()
    private let label = UILabel()
    let renderHash: String
    var onTap: ((LiveTranslatedItem) -> Void)?

    init(
        item: LiveTranslatedItem,
        bgStyle: OmniTranslateOverlayStyle,
        overlayAlpha: CGFloat,
        cornerRadius: CGFloat,
        padding: CGFloat,
        settings: OmniTranslateSettings
    ) {
        self.item = item
        self.renderHash = item.renderHash
        super.init(frame: item.displayRect)

        clipsToBounds = (bgStyle != .transparentOutline)
        layer.cornerRadius = bgStyle == .transparentOutline ? 2 : cornerRadius
        layer.cornerCurve = .continuous

        switch bgStyle {
        case .seamlessInpaint:
            if let patch = item.inpaintedPatch {
                patchImageView.image = patch
                patchImageView.frame = bounds
                patchImageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                patchImageView.contentMode = .scaleToFill
                patchImageView.alpha = overlayAlpha
                addSubview(patchImageView)
                backgroundColor = .clear
            } else {
                backgroundColor = item.topBgColor
            }
        case .adaptiveGradient:
            gradientLayer.colors = [item.topBgColor.cgColor, item.bottomBgColor.cgColor]
            gradientLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
            gradientLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
            gradientLayer.frame = bounds
            layer.insertSublayer(gradientLayer, at: 0)
        case .darkGlass, .customColor:
            backgroundColor = item.topBgColor
            layer.borderWidth = 0.45
            layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        case .transparentOutline:
            backgroundColor = .clear
        }

        label.frame = bounds.insetBy(dx: max(2, padding), dy: max(1, padding * 0.35))
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.baselineAdjustment = .alignCenters
        label.textAlignment = item.textAlignment

        let font = settings.fontFamily.makeUIFont(
            size: item.fontSize,
            weight: settings.overlayFontWeight.uiFontWeight,
            customName: settings.customFontName
        )
        if item.needsStroke {
            let strokeWidth: CGFloat = bgStyle == .transparentOutline ? -max(2.6, item.strokeWidth + 1.0) : -item.strokeWidth
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: item.fgColor,
                .strokeColor: item.strokeColor,
                .strokeWidth: strokeWidth,
            ]
            label.attributedText = NSAttributedString(string: item.translatedText, attributes: attrs)
        } else {
            label.font = font
            label.textColor = item.fgColor
            label.text = item.translatedText
        }
        addSubview(label)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)
    }

    func updateItem(_ newItem: LiveTranslatedItem) {
        self.item = newItem
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradientLayer.frame = bounds
        CATransaction.commit()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleTap() {
        onTap?(item)
    }
}

// MARK: - Multi-Region Manager (Multiple Watch + Exclude Zones)

private final class RealtimeRegionManagerViewController: UIViewController {
    private weak var sourceWindow: UIWindow?
    private var watchRegions: [RealtimeRegionBox]
    private var excludeRegions: [RealtimeRegionBox]
    private let onDone: ([RealtimeRegionBox]?, [RealtimeRegionBox]?) -> Void

    var ownedWindow: UIWindow?

    private var drawingExcludeMode = false
    private var isDraggingDraft = false
    private var dragStart: CGPoint = .zero
    private var activeDraftRect: CGRect = .zero

    private let dimView = UIView()
    private let draftBorderView = UIView()
    private var regionBoxViews: [UIView] = []

    private let topBar = UIView()
    private let modeSegment = UISegmentedControl(items: ["+ Watch Zone", "+ Exclude Zone"])
    private let infoLabel = UILabel()
    private let chipsScroll = UIScrollView()
    private let chipsStack = UIStackView()

    private let bottomBar = UIView()
    private let clearAllBtn = UIButton(type: .system)
    private let cancelBtn = UIButton(type: .system)
    private let applyBtn = UIButton(type: .system)

    init(
        sourceWindow: UIWindow,
        watchRegions: [RealtimeRegionBox],
        excludeRegions: [RealtimeRegionBox],
        onDone: @escaping ([RealtimeRegionBox]?, [RealtimeRegionBox]?) -> Void
    ) {
        self.sourceWindow = sourceWindow
        self.watchRegions = watchRegions
        self.excludeRegions = excludeRegions
        self.onDone = onDone
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleOrientationDidChange),
            name: UIDevice.orientationDidChangeNotification,
            object: nil
        )

        dimView.backgroundColor = UIColor.black.withAlphaComponent(0.32)
        dimView.frame = view.bounds
        dimView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(dimView)

        draftBorderView.isHidden = true
        draftBorderView.isUserInteractionEnabled = false
        draftBorderView.layer.borderWidth = 2.2
        draftBorderView.layer.cornerRadius = 8
        view.addSubview(draftBorderView)

        setupBars()
        rebuildRegionOverlays()

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleDrag(_:)))
        dimView.addGestureRecognizer(pan)
    }

    @objc private func handleOrientationDidChange() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
            guard let self, let win = self.ownedWindow, let src = self.sourceWindow else { return }
            if win.frame != src.bounds {
                win.frame = src.bounds
                self.view.setNeedsLayout()
                self.view.layoutIfNeeded()
                self.rebuildRegionOverlays()
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        rebuildRegionOverlays()
    }

    private func setupBars() {
        topBar.backgroundColor = UIColor(red: 0.06, green: 0.09, blue: 0.14, alpha: 0.92)
        topBar.layer.cornerRadius = 14
        topBar.layer.borderWidth = 0.7
        topBar.layer.borderColor = UIColor.white.withAlphaComponent(0.20).cgColor
        topBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBar)

        modeSegment.selectedSegmentIndex = 0
        modeSegment.selectedSegmentTintColor = UIColor.systemCyan.withAlphaComponent(0.38)
        modeSegment.setTitleTextAttributes([.foregroundColor: UIColor.white, .font: UIFont.systemFont(ofSize: 12, weight: .semibold)], for: .normal)
        modeSegment.addTarget(self, action: #selector(modeChanged), for: .valueChanged)

        infoLabel.text = "Drag to add zone · Tap any zone to Enable/Disable/Delete"
        infoLabel.font = .systemFont(ofSize: 11, weight: .medium)
        infoLabel.textColor = UIColor.white.withAlphaComponent(0.82)
        infoLabel.textAlignment = .center
        infoLabel.numberOfLines = 1

        chipsScroll.showsHorizontalScrollIndicator = false
        chipsStack.axis = .horizontal
        chipsStack.spacing = 6
        chipsStack.translatesAutoresizingMaskIntoConstraints = false
        chipsScroll.addSubview(chipsStack)
        NSLayoutConstraint.activate([
            chipsStack.topAnchor.constraint(equalTo: chipsScroll.topAnchor),
            chipsStack.bottomAnchor.constraint(equalTo: chipsScroll.bottomAnchor),
            chipsStack.leadingAnchor.constraint(equalTo: chipsScroll.leadingAnchor),
            chipsStack.trailingAnchor.constraint(equalTo: chipsScroll.trailingAnchor),
            chipsStack.heightAnchor.constraint(equalTo: chipsScroll.heightAnchor),
            chipsScroll.heightAnchor.constraint(equalToConstant: 26),
        ])

        let topStack = UIStackView(arrangedSubviews: [modeSegment, infoLabel, chipsScroll])
        topStack.axis = .vertical
        topStack.spacing = 6
        topStack.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(topStack)

        bottomBar.backgroundColor = UIColor(red: 0.06, green: 0.09, blue: 0.14, alpha: 0.92)
        bottomBar.layer.cornerRadius = 18
        bottomBar.layer.borderWidth = 0.7
        bottomBar.layer.borderColor = UIColor.white.withAlphaComponent(0.20).cgColor
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomBar)

        clearAllBtn.setTitle("Clear All", for: .normal)
        clearAllBtn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .semibold)
        clearAllBtn.tintColor = .systemRed
        clearAllBtn.addTarget(self, action: #selector(didTapClearAll), for: .touchUpInside)

        cancelBtn.setTitle("Cancel", for: .normal)
        cancelBtn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .medium)
        cancelBtn.tintColor = UIColor.white.withAlphaComponent(0.8)
        cancelBtn.addTarget(self, action: #selector(didTapCancel), for: .touchUpInside)

        var applyCfg = UIButton.Configuration.filled()
        applyCfg.title = "Done & Apply"
        applyCfg.baseBackgroundColor = .systemCyan
        applyCfg.baseForegroundColor = .black
        applyCfg.cornerStyle = .capsule
        applyCfg.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12)
        applyCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { inc in
            var out = inc
            out.font = .systemFont(ofSize: 12.5, weight: .bold)
            return out
        }
        applyBtn.configuration = applyCfg
        applyBtn.addTarget(self, action: #selector(didTapApply), for: .touchUpInside)

        let bStack = UIStackView(arrangedSubviews: [clearAllBtn, cancelBtn, applyBtn])
        bStack.axis = .horizontal
        bStack.spacing = 16
        bStack.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.addSubview(bStack)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            topStack.topAnchor.constraint(equalTo: topBar.topAnchor, constant: 8),
            topStack.bottomAnchor.constraint(equalTo: topBar.bottomAnchor, constant: -8),
            topStack.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 10),
            topStack.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -10),

            bottomBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            bottomBar.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            bStack.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 8),
            bStack.bottomAnchor.constraint(equalTo: bottomBar.bottomAnchor, constant: -8),
            bStack.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 16),
            bStack.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -16),
        ])
    }

    private func rebuildRegionOverlays() {
        regionBoxViews.forEach { $0.removeFromSuperview() }
        regionBoxViews.removeAll()
        chipsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let bounds = view.bounds
        guard bounds.width > 10, bounds.height > 10 else { return }

        for (idx, box) in watchRegions.enumerated() {
            addZoneView(box: box, isExclude: false, index: idx, in: bounds)
            addChip(box: box, isExclude: false, index: idx)
        }
        for (idx, box) in excludeRegions.enumerated() {
            addZoneView(box: box, isExclude: true, index: idx, in: bounds)
            addChip(box: box, isExclude: true, index: idx)
        }

        if watchRegions.isEmpty && excludeRegions.isEmpty {
            let emptyLbl = UILabel()
            emptyLbl.text = "No regions — translating full screen"
            emptyLbl.font = .systemFont(ofSize: 11, weight: .regular)
            emptyLbl.textColor = UIColor.white.withAlphaComponent(0.6)
            chipsStack.addArrangedSubview(emptyLbl)
        }
    }

    private func addZoneView(box: RealtimeRegionBox, isExclude: Bool, index: Int, in bounds: CGRect) {
        let r = box.rect(in: bounds)
        guard r.width >= 8, r.height >= 8 else { return }

        let v = RegionInteractiveBoxView(
            frame: r,
            title: "\(box.name)\(box.enabled ? "" : " (OFF)")",
            tint: isExclude ? .systemRed : .systemCyan,
            enabled: box.enabled
        )
        v.onTap = { [weak self] in
            self?.presentZoneMenu(isExclude: isExclude, index: index, anchor: v)
        }
        view.insertSubview(v, belowSubview: topBar)
        regionBoxViews.append(v)
    }

    private func addChip(box: RealtimeRegionBox, isExclude: Bool, index: Int) {
        let btn = UIButton(type: .system)
        let prefix = isExclude ? "✕ " : "◎ "
        let suffix = box.enabled ? "" : " [OFF]"
        btn.setTitle("\(prefix)\(box.name)\(suffix)", for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
        let color: UIColor = !box.enabled ? .systemGray : (isExclude ? .systemRed : .systemCyan)
        btn.tintColor = color
        btn.backgroundColor = color.withAlphaComponent(0.16)
        btn.layer.cornerRadius = 11
        btn.layer.borderWidth = 0.6
        btn.layer.borderColor = color.withAlphaComponent(0.55).cgColor
        btn.tag = (isExclude ? 1000 : 0) + index
        btn.addTarget(self, action: #selector(didTapChip(_:)), for: .touchUpInside)
        btn.widthAnchor.constraint(greaterThanOrEqualToConstant: 72).isActive = true
        chipsStack.addArrangedSubview(btn)
    }

    private func presentZoneMenu(isExclude: Bool, index: Int, anchor: UIView) {
        let list = isExclude ? excludeRegions : watchRegions
        guard list.indices.contains(index) else { return }
        let item = list[index]
        let alert = UIAlertController(
            title: item.name,
            message: isExclude ? "Exclude Region (ignored from translation)" : "Watch Region (only translate inside active watch zones)",
            preferredStyle: .actionSheet
        )
        alert.addAction(UIAlertAction(title: item.enabled ? "Deactivate (Pause Region)" : "Activate (Enable Region)", style: .default) { [weak self] _ in
            guard let self else { return }
            if isExclude {
                self.excludeRegions[index].enabled.toggle()
            } else {
                self.watchRegions[index].enabled.toggle()
            }
            self.rebuildRegionOverlays()
        })
        alert.addAction(UIAlertAction(title: "Delete Region", style: .destructive) { [weak self] _ in
            guard let self else { return }
            if isExclude {
                self.excludeRegions.remove(at: index)
            } else {
                self.watchRegions.remove(at: index)
            }
            self.rebuildRegionOverlays()
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = anchor
            pop.sourceRect = anchor.bounds
        }
        present(alert, animated: true)
    }

    @objc private func didTapChip(_ sender: UIButton) {
        let isEx = sender.tag >= 1000
        let idx = isEx ? (sender.tag - 1000) : sender.tag
        presentZoneMenu(isExclude: isEx, index: idx, anchor: sender)
    }

    @objc private func modeChanged() {
        drawingExcludeMode = (modeSegment.selectedSegmentIndex == 1)
        modeSegment.selectedSegmentTintColor = (drawingExcludeMode ? UIColor.systemRed : UIColor.systemCyan).withAlphaComponent(0.38)
    }

    @objc private func handleDrag(_ gesture: UIPanGestureRecognizer) {
        let pt = gesture.location(in: view)
        switch gesture.state {
        case .began:
            if topBar.frame.insetBy(dx: -6, dy: -6).contains(pt)
                || bottomBar.frame.insetBy(dx: -6, dy: -6).contains(pt)
            {
                isDraggingDraft = false
                return
            }
            isDraggingDraft = true
            dragStart = pt
            activeDraftRect = CGRect(origin: pt, size: .zero)
            draftBorderView.layer.borderColor = (drawingExcludeMode ? UIColor.systemRed : UIColor.systemCyan).cgColor
            draftBorderView.backgroundColor = (drawingExcludeMode ? UIColor.systemRed : UIColor.systemCyan).withAlphaComponent(0.14)
            draftBorderView.isHidden = false
            draftBorderView.frame = activeDraftRect
        case .changed:
            guard isDraggingDraft else { return }
            activeDraftRect = CGRect(
                x: min(dragStart.x, pt.x),
                y: min(dragStart.y, pt.y),
                width: abs(pt.x - dragStart.x),
                height: abs(pt.y - dragStart.y)
            ).intersection(view.bounds)
            draftBorderView.frame = activeDraftRect
        case .ended, .cancelled, .failed:
            guard isDraggingDraft else { return }
            isDraggingDraft = false
            draftBorderView.isHidden = true
            guard activeDraftRect.width >= 20, activeDraftRect.height >= 20,
                  view.bounds.width > 1, view.bounds.height > 1
            else { return }
            let norm = CGRect(
                x: activeDraftRect.minX / view.bounds.width,
                y: activeDraftRect.minY / view.bounds.height,
                width: activeDraftRect.width / view.bounds.width,
                height: activeDraftRect.height / view.bounds.height
            )
            if drawingExcludeMode {
                excludeRegions.append(RealtimeRegionBox(name: "Exclude \(excludeRegions.count + 1)", normalizedRect: norm, enabled: true))
            } else {
                watchRegions.append(RealtimeRegionBox(name: "Watch \(watchRegions.count + 1)", normalizedRect: norm, enabled: true))
            }
            rebuildRegionOverlays()
        default:
            isDraggingDraft = false
        }
    }

    @objc private func didTapClearAll() {
        watchRegions.removeAll()
        excludeRegions.removeAll()
        rebuildRegionOverlays()
    }

    @objc private func didTapCancel() {
        closeWith(nil, nil)
    }

    @objc private func didTapApply() {
        closeWith(watchRegions, excludeRegions)
    }

    private func closeWith(_ w: [RealtimeRegionBox]?, _ e: [RealtimeRegionBox]?) {
        ownedWindow?.isHidden = true
        ownedWindow?.rootViewController = nil
        ownedWindow = nil
        sourceWindow?.makeKey()
        onDone(w, e)
    }
}

private final class RegionInteractiveBoxView: UIView {
    var onTap: (() -> Void)?

    init(frame: CGRect, title: String, tint: UIColor, enabled: Bool) {
        super.init(frame: frame)
        let activeTint = enabled ? tint : UIColor.systemGray
        backgroundColor = activeTint.withAlphaComponent(enabled ? 0.14 : 0.06)
        layer.borderWidth = enabled ? 2.0 : 1.0
        layer.borderColor = activeTint.withAlphaComponent(enabled ? 0.90 : 0.55).cgColor
        layer.cornerRadius = 8

        let tagLbl = UILabel()
        tagLbl.text = " \(title) "
        tagLbl.font = .systemFont(ofSize: 10.5, weight: .bold)
        tagLbl.textColor = .white
        tagLbl.backgroundColor = activeTint.withAlphaComponent(enabled ? 0.82 : 0.55)
        tagLbl.layer.cornerRadius = 5
        tagLbl.clipsToBounds = true
        tagLbl.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tagLbl)
        NSLayoutConstraint.activate([
            tagLbl.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            tagLbl.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            tagLbl.heightAnchor.constraint(equalToConstant: 18),
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleTap() {
        onTap?()
    }
}

// MARK: - OCR Detection Inspector & Interactive Threshold Filter

private final class RealtimeOCRInspectorViewController: UIViewController {
    private weak var sourceWindow: UIWindow?
    private let blocks: [DetectedScreenTextBlock]
    private let windowBounds: CGRect
    private var options: RealtimeTranslateOptions
    private let onDone: (RealtimeTranslateOptions?, Bool) -> Void

    var ownedWindow: UIWindow?

    private let dimView = UIView()
    private var boxViews: [UIView] = []
    private let panel = UIView()
    private let minPctLabel = UILabel()
    private let maxPctLabel = UILabel()
    private let confLabel = UILabel()
    private let minPctSlider = UISlider()
    private let maxPctSlider = UISlider()
    private let confSlider = UISlider()
    private let scopeSegment = UISegmentedControl(items: ["This Game Only", "Global Default"])
    private var shouldRescanOnClose = false

    init(
        sourceWindow: UIWindow,
        blocks: [DetectedScreenTextBlock],
        windowBounds: CGRect,
        options: RealtimeTranslateOptions,
        onDone: @escaping (RealtimeTranslateOptions?, Bool) -> Void
    ) {
        self.sourceWindow = sourceWindow
        self.blocks = blocks
        self.windowBounds = windowBounds
        self.options = options
        self.onDone = onDone
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleOrientationDidChange),
            name: UIDevice.orientationDidChangeNotification,
            object: nil
        )

        dimView.backgroundColor = UIColor.black.withAlphaComponent(0.36)
        dimView.frame = view.bounds
        dimView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(dimView)

        setupControlPanel()
        rebuildDetectedBoxes()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        rebuildDetectedBoxes()
    }

    @objc private func handleOrientationDidChange() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
            guard let self, let win = self.ownedWindow, let src = self.sourceWindow else { return }
            if win.frame != src.bounds {
                win.frame = src.bounds
                self.view.setNeedsLayout()
                self.view.layoutIfNeeded()
                self.rebuildDetectedBoxes()
            }
        }
    }

    private func setupControlPanel() {
        let eff = OmniTranslateConfig.shared.effectiveSettings()

        panel.backgroundColor = UIColor(red: 0.06, green: 0.09, blue: 0.14, alpha: 0.94)
        panel.layer.cornerRadius = 16
        panel.layer.borderWidth = 0.8
        panel.layer.borderColor = UIColor.systemMint.withAlphaComponent(0.6).cgColor
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)

        let title = UILabel()
        title.text = "OCR Inspector (\(blocks.count) detected) · Tap any box to filter"
        title.font = .systemFont(ofSize: 12.5, weight: .bold)
        title.textColor = .white

        let closeBtn = UIButton(type: .system)
        closeBtn.setTitle("Done", for: .normal)
        closeBtn.titleLabel?.font = .systemFont(ofSize: 13.5, weight: .bold)
        closeBtn.tintColor = .systemMint
        closeBtn.addTarget(self, action: #selector(didTapDone), for: .touchUpInside)

        let header = UIStackView(arrangedSubviews: [title, UIView(), closeBtn])
        header.axis = .horizontal
        header.alignment = .center

        scopeSegment.selectedSegmentIndex = 0
        scopeSegment.selectedSegmentTintColor = UIColor.systemMint.withAlphaComponent(0.35)
        scopeSegment.setTitleTextAttributes([.foregroundColor: UIColor.white, .font: UIFont.systemFont(ofSize: 11, weight: .semibold)], for: .normal)
        scopeSegment.addTarget(self, action: #selector(scopeSegmentChanged), for: .valueChanged)

        minPctSlider.minimumValue = 0.0
        minPctSlider.maximumValue = 8.0
        minPctSlider.value = Float(min(8.0, eff.minTextHeightPercent))
        minPctSlider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)

        maxPctSlider.minimumValue = 2.0
        maxPctSlider.maximumValue = 35.0
        maxPctSlider.value = Float(eff.maxTextHeightPercent >= 35.0 ? 35.0 : max(2.0, eff.maxTextHeightPercent))
        maxPctSlider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)

        confSlider.minimumValue = 0.0
        confSlider.maximumValue = 0.95
        confSlider.value = Float(eff.minOCRConfidence)
        confSlider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)

        updateSliderLabels()

        let rows = UIStackView(arrangedSubviews: [
            header,
            scopeSegment,
            sliderRow(label: minPctLabel, slider: minPctSlider),
            sliderRow(label: maxPctLabel, slider: maxPctSlider),
            sliderRow(label: confLabel, slider: confSlider),
        ])
        rows.axis = .vertical
        rows.spacing = 6
        rows.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(rows)

        NSLayoutConstraint.activate([
            panel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10),
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            rows.topAnchor.constraint(equalTo: panel.topAnchor, constant: 10),
            rows.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -10),
            rows.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
            rows.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12),
        ])
    }

    private func sliderRow(label: UILabel, slider: UISlider) -> UIStackView {
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = UIColor.white.withAlphaComponent(0.9)
        label.widthAnchor.constraint(equalToConstant: 128).isActive = true
        let row = UIStackView(arrangedSubviews: [label, slider])
        row.axis = .horizontal
        row.spacing = 8
        row.alignment = .center
        return row
    }

    private func updateSliderLabels() {
        minPctLabel.text = String(format: "Min Size: %.1f%%", minPctSlider.value)
        if maxPctSlider.value >= 34.8 {
            maxPctLabel.text = "Max Size: Off"
        } else {
            maxPctLabel.text = String(format: "Max Size: %.1f%%", maxPctSlider.value)
        }
        confLabel.text = "Min Clarity: \(Int(round(confSlider.value * 100)))%"
    }

    @objc private func scopeSegmentChanged() {
        OmniTranslateConfig.shared.reloadIfNeeded(maxAge: 0.2)
        let target = (scopeSegment.selectedSegmentIndex == 0)
            ? OmniTranslateConfig.shared.effectiveSettings()
            : OmniTranslateConfig.shared.settings
        minPctSlider.value = Float(min(8.0, target.minTextHeightPercent))
        maxPctSlider.value = Float(target.maxTextHeightPercent >= 35.0 ? 35.0 : max(2.0, target.maxTextHeightPercent))
        confSlider.value = Float(target.minOCRConfidence)
        updateSliderLabels()
        rebuildDetectedBoxes()
    }

    @objc private func sliderChanged() {
        updateSliderLabels()
        applySlidersToConfig()
        rebuildDetectedBoxes()
    }

    private func applySlidersToConfig() {
        shouldRescanOnClose = true
        let minP = Double(minPctSlider.value)
        let maxP = maxPctSlider.value >= 34.8 ? 100.0 : Double(maxPctSlider.value)
        let conf = Double(confSlider.value)

        if scopeSegment.selectedSegmentIndex == 0 {
            OmniTranslateConfig.shared.updateCurrentAppOverride { ov in
                ov.minTextHeightPercent = minP
                ov.maxTextHeightPercent = maxP
                ov.minOCRConfidence = conf
            }
        } else {
            OmniTranslateConfig.shared.update { s in
                s.minTextHeightPercent = minP
                s.maxTextHeightPercent = maxP
                s.minOCRConfidence = conf
            }
        }
    }

    private func rebuildDetectedBoxes() {
        boxViews.forEach { $0.removeFromSuperview() }
        boxViews.removeAll()

        let activeBounds = (view.bounds.width > 10 && view.bounds.height > 10) ? view.bounds : windowBounds
        let sx = windowBounds.width > 1 ? (activeBounds.width / windowBounds.width) : 1.0
        let sy = windowBounds.height > 1 ? (activeBounds.height / windowBounds.height) : 1.0

        let eff = OmniTranslateConfig.shared.effectiveSettings()
        let excludeRects = options.activeExcludeRects(in: activeBounds)
        let watchRects = options.activeWatchRects(in: activeBounds)

        for (idx, blk) in blocks.enumerated() {
            let scaledRect = (abs(sx - 1.0) < 0.01 && abs(sy - 1.0) < 0.01)
                ? blk.rectInWindow
                : CGRect(
                    x: blk.rectInWindow.origin.x * sx,
                    y: blk.rectInWindow.origin.y * sy,
                    width: blk.rectInWindow.width * sx,
                    height: blk.rectInWindow.height * sy
                )
            let reason = RealtimeScreenTranslator.blockFilterReason(
                blk,
                windowBounds: windowBounds,
                ignorePureNumbers: options.ignorePureNumbers,
                excludeRects: excludeRects.map {
                    CGRect(x: $0.minX / sx, y: $0.minY / sy, width: $0.width / sx, height: $0.height / sy)
                },
                watchRects: watchRects.map {
                    CGRect(x: $0.minX / sx, y: $0.minY / sy, width: $0.width / sx, height: $0.height / sy)
                },
                settings: eff
            )
            let pct = blk.heightPercent(in: windowBounds)
            let pt = Int(round(blk.estimatedPointSize))
            let conf = Int(round(blk.confidence * 100))
            let badgeText = reason == nil
                ? String(format: "%.1f%% · ~%dpt · %d%%", pct, pt, conf)
                : String(format: "SKIP (%@) · %.1f%% · ~%dpt", reason ?? "", pct, pt)

            let color: UIColor = reason == nil ? .systemGreen : .systemYellow
            let box = OCRInspectBoxView(frame: scaledRect, badgeText: badgeText, tint: color, isFiltered: reason != nil)
            box.tag = idx
            box.onTap = { [weak self] in
                self?.presentBlockActions(for: blk, anchor: box)
            }
            view.insertSubview(box, belowSubview: panel)
            boxViews.append(box)
        }
    }

    private func presentBlockActions(for block: DetectedScreenTextBlock, anchor: UIView) {
        let pct = block.heightPercent(in: windowBounds)
        let pt = Int(round(block.estimatedPointSize))
        let conf = Int(round(block.confidence * 100))
        let maxCutoff = max(1.0, pct - 0.3)
        let minCutoff = min(8.0, pct + 0.3)

        let alert = UIAlertController(
            title: String(format: "~%dpt · %.1f%% height · %d%% clarity", pt, pct, conf),
            message: "\"\(block.text.prefix(120))\"",
            preferredStyle: .actionSheet
        )
        alert.addAction(UIAlertAction(title: String(format: "Block All Text ≥ %.1f%% (This Game)", maxCutoff), style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.shouldRescanOnClose = true
            OmniTranslateConfig.shared.updateCurrentAppOverride { $0.maxTextHeightPercent = maxCutoff }
            self.maxPctSlider.value = Float(min(35.0, max(2.0, maxCutoff)))
            self.updateSliderLabels()
            self.rebuildDetectedBoxes()
        })
        alert.addAction(UIAlertAction(title: String(format: "Block All Text ≥ %.1f%% (All Games)", maxCutoff), style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.shouldRescanOnClose = true
            OmniTranslateConfig.shared.update { $0.maxTextHeightPercent = maxCutoff }
            self.maxPctSlider.value = Float(min(35.0, max(2.0, maxCutoff)))
            self.updateSliderLabels()
            self.rebuildDetectedBoxes()
        })
        alert.addAction(UIAlertAction(title: String(format: "Block Small Text ≤ %.1f%% (This Game)", minCutoff), style: .default) { [weak self] _ in
            guard let self else { return }
            self.shouldRescanOnClose = true
            OmniTranslateConfig.shared.updateCurrentAppOverride { $0.minTextHeightPercent = minCutoff }
            self.minPctSlider.value = Float(min(8.0, minCutoff))
            self.updateSliderLabels()
            self.rebuildDetectedBoxes()
        })
        alert.addAction(UIAlertAction(title: "Ignore This Exact Phrase (This Game)", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.shouldRescanOnClose = true
            OmniTranslateConfig.shared.updateCurrentAppOverride { ov in
                var list = ov.ignorePhrases ?? []
                if !list.contains(where: { $0.caseInsensitiveCompare(block.text) == .orderedSame }) {
                    list.append(block.text)
                }
                ov.ignorePhrases = list
            }
            self.rebuildDetectedBoxes()
        })
        alert.addAction(UIAlertAction(title: "Ignore This Exact Phrase (All Games)", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.shouldRescanOnClose = true
            OmniTranslateConfig.shared.update { s in
                if !s.ignorePhrases.contains(where: { $0.caseInsensitiveCompare(block.text) == .orderedSame }) {
                    s.ignorePhrases.append(block.text)
                }
            }
            self.rebuildDetectedBoxes()
        })
        alert.addAction(UIAlertAction(title: "Add Exclude Zone Over This Area", style: .default) { [weak self] _ in
            guard let self, self.windowBounds.width > 1, self.windowBounds.height > 1 else { return }
            self.shouldRescanOnClose = true
            let rect = block.rectInWindow.insetBy(dx: -6, dy: -6).intersection(self.windowBounds)
            let norm = CGRect(
                x: rect.minX / self.windowBounds.width,
                y: rect.minY / self.windowBounds.height,
                width: rect.width / self.windowBounds.width,
                height: rect.height / self.windowBounds.height
            )
            self.options.excludeRegions.append(
                RealtimeRegionBox(name: "Exclude \(self.options.excludeRegions.count + 1)", normalizedRect: norm, enabled: true)
            )
            self.rebuildDetectedBoxes()
        })
        alert.addAction(UIAlertAction(title: "Add Watch Zone Over This Area", style: .default) { [weak self] _ in
            guard let self, self.windowBounds.width > 1, self.windowBounds.height > 1 else { return }
            self.shouldRescanOnClose = true
            let rect = block.rectInWindow.insetBy(dx: -8, dy: -8).intersection(self.windowBounds)
            let norm = CGRect(
                x: rect.minX / self.windowBounds.width,
                y: rect.minY / self.windowBounds.height,
                width: rect.width / self.windowBounds.width,
                height: rect.height / self.windowBounds.height
            )
            self.options.watchRegions.append(
                RealtimeRegionBox(name: "Watch \(self.options.watchRegions.count + 1)", normalizedRect: norm, enabled: true)
            )
            self.rebuildDetectedBoxes()
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = anchor
            pop.sourceRect = anchor.bounds
        }
        present(alert, animated: true)
    }

    @objc private func didTapDone() {
        ownedWindow?.isHidden = true
        ownedWindow?.rootViewController = nil
        ownedWindow = nil
        onDone(options, shouldRescanOnClose)
    }
}

private final class OCRInspectBoxView: UIView {
    var onTap: (() -> Void)?

    init(frame: CGRect, badgeText: String, tint: UIColor, isFiltered: Bool) {
        super.init(frame: frame)
        backgroundColor = tint.withAlphaComponent(isFiltered ? 0.08 : 0.16)
        layer.borderWidth = isFiltered ? 1.0 : 1.8
        layer.borderColor = tint.withAlphaComponent(isFiltered ? 0.60 : 0.95).cgColor
        layer.cornerRadius = 5

        let lbl = UILabel()
        lbl.text = " \(badgeText) "
        lbl.font = .systemFont(ofSize: 9.5, weight: .bold)
        lbl.textColor = .black
        lbl.backgroundColor = tint.withAlphaComponent(0.92)
        lbl.layer.cornerRadius = 3
        lbl.clipsToBounds = true
        lbl.translatesAutoresizingMaskIntoConstraints = false
        addSubview(lbl)
        NSLayoutConstraint.activate([
            lbl.bottomAnchor.constraint(equalTo: topAnchor, constant: -1),
            lbl.leadingAnchor.constraint(equalTo: leadingAnchor),
            lbl.heightAnchor.constraint(equalToConstant: 14),
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleTap() {
        onTap?()
    }
}

// MARK: - In-Game Settings Sheet (Synced with OmniTranslateConfig)

private final class RealtimeGameSettingsController: UIViewController {
    private var options: RealtimeTranslateOptions
    private var glossary: String
    private let onApply: (RealtimeTranslateOptions, String) -> Void

    private var selectedEngine: OmniTranslateEngineKind
    private var selectedProfileID: UUID?
    private var selectedModel: String
    private var selectedVisionModel: String
    private var selectedFallbackModels: [String]
    private var selectedFallbackEngine: OmniTranslateFallbackEngine
    private var selectedLanguage: String
    private var selectedOCREngine: OmniTranslateOCREngine
    private var selectedFontFamily: OmniTranslateFontFamily

    private let languages = OmniTranslateConfig.supportedLanguages

    private let scopeControl = UISegmentedControl(items: ["Global (Sync)", "This App Only"])
    private let scopeHintLbl = UILabel()
    private let resetAppOverridesBtn = UIButton(type: .system)
    private let liveSummaryLbl = UILabel()
    private let tabControl = UISegmentedControl(items: ["Quick", "AI & OCR", "Display", "Filters"])
    private var tabPages: [UIView] = []
    private let scroll = UIScrollView()

    private var profileRowView: UIView?
    private var modelRowView: UIView?
    private var visionModelRowView: UIView?
    private var backupModelsRowView: UIView?
    private weak var offlinePacksDetailLbl: UILabel?

    private let engineBtn = UIButton(type: .system)
    private let profileBtn = UIButton(type: .system)
    private let addProviderBtn = UIButton(type: .system)
    private let modelBtn = UIButton(type: .system)
    private let visionModelBtn = UIButton(type: .system)
    private let backupModelsBtn = UIButton(type: .system)
    private let fallbackBtn = UIButton(type: .system)
    private let testConnBtn = UIButton(type: .system)
    private let testStatusLbl = UILabel()

    private let langBtn = UIButton(type: .system)
    private let ocrEngineBtn = UIButton(type: .system)
    private let recogControl = UISegmentedControl(items: OmniTranslateRecognitionMode.allCases.map(\.shortName))
    private let promptControl = UISegmentedControl(items: ["UI", "RPG", "Manga", "Literal", "Custom"])

    private let styleControl = UISegmentedControl(items: OmniTranslateOverlayStyle.allCases.map(\.shortHUDTitle))
    private let layoutControl = UISegmentedControl(items: RealtimeLayoutMode.allCases.map(\.displayTitle))
    private let fontFamilyBtn = UIButton(type: .system)
    private let fontSizeModeControl = UISegmentedControl(items: ["Auto-Fit", "Fixed Size"])
    private let speedControl = UISegmentedControl(items: ["Fast 0.55s", "Normal 1.0s", "Eco 2.0s"])

    private let bgAlphaSlider = UISlider()
    private let textAlphaSlider = UISlider()
    private let fontScaleSlider = UISlider()
    private let fixedFontSlider = UISlider()
    private let minPctSlider = UISlider()
    private let maxPctSlider = UISlider()
    private let confSlider = UISlider()

    private let bgAlphaLbl = UILabel()
    private let textAlphaLbl = UILabel()
    private let fontSizeLbl = UILabel()
    private let minPctLbl = UILabel()
    private let maxPctLbl = UILabel()
    private let confLbl = UILabel()

    private let ocrAutoDetectSwitch = UISwitch()
    private let typewriterDebounceSwitch = UISwitch()
    private let persistentCacheSwitch = UISwitch()
    private let instantClearSwitch = UISwitch()
    private let matchInkSwitch = UISwitch()
    private let dualLangSwitch = UISwitch()
    private let ignoreNumbersSwitch = UISwitch()
    private let passThroughSwitch = UISwitch()
    private let showGuidesSwitch = UISwitch()
    private let blurEffectSwitch = UISwitch()
    private let glossaryField = UITextView()
    private var didTapClearCache = false

    var onClearCache: (() -> Void)?
    var onOpenRegionManager: (() -> Void)?
    var onOpenOCRInspector: (() -> Void)?

    init(
        options: RealtimeTranslateOptions,
        glossary: String,
        onApply: @escaping (RealtimeTranslateOptions, String) -> Void
    ) {
        OmniTranslateConfig.shared.reload()
        self.options = options
        self.glossary = glossary
        self.onApply = onApply
        let eff = OmniTranslateConfig.shared.effectiveSettings()
        self.selectedEngine = eff.engineKind
        self.selectedProfileID = eff.activeProfileID
        self.selectedModel = eff.model
        self.selectedVisionModel = eff.visionModel
        self.selectedFallbackModels = eff.fallbackModels
        self.selectedFallbackEngine = eff.fallbackEngine
        self.selectedLanguage = eff.defaultTargetLanguage.isEmpty ? "Vietnamese" : eff.defaultTargetLanguage
        self.selectedOCREngine = eff.ocrEngine
        self.selectedFontFamily = eff.fontFamily
        super.init(nibName: nil, bundle: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.06, green: 0.08, blue: 0.12, alpha: 1.0)
        OmniTranslateConfig.shared.reload()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleExternalConfigUpdate),
            name: OmniTranslateConfig.settingsDidUpdateNotification,
            object: nil
        )

        let global = OmniTranslateConfig.shared.settings
        let bid = Bundle.main.bundleIdentifier ?? ""
        let currentOv = bid.isEmpty ? nil : global.appOverrides.first(where: { $0.bundleID.caseInsensitiveCompare(bid) == .orderedSame })
        let hasAppOverride = (currentOv?.overrideCount ?? 0) > 0

        let closeBtn = UIButton(type: .system)
        closeBtn.setTitle("Close", for: .normal)
        closeBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        closeBtn.tintColor = UIColor.white.withAlphaComponent(0.75)
        closeBtn.addTarget(self, action: #selector(didTapCancel), for: .touchUpInside)

        let titleLbl = UILabel()
        titleLbl.text = "OmniTranslate"
        titleLbl.font = .systemFont(ofSize: 16, weight: .bold)
        titleLbl.textColor = .white

        let doneBtn = UIButton(type: .system)
        var doneCfg = UIButton.Configuration.filled()
        doneCfg.title = "Apply"
        doneCfg.baseBackgroundColor = .systemCyan
        doneCfg.baseForegroundColor = .black
        doneCfg.cornerStyle = .capsule
        doneCfg.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14)
        doneCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { inc in
            var out = inc
            out.font = .systemFont(ofSize: 13.5, weight: .bold)
            return out
        }
        doneBtn.configuration = doneCfg
        doneBtn.addTarget(self, action: #selector(didTapDone), for: .touchUpInside)

        let header = UIStackView(arrangedSubviews: [closeBtn, UIView(), titleLbl, UIView(), doneBtn])
        header.axis = .horizontal
        header.alignment = .center

        scopeControl.selectedSegmentIndex = hasAppOverride ? 1 : 0
        styleSegmented(scopeControl, tint: UIColor.systemCyan.withAlphaComponent(0.36))
        scopeControl.addTarget(self, action: #selector(scopeChanged), for: .valueChanged)

        scopeHintLbl.font = .systemFont(ofSize: 11, weight: .regular)
        scopeHintLbl.textColor = UIColor.white.withAlphaComponent(0.65)
        scopeHintLbl.numberOfLines = 1

        resetAppOverridesBtn.setTitle("Reset", for: .normal)
        resetAppOverridesBtn.titleLabel?.font = .systemFont(ofSize: 11, weight: .bold)
        resetAppOverridesBtn.tintColor = .systemOrange
        resetAppOverridesBtn.setContentHuggingPriority(.required, for: .horizontal)
        resetAppOverridesBtn.addTarget(self, action: #selector(didTapResetAppOverrides), for: .touchUpInside)

        let scopeHintRow = UIStackView(arrangedSubviews: [scopeHintLbl, resetAppOverridesBtn])
        scopeHintRow.axis = .horizontal
        scopeHintRow.spacing = 8
        scopeHintRow.alignment = .center

        liveSummaryLbl.font = .systemFont(ofSize: 11, weight: .semibold)
        liveSummaryLbl.textColor = .systemCyan
        liveSummaryLbl.backgroundColor = UIColor.systemCyan.withAlphaComponent(0.11)
        liveSummaryLbl.layer.cornerRadius = 8
        liveSummaryLbl.layer.borderWidth = 0.6
        liveSummaryLbl.layer.borderColor = UIColor.systemCyan.withAlphaComponent(0.28).cgColor
        liveSummaryLbl.clipsToBounds = true
        liveSummaryLbl.textAlignment = .center
        liveSummaryLbl.heightAnchor.constraint(equalToConstant: 24).isActive = true

        tabControl.selectedSegmentIndex = 0
        styleSegmented(tabControl, tint: UIColor.systemCyan.withAlphaComponent(0.40))
        tabControl.addTarget(self, action: #selector(tabChanged), for: .valueChanged)

        let topChrome = UIStackView(arrangedSubviews: [header, scopeControl, scopeHintRow, liveSummaryLbl, tabControl])
        topChrome.axis = .vertical
        topChrome.spacing = 8
        topChrome.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topChrome)

        let topDivider = UIView()
        topDivider.backgroundColor = UIColor.white.withAlphaComponent(0.09)
        topDivider.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topDivider)

        updateScopeHint()

        for btn in [engineBtn, profileBtn, modelBtn, visionModelBtn, backupModelsBtn, fallbackBtn, langBtn, ocrEngineBtn, fontFamilyBtn] {
            styleRowValueButton(btn)
        }
        var addCfg = UIButton.Configuration.filled()
        addCfg.title = "+ Add"
        addCfg.baseBackgroundColor = UIColor.systemGreen.withAlphaComponent(0.22)
        addCfg.baseForegroundColor = .systemGreen
        addCfg.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 9, bottom: 5, trailing: 9)
        addCfg.background.cornerRadius = 7
        addCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .systemFont(ofSize: 11.5, weight: .bold)
            return out
        }
        addProviderBtn.configuration = addCfg
        addProviderBtn.setContentHuggingPriority(.required, for: .horizontal)
        addProviderBtn.setContentCompressionResistancePriority(.required, for: .horizontal)

        engineBtn.addTarget(self, action: #selector(didTapEnginePicker), for: .touchUpInside)
        profileBtn.addTarget(self, action: #selector(didTapProfilePicker), for: .touchUpInside)
        addProviderBtn.addTarget(self, action: #selector(didTapAddProvider), for: .touchUpInside)
        modelBtn.addTarget(self, action: #selector(didTapModelPicker), for: .touchUpInside)
        visionModelBtn.addTarget(self, action: #selector(didTapVisionModelPicker), for: .touchUpInside)
        backupModelsBtn.addTarget(self, action: #selector(didTapBackupModels), for: .touchUpInside)
        fallbackBtn.addTarget(self, action: #selector(didTapFallbackPicker), for: .touchUpInside)
        langBtn.addTarget(self, action: #selector(didTapLanguagePicker), for: .touchUpInside)
        ocrEngineBtn.addTarget(self, action: #selector(didTapOCREnginePicker), for: .touchUpInside)
        fontFamilyBtn.addTarget(self, action: #selector(didTapFontFamilyPicker), for: .touchUpInside)

        testConnBtn.setTitle("Test Active AI Connection", for: .normal)
        testConnBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        testConnBtn.tintColor = .black
        testConnBtn.backgroundColor = UIColor.systemCyan.withAlphaComponent(0.90)
        testConnBtn.layer.cornerRadius = 8
        testConnBtn.heightAnchor.constraint(equalToConstant: 36).isActive = true
        testConnBtn.addTarget(self, action: #selector(didTapTestConnection), for: .touchUpInside)

        testStatusLbl.font = .systemFont(ofSize: 11.5, weight: .medium)
        testStatusLbl.numberOfLines = 2
        testStatusLbl.isHidden = true

        styleSegmented(recogControl)
        styleSegmented(promptControl)
        styleSegmented(styleControl)
        styleSegmented(layoutControl)
        styleSegmented(fontSizeModeControl)
        fontSizeModeControl.addTarget(self, action: #selector(fontSizeModeChanged), for: .valueChanged)
        styleSegmented(speedControl)

        bgAlphaSlider.minimumValue = 0.0
        bgAlphaSlider.maximumValue = 1.0
        bgAlphaSlider.addTarget(self, action: #selector(updateDynamicLabels), for: .valueChanged)

        textAlphaSlider.minimumValue = 0.20
        textAlphaSlider.maximumValue = 1.0
        textAlphaSlider.addTarget(self, action: #selector(updateDynamicLabels), for: .valueChanged)

        fontScaleSlider.minimumValue = 0.70
        fontScaleSlider.maximumValue = 2.20
        fontScaleSlider.addTarget(self, action: #selector(updateDynamicLabels), for: .valueChanged)

        fixedFontSlider.minimumValue = 9
        fixedFontSlider.maximumValue = 48
        fixedFontSlider.addTarget(self, action: #selector(updateDynamicLabels), for: .valueChanged)

        minPctSlider.minimumValue = 0.0
        minPctSlider.maximumValue = 8.0
        minPctSlider.addTarget(self, action: #selector(updateDynamicLabels), for: .valueChanged)

        maxPctSlider.minimumValue = 2.0
        maxPctSlider.maximumValue = 35.0
        maxPctSlider.addTarget(self, action: #selector(updateDynamicLabels), for: .valueChanged)

        confSlider.minimumValue = 0.0
        confSlider.maximumValue = 0.95
        confSlider.addTarget(self, action: #selector(updateDynamicLabels), for: .valueChanged)

        glossaryField.text = glossary
        glossaryField.font = .systemFont(ofSize: 13)
        glossaryField.textColor = .white
        glossaryField.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        glossaryField.layer.cornerRadius = 8
        glossaryField.heightAnchor.constraint(equalToConstant: 78).isActive = true

        let manageRegionsBtn = makeActionRow(
            title: "Watch & Exclude Regions",
            icon: "crop",
            detail: "\(options.watchRegions.count) watch · \(options.excludeRegions.count) exclude ›",
            tint: .systemCyan,
            target: self,
            action: #selector(didTapManageRegions)
        )
        let inspectOCRBtn = makeActionRow(
            title: "OCR Size & Clarity Inspector",
            icon: "doc.text.magnifyingglass",
            detail: "Live Screen ›",
            tint: .systemMint,
            target: self,
            action: #selector(didTapInspectOCR)
        )

        let offlinePacksBtn = makeActionRow(
            title: "Offline Language Packs",
            icon: "arrow.down.circle.fill",
            detail: "\(OfflineTranslationManager.shared.downloadedPacks.count) pack(s) ›",
            tint: .systemMint,
            target: self,
            action: #selector(didTapOfflinePacks)
        )
        offlinePacksDetailLbl = offlinePacksBtn.viewWithTag(0x4F5444) as? UILabel

        let clearCacheBtn = UIButton(type: .system)
        clearCacheBtn.setTitle("Clear Translation Memory Cache", for: .normal)
        clearCacheBtn.tintColor = .systemOrange
        clearCacheBtn.contentHorizontalAlignment = .left
        clearCacheBtn.titleLabel?.font = .systemFont(ofSize: 13.5, weight: .semibold)
        clearCacheBtn.addTarget(self, action: #selector(didTapClearCacheBtn(_:)), for: .touchUpInside)

        let langRow = makePickerRow(title: "Target Language", button: langBtn)
        let engineRow = makePickerRow(title: "Translation Engine", button: engineBtn)
        let profRow = makePickerRow(title: "AI Profile", button: profileBtn, extraButton: addProviderBtn)
        let modRow = makePickerRow(title: "Model", button: modelBtn)
        let visionModRow = makePickerRow(title: "Vision Model", button: visionModelBtn)
        let backupRow = makePickerRow(title: "Backup Models", button: backupModelsBtn)
        let fallbackRow = makePickerRow(title: "Fallback Free", button: fallbackBtn)
        let ocrRow = makePickerRow(title: "OCR Engine", button: ocrEngineBtn)
        let fontRow = makePickerRow(title: "Font Family", button: fontFamilyBtn)
        let autoDetectRow = switchRow("Auto-Detect OCR Language (iOS 16+)", toggle: ocrAutoDetectSwitch)
        autoDetectRow.isHidden = !OmniTranslateSystemCapabilities.isIOS16OrLater

        profileRowView = profRow
        modelRowView = modRow
        visionModelRowView = visionModRow
        backupModelsRowView = backupRow

        populateControls(from: hasAppOverride ? OmniTranslateConfig.shared.effectiveSettings() : global)

        // Tab 0: Quick (most used everyday controls in one screen)
        let quickSetupCard = makeCard(title: "ESSENTIALS", icon: "sparkles", accent: .systemCyan, arranged: [
            langRow,
            engineRow,
            profRow,
            modRow,
            offlinePacksBtn,
        ])
        let quickBehaviorCard = makeCard(title: "PIPELINE, LAYOUT & SPEED", icon: "bolt.fill", accent: .systemTeal, arranged: [
            subLabel("Recognition Pipeline"), recogControl,
            subLabel("Overlay Layout"), layoutControl,
            subLabel("Background Style"), styleControl,
            subLabel("Scan Speed"), speedControl,
        ])
        let quickPage = makePageStack([quickSetupCard, quickBehaviorCard])

        // Tab 1: AI & OCR
        let aiChainCard = makeCard(title: "AI FALLBACK & CONNECTION", icon: "cpu", accent: .systemBlue, arranged: [
            visionModRow,
            backupRow,
            fallbackRow,
            testConnBtn,
            testStatusLbl,
        ])
        let ocrPromptCard = makeCard(title: "OCR ENGINE & PROMPT", icon: "text.viewfinder", accent: .systemOrange, arranged: [
            ocrRow,
            autoDetectRow,
            subLabel("Translation Prompt Style"), promptControl,
        ])
        let glossaryCard = makeCard(title: "GAME GLOSSARY & CACHE", icon: "book.closed.fill", accent: .systemPurple, arranged: [
            subLabel("One entry per line (Original = Translation)"),
            glossaryField,
            clearCacheBtn,
        ])
        let aiOcrPage = makePageStack([aiChainCard, ocrPromptCard, glossaryCard])

        // Tab 2: Display
        let typographyCard = makeCard(title: "TYPOGRAPHY", icon: "textformat", accent: .systemPink, arranged: [
            fontRow,
            subLabel("Text Size Mode"), fontSizeModeControl,
            fontSizeLbl, fontScaleSlider, fixedFontSlider,
            switchRow("Match Original Text Ink Color", toggle: matchInkSwitch),
        ])
        let overlayCard = makeCard(title: "TRANSPARENCY & EFFECTS", icon: "paintbrush.fill", accent: .systemIndigo, arranged: [
            bgAlphaLbl, bgAlphaSlider,
            textAlphaLbl, textAlphaSlider,
            switchRow("Dual-Language in Subtitle Box", toggle: dualLangSwitch),
            switchRow("Instant Clear Old Text on Change", toggle: instantClearSwitch),
            switchRow("Enable Blur Effect (Higher GPU)", toggle: blurEffectSwitch),
        ])
        let displayPage = makePageStack([typographyCard, overlayCard])

        // Tab 3: Filters & Tools
        let thresholdsCard = makeCard(title: "SIZE & CLARITY FILTERS", icon: "slider.horizontal.3", accent: .systemMint, arranged: [
            minPctLbl, minPctSlider,
            maxPctLbl, maxPctSlider,
            confLbl, confSlider,
        ])
        let noiseCard = makeCard(title: "NOISE, DEBOUNCE & CACHE", icon: "wand.and.stars", accent: .systemGreen, arranged: [
            switchRow("Ignore Pure Numbers / FPS / HP", toggle: ignoreNumbersSwitch),
            switchRow("Wait for Typewriter Text to Finish", toggle: typewriterDebounceSwitch),
            switchRow("Persistent Disk Translation Cache", toggle: persistentCacheSwitch),
        ])
        let toolsCard = makeCard(title: "SCREEN REGIONS & TOUCH", icon: "hand.tap.fill", accent: .systemCyan, arranged: [
            switchRow("Show Region Outlines on Screen", toggle: showGuidesSwitch),
            switchRow("Pass-Through Touches to Game", toggle: passThroughSwitch),
            manageRegionsBtn,
            inspectOCRBtn,
        ])
        let filtersPage = makePageStack([thresholdsCard, noiseCard, toolsCard])

        tabPages = [quickPage, aiOcrPage, displayPage, filtersPage]
        updateVisibleTab()

        scroll.keyboardDismissMode = .interactive
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)

        let dismissTap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        dismissTap.cancelsTouchesInView = false
        scroll.addGestureRecognizer(dismissTap)

        let stack = UIStackView(arrangedSubviews: tabPages)
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        NSLayoutConstraint.activate([
            topChrome.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            topChrome.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            topChrome.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),

            topDivider.topAnchor.constraint(equalTo: topChrome.bottomAnchor, constant: 8),
            topDivider.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topDivider.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topDivider.heightAnchor.constraint(equalToConstant: 0.6),

            scroll.topAnchor.constraint(equalTo: topDivider.bottomAnchor, constant: 10),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),

            stack.topAnchor.constraint(equalTo: scroll.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.widthAnchor),
        ])
    }

    @objc private func tabChanged() {
        updateVisibleTab()
        scroll.setContentOffset(.zero, animated: false)
    }

    private func updateVisibleTab() {
        let selected = tabControl.selectedSegmentIndex
        for (idx, page) in tabPages.enumerated() {
            page.isHidden = (idx != selected)
        }
    }

    private func makePageStack(_ cards: [UIView]) -> UIView {
        let stack = UIStackView(arrangedSubviews: cards)
        stack.axis = .vertical
        stack.spacing = 12
        return stack
    }

    private func styleSegmented(_ seg: UISegmentedControl, tint: UIColor = UIColor.systemCyan.withAlphaComponent(0.32)) {
        seg.selectedSegmentTintColor = tint
        seg.setTitleTextAttributes([.foregroundColor: UIColor.white.withAlphaComponent(0.78), .font: UIFont.systemFont(ofSize: 11.5, weight: .semibold)], for: .normal)
        seg.setTitleTextAttributes([.foregroundColor: UIColor.white, .font: UIFont.systemFont(ofSize: 11.5, weight: .bold)], for: .selected)
    }

    private func styleRowValueButton(_ btn: UIButton) {
        btn.contentHorizontalAlignment = .trailing
        btn.titleLabel?.font = .systemFont(ofSize: 13.5, weight: .semibold)
        btn.titleLabel?.lineBreakMode = .byTruncatingMiddle
        btn.tintColor = .systemCyan
    }

    private func makePickerRow(title: String, button: UIButton, extraButton: UIButton? = nil) -> UIView {
        let row = UIView()
        row.backgroundColor = UIColor.white.withAlphaComponent(0.065)
        row.layer.cornerRadius = 9
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true

        let titleLbl = UILabel()
        titleLbl.text = title
        titleLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        titleLbl.textColor = .white
        titleLbl.setContentCompressionResistancePriority(.required, for: .horizontal)
        titleLbl.setContentHuggingPriority(.required, for: .horizontal)

        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        var arranged: [UIView] = [titleLbl, button]
        if let extraButton {
            arranged.append(extraButton)
        }
        let hStack = UIStackView(arrangedSubviews: arranged)
        hStack.axis = .horizontal
        hStack.spacing = 8
        hStack.alignment = .center
        hStack.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(hStack)

        NSLayoutConstraint.activate([
            hStack.topAnchor.constraint(equalTo: row.topAnchor, constant: 4),
            hStack.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -4),
            hStack.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12),
            hStack.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -10),
        ])
        return row
    }

    private func makeActionRow(title: String, icon: String, detail: String, tint: UIColor, target: Any, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        btn.backgroundColor = UIColor.white.withAlphaComponent(0.065)
        btn.layer.cornerRadius = 10
        btn.heightAnchor.constraint(equalToConstant: 42).isActive = true
        btn.addTarget(target, action: action, for: .touchUpInside)

        let iconView = UIImageView(image: UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13.5, weight: .semibold)))
        iconView.tintColor = tint
        iconView.contentMode = .scaleAspectFit
        iconView.isUserInteractionEnabled = false
        iconView.widthAnchor.constraint(equalToConstant: 18).isActive = true

        let leftLbl = UILabel()
        leftLbl.text = title
        leftLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        leftLbl.textColor = .white
        leftLbl.isUserInteractionEnabled = false

        let rightLbl = UILabel()
        rightLbl.tag = 0x4F5444
        rightLbl.text = detail
        rightLbl.font = .systemFont(ofSize: 12.5, weight: .semibold)
        rightLbl.textColor = tint
        rightLbl.isUserInteractionEnabled = false

        let stack = UIStackView(arrangedSubviews: [iconView, leftLbl, UIView(), rightLbl])
        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        btn.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: btn.topAnchor),
            stack.bottomAnchor.constraint(equalTo: btn.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: btn.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: btn.trailingAnchor, constant: -12),
        ])
        return btn
    }

    private func makeCard(title: String, icon: String, accent: UIColor, arranged: [UIView]) -> UIView {
        let box = UIView()
        box.backgroundColor = UIColor.white.withAlphaComponent(0.05)
        box.layer.cornerRadius = 14
        box.layer.borderWidth = 0.65
        box.layer.borderColor = UIColor.white.withAlphaComponent(0.10).cgColor

        let iconBadge = UIView()
        iconBadge.backgroundColor = accent.withAlphaComponent(0.16)
        iconBadge.layer.cornerRadius = 6
        iconBadge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconBadge.widthAnchor.constraint(equalToConstant: 20),
            iconBadge.heightAnchor.constraint(equalToConstant: 20),
        ])

        let iconView = UIImageView(image: UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 10.5, weight: .bold)))
        iconView.tintColor = accent
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconBadge.addSubview(iconView)
        NSLayoutConstraint.activate([
            iconView.centerXAnchor.constraint(equalTo: iconBadge.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconBadge.centerYAnchor),
        ])

        let headerLbl = UILabel()
        headerLbl.text = title
        headerLbl.font = .systemFont(ofSize: 11, weight: .bold)
        headerLbl.textColor = accent.withAlphaComponent(0.95)

        let headerRow = UIStackView(arrangedSubviews: [iconBadge, headerLbl, UIView()])
        headerRow.axis = .horizontal
        headerRow.spacing = 7
        headerRow.alignment = .center

        let stack = UIStackView(arrangedSubviews: [headerRow] + arranged)
        stack.axis = .vertical
        stack.spacing = 9
        stack.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: box.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -12),
        ])
        return box
    }

    private func subLabel(_ title: String) -> UILabel {
        let l = UILabel()
        l.text = title
        l.font = .systemFont(ofSize: 11.5, weight: .semibold)
        l.textColor = UIColor.white.withAlphaComponent(0.72)
        return l
    }

    private func refreshEngineButtons() {
        let profiles = OmniTranslateConfig.shared.settings.providerProfiles
        let activeProf = profiles.first(where: { $0.id == selectedProfileID }) ?? profiles.first
        let isAI = (selectedEngine == .auto || selectedEngine == .customAIProfile)
        engineBtn.setTitle("\(selectedEngine.shortName) ▾", for: .normal)
        profileRowView?.isHidden = !isAI
        modelRowView?.isHidden = !isAI
        visionModelRowView?.isHidden = !isAI
        backupModelsRowView?.isHidden = !isAI
        profileBtn.setTitle("\(activeProf?.name ?? "Default") ▾", for: .normal)
        modelBtn.setTitle("\(selectedModel.isEmpty ? (activeProf?.model ?? "gpt-4o-mini") : selectedModel) ▾", for: .normal)
        let visionLabel = selectedVisionModel.isEmpty ? "Same as Model" : selectedVisionModel
        visionModelBtn.setTitle("\(visionLabel) ▾", for: .normal)
        let fbLabel = selectedFallbackModels.isEmpty ? "None" : "\(selectedFallbackModels.count) backup"
        backupModelsBtn.setTitle("\(fbLabel) ▾", for: .normal)
        fallbackBtn.setTitle("\(selectedFallbackEngine.displayName) ▾", for: .normal)
        if selectedEngine == .offlinePack {
            testConnBtn.setTitle("Test Offline Language Pack", for: .normal)
        } else if isAI {
            testConnBtn.setTitle("Test Active AI Connection", for: .normal)
        } else {
            testConnBtn.setTitle("Test \(selectedEngine.shortName)", for: .normal)
        }
        let packCount = OfflineTranslationManager.shared.downloadedPacks.count
        let memCount = OfflineTranslationManager.shared.cachedMemoryCount
        if packCount == 0 && selectedEngine == .offlinePack {
            offlinePacksDetailLbl?.text = "Tap to download ›"
            offlinePacksDetailLbl?.textColor = .systemOrange
        } else {
            offlinePacksDetailLbl?.text = memCount > 0 ? "\(packCount) pack(s) · \(memCount) mem ›" : "\(packCount) pack(s) ›"
            offlinePacksDetailLbl?.textColor = .systemMint
        }
        langBtn.setTitle("\(selectedLanguage) ▾", for: .normal)
        ocrEngineBtn.setTitle("\(selectedOCREngine.shortName) ▾", for: .normal)
        fontFamilyBtn.setTitle("\(selectedFontFamily.displayName) ▾", for: .normal)

        let modelDisplay = selectedModel.isEmpty ? (activeProf?.model ?? "gpt-4o-mini") : selectedModel
        let engineSummary = isAI ? "\(activeProf?.name ?? "AI"): \(modelDisplay)" : selectedEngine.shortName
        liveSummaryLbl.text = "  \(engineSummary)  ·  → \(selectedLanguage)  ·  \(selectedOCREngine.shortName)  "
    }

    private func populateControls(from src: OmniTranslateSettings) {
        selectedEngine = src.engineKind
        selectedProfileID = src.activeProfileID
        selectedModel = src.model
        selectedVisionModel = src.visionModel
        selectedFallbackModels = src.fallbackModels
        selectedFallbackEngine = src.fallbackEngine
        selectedLanguage = src.defaultTargetLanguage.isEmpty ? "Vietnamese" : src.defaultTargetLanguage
        selectedOCREngine = src.ocrEngine
        selectedFontFamily = src.fontFamily

        recogControl.selectedSegmentIndex = OmniTranslateRecognitionMode.allCases.firstIndex(of: src.recognitionMode) ?? 0
        promptControl.selectedSegmentIndex = OmniTranslatePromptStyle.allCases.firstIndex(of: src.promptStyle) ?? 0
        styleControl.selectedSegmentIndex = OmniTranslateOverlayStyle.allCases.firstIndex(of: src.defaultOverlayStyle) ?? 0
        let layoutMode = RealtimeLayoutMode(rawValue: src.defaultLayoutModeRaw) ?? .tightInPlace
        layoutControl.selectedSegmentIndex = RealtimeLayoutMode.allCases.firstIndex(of: layoutMode) ?? 0
        fontSizeModeControl.selectedSegmentIndex = (src.fontSizeMode == .fixed) ? 1 : 0

        if src.defaultScanIntervalSeconds < 0.8 {
            speedControl.selectedSegmentIndex = 0
        } else if src.defaultScanIntervalSeconds > 1.5 {
            speedControl.selectedSegmentIndex = 2
        } else {
            speedControl.selectedSegmentIndex = 1
        }

        bgAlphaSlider.value = Float(src.bgOpacity)
        textAlphaSlider.value = Float(src.textOpacity)
        fontScaleSlider.value = Float(min(2.20, max(0.70, src.autoFontScale)))
        fixedFontSlider.value = Float(min(48, max(9, src.fixedFontSize)))
        minPctSlider.value = Float(min(8.0, src.minTextHeightPercent))
        maxPctSlider.value = Float(src.maxTextHeightPercent >= 35.0 ? 35.0 : max(2.0, src.maxTextHeightPercent))
        confSlider.value = Float(src.minOCRConfidence)

        ocrAutoDetectSwitch.isOn = src.ocrAutoDetectLanguage
        typewriterDebounceSwitch.isOn = src.typewriterDebounceEnabled
        persistentCacheSwitch.isOn = src.persistentCacheEnabled
        instantClearSwitch.isOn = src.instantClearOnChange
        matchInkSwitch.isOn = (src.textColorMode == .autoOriginalInk)
        dualLangSwitch.isOn = src.dualLanguageSubtitle
        ignoreNumbersSwitch.isOn = src.ignorePureNumbers
        passThroughSwitch.isOn = src.defaultPassThroughTouches
        showGuidesSwitch.isOn = src.showRegionGuides
        blurEffectSwitch.isOn = src.enableOverlayBlur

        refreshEngineButtons()
        fontSizeModeChanged()
    }

    @objc private func handleExternalConfigUpdate() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.refreshEngineButtons()
            self.updateScopeHint()
        }
    }

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    @objc private func scopeChanged() {
        OmniTranslateConfig.shared.reloadIfNeeded(maxAge: 0.2)
        updateScopeHint()
        let src = (scopeControl.selectedSegmentIndex == 0)
            ? OmniTranslateConfig.shared.settings
            : OmniTranslateConfig.shared.effectiveSettings()
        populateControls(from: src)
    }

    private func updateScopeHint() {
        let bid = Bundle.main.bundleIdentifier ?? ""
        let ovCount = OmniTranslateConfig.shared.settings.appOverrides.first(where: { $0.bundleID.caseInsensitiveCompare(bid) == .orderedSame })?.overrideCount ?? 0
        if scopeControl.selectedSegmentIndex == 0 {
            scopeHintLbl.text = "Global Sync · applies across apps & Settings"
        } else {
            scopeHintLbl.text = "This App Only · \(ovCount) custom override(s)"
        }
        resetAppOverridesBtn.isHidden = (scopeControl.selectedSegmentIndex != 1 || ovCount == 0)
    }

    @objc private func fontSizeModeChanged() {
        let isFixed = (fontSizeModeControl.selectedSegmentIndex == 1)
        fontScaleSlider.isHidden = isFixed
        fixedFontSlider.isHidden = !isFixed
        updateDynamicLabels()
    }

    @objc private func didTapResetAppOverrides() {
        OmniTranslateConfig.shared.resetCurrentAppOverrides(keepGlossary: true)
        scopeControl.selectedSegmentIndex = 0
        updateScopeHint()
        populateControls(from: OmniTranslateConfig.shared.effectiveSettings())
    }

    @objc private func didTapEnginePicker() {
        let alert = UIAlertController(title: "Select Primary Engine", message: nil, preferredStyle: .actionSheet)
        for kind in OmniTranslateEngineKind.allCases {
            let mark = kind == selectedEngine ? "✓ " : ""
            alert.addAction(UIAlertAction(title: "\(mark)\(kind.displayName)", style: .default) { [weak self] _ in
                self?.selectedEngine = kind
                self?.refreshEngineButtons()
            })
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = engineBtn
            pop.sourceRect = engineBtn.bounds
        }
        present(alert, animated: true)
    }

    @objc private func didTapProfilePicker() {
        OmniTranslateConfig.shared.reload()
        let profiles = OmniTranslateConfig.shared.settings.providerProfiles
        let alert = UIAlertController(title: "Select AI Provider Profile", message: nil, preferredStyle: .actionSheet)
        for p in profiles {
            let mark = p.id == selectedProfileID ? "✓ " : ""
            let isLocal = p.baseURL.contains("127.0.0.1") || p.baseURL.contains("localhost")
            let keyBadge = p.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLocal ? " (No Key)" : ""
            alert.addAction(UIAlertAction(title: "\(mark)\(p.name) (\(p.model))\(keyBadge)", style: .default) { [weak self] _ in
                self?.selectedProfileID = p.id
                self?.selectedModel = p.model
                self?.selectedVisionModel = p.visionModel
                self?.selectedFallbackModels = p.fallbackModels
                self?.refreshEngineButtons()
            })
        }
        if let activeProf = profiles.first(where: { $0.id == selectedProfileID }) ?? profiles.first {
            alert.addAction(UIAlertAction(title: "Edit \(activeProf.name) URL / API Key...", style: .default) { [weak self] _ in
                self?.promptEditActiveProfile(activeProf)
            })
        }
        alert.addAction(UIAlertAction(title: "+ Add New AI Provider...", style: .default) { [weak self] _ in
            self?.presentQuickAddProviderSheet()
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = profileBtn
            pop.sourceRect = profileBtn.bounds
        }
        present(alert, animated: true)
    }

    private func promptEditActiveProfile(_ profile: OmniTranslateProviderProfile) {
        let prompt = UIAlertController(
            title: "Edit \(profile.name)",
            message: "Changes sync immediately with Settings → OmniTranslate.",
            preferredStyle: .alert
        )
        prompt.addTextField { tf in
            tf.placeholder = "Base URL"
            tf.text = profile.baseURL
            tf.autocapitalizationType = .none
            tf.autocorrectionType = .no
            tf.keyboardType = .URL
        }
        prompt.addTextField { tf in
            tf.placeholder = "API Key (leave unchanged or enter new)"
            tf.text = profile.apiKey
            tf.isSecureTextEntry = true
            tf.autocapitalizationType = .none
            tf.autocorrectionType = .no
        }
        prompt.addAction(UIAlertAction(title: "Save", style: .default) { [weak self] _ in
            let fields = prompt.textFields ?? []
            let url = (fields.indices.contains(0) ? fields[0].text : nil)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let key = (fields.indices.contains(1) ? fields[1].text : nil)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            OmniTranslateConfig.shared.update { s in
                if let idx = s.providerProfiles.firstIndex(where: { $0.id == profile.id }) {
                    if !url.isEmpty { s.providerProfiles[idx].baseURL = url }
                    s.providerProfiles[idx].apiKey = key
                }
            }
            self?.refreshEngineButtons()
        })
        prompt.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(prompt, animated: true)
    }

    @objc private func didTapAddProvider() {
        presentQuickAddProviderSheet()
    }

    private func presentQuickAddProviderSheet() {
        let sheet = UIAlertController(
            title: "Add AI Provider Profile",
            message: "Choose a preset or custom endpoint (syncs with Settings app)",
            preferredStyle: .actionSheet
        )
        let presets: [(title: String, name: String, url: String, model: String, vision: String)] = [
            ("OpenAI (gpt-4o-mini)", "OpenAI", "https://api.openai.com/v1", "gpt-4o-mini", "gpt-4o-mini"),
            ("Google Gemini (gemini-2.5-flash)", "Google Gemini", "https://generativelanguage.googleapis.com/v1beta/openai", "gemini-2.5-flash", "gemini-2.5-flash"),
            ("Groq Fast (llama-3.3-70b)", "Groq Fast", "https://api.groq.com/openai/v1", "llama-3.3-70b-versatile", "meta-llama/llama-4-scout-17b-16e-instruct"),
            ("DeepSeek (deepseek-chat)", "DeepSeek", "https://api.deepseek.com/v1", "deepseek-chat", ""),
            ("OpenRouter", "OpenRouter", "https://openrouter.ai/api/v1", "google/gemini-2.0-flash-001", "google/gemini-2.0-flash-001"),
            ("Custom OpenAI-Compatible Endpoint...", "Custom AI", "https://api.openai.com/v1", "gpt-4o-mini", ""),
        ]
        for p in presets {
            sheet.addAction(UIAlertAction(title: p.title, style: .default) { [weak self] _ in
                self?.promptAddProviderDetails(defaultName: p.name, defaultURL: p.url, defaultModel: p.model, defaultVision: p.vision)
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = addProviderBtn
            pop.sourceRect = addProviderBtn.bounds
        }
        present(sheet, animated: true)
    }

    private func promptAddProviderDetails(defaultName: String, defaultURL: String, defaultModel: String, defaultVision: String) {
        let prompt = UIAlertController(title: "Configure \(defaultName)", message: "Saved directly to your synced AI Profiles list.", preferredStyle: .alert)
        prompt.addTextField { tf in
            tf.placeholder = "Profile Name"
            tf.text = defaultName
        }
        prompt.addTextField { tf in
            tf.placeholder = "Base URL (e.g. https://api.openai.com/v1)"
            tf.text = defaultURL
            tf.autocapitalizationType = .none
            tf.autocorrectionType = .no
            tf.keyboardType = .URL
        }
        prompt.addTextField { tf in
            tf.placeholder = "API Key (sk-... / AIza...)"
            tf.isSecureTextEntry = true
            tf.autocapitalizationType = .none
            tf.autocorrectionType = .no
        }
        prompt.addTextField { tf in
            tf.placeholder = "Model ID (e.g. \(defaultModel))"
            tf.text = defaultModel
            tf.autocapitalizationType = .none
            tf.autocorrectionType = .no
        }
        prompt.addAction(UIAlertAction(title: "Save & Use Provider", style: .default) { [weak self] _ in
            guard let self else { return }
            let fields = prompt.textFields ?? []
            let name = (fields.indices.contains(0) ? fields[0].text : nil)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let baseURL = (fields.indices.contains(1) ? fields[1].text : nil)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let apiKey = (fields.indices.contains(2) ? fields[2].text : nil)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let model = (fields.indices.contains(3) ? fields[3].text : nil)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            let finalName = name.isEmpty ? defaultName : name
            let finalURL = baseURL.isEmpty ? defaultURL : baseURL
            let finalModel = model.isEmpty ? defaultModel : model
            let newProfile = OmniTranslateProviderProfile(
                name: finalName,
                baseURL: finalURL,
                apiKey: apiKey,
                model: finalModel,
                visionModel: defaultVision
            )
            OmniTranslateConfig.shared.update { s in
                s.providerProfiles.append(newProfile)
                s.engineKind = .customAIProfile
                s.activeProfileID = newProfile.id
            }
            self.selectedEngine = .customAIProfile
            self.selectedProfileID = newProfile.id
            self.selectedModel = finalModel
            self.selectedVisionModel = defaultVision
            self.selectedFallbackModels = []
            self.refreshEngineButtons()
        })
        prompt.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(prompt, animated: true)
    }

    @objc private func didTapModelPicker() {
        let profiles = OmniTranslateConfig.shared.settings.providerProfiles
        let prof = profiles.first(where: { $0.id == selectedProfileID }) ?? profiles.first
        var candidates: [OmniTranslateModelInfo] = prof?.availableModels ?? []
        if candidates.isEmpty {
            candidates = OmniTranslateConfig.popularModelSuggestions(for: prof?.baseURL ?? "")
        }

        let alert = UIAlertController(
            title: "Select Translation AI Model",
            message: prof?.availableModels.isEmpty == true ? "Showing suggested models (use Settings -> Fetch Models for full catalog)" : "\(candidates.count) fetched models",
            preferredStyle: .actionSheet
        )
        for m in candidates.prefix(24) {
            let mark = m.id == selectedModel ? "✓ " : ""
            alert.addAction(UIAlertAction(title: "\(mark)\(m.id)", style: .default) { [weak self] _ in
                self?.selectedModel = m.id
                self?.refreshEngineButtons()
            })
        }
        alert.addAction(UIAlertAction(title: "Type Custom Model ID...", style: .default) { [weak self] _ in
            self?.promptCustomModelID(isBackup: false)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = modelBtn
            pop.sourceRect = modelBtn.bounds
        }
        present(alert, animated: true)
    }

    @objc private func didTapVisionModelPicker() {
        let profiles = OmniTranslateConfig.shared.settings.providerProfiles
        let prof = profiles.first(where: { $0.id == selectedProfileID }) ?? profiles.first
        var candidates: [OmniTranslateModelInfo] = prof?.availableModels ?? []
        if candidates.isEmpty {
            candidates = OmniTranslateConfig.popularModelSuggestions(for: prof?.baseURL ?? "")
        }

        let alert = UIAlertController(
            title: "Select Vision AI Model",
            message: "Used when Recognition Pipeline is set to Vision AI or screenshot translation.",
            preferredStyle: .actionSheet
        )
        let sameMark = selectedVisionModel.isEmpty ? "✓ " : ""
        alert.addAction(UIAlertAction(title: "\(sameMark)Same as Translation Model", style: .default) { [weak self] _ in
            self?.selectedVisionModel = ""
            self?.refreshEngineButtons()
        })
        for m in candidates.prefix(20) {
            let mark = m.id == selectedVisionModel ? "✓ " : ""
            alert.addAction(UIAlertAction(title: "\(mark)\(m.id)", style: .default) { [weak self] _ in
                self?.selectedVisionModel = m.id
                self?.refreshEngineButtons()
            })
        }
        alert.addAction(UIAlertAction(title: "Type Custom Vision Model ID...", style: .default) { [weak self] _ in
            let prompt = UIAlertController(title: "Custom Vision Model ID", message: "Leave empty to use the Translation model.", preferredStyle: .alert)
            prompt.addTextField { tf in
                tf.text = self?.selectedVisionModel ?? ""
                tf.placeholder = "e.g. gpt-4o-mini, gemini-2.5-flash"
                tf.autocapitalizationType = .none
                tf.autocorrectionType = .no
            }
            prompt.addAction(UIAlertAction(title: "Save", style: .default) { [weak self] _ in
                let txt = prompt.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                self?.selectedVisionModel = txt
                self?.refreshEngineButtons()
            })
            prompt.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            self?.present(prompt, animated: true)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = visionModelBtn
            pop.sourceRect = visionModelBtn.bounds
        }
        present(alert, animated: true)
    }

    @objc private func didTapBackupModels() {
        let profiles = OmniTranslateConfig.shared.settings.providerProfiles
        let prof = profiles.first(where: { $0.id == selectedProfileID }) ?? profiles.first
        var candidates: [OmniTranslateModelInfo] = prof?.availableModels ?? []
        if candidates.isEmpty {
            candidates = OmniTranslateConfig.popularModelSuggestions(for: prof?.baseURL ?? "")
        }

        let alert = UIAlertController(
            title: "Backup AI Fallback Models",
            message: selectedFallbackModels.isEmpty ? "Tap a model below to add as backup" : "Order: \(selectedFallbackModels.joined(separator: " → "))",
            preferredStyle: .actionSheet
        )
        for m in candidates.prefix(16) {
            let already = selectedFallbackModels.contains(m.id)
            let title = already ? "Remove \(m.id)" : "+ Add \(m.id)"
            alert.addAction(UIAlertAction(title: title, style: already ? .destructive : .default) { [weak self] _ in
                guard let self else { return }
                if already {
                    self.selectedFallbackModels.removeAll { $0 == m.id }
                } else {
                    self.selectedFallbackModels.append(m.id)
                }
                self.refreshEngineButtons()
            })
        }
        alert.addAction(UIAlertAction(title: "Type Custom Backup Model...", style: .default) { [weak self] _ in
            self?.promptCustomModelID(isBackup: true)
        })
        if !selectedFallbackModels.isEmpty {
            alert.addAction(UIAlertAction(title: "Clear All Backups", style: .destructive) { [weak self] _ in
                self?.selectedFallbackModels.removeAll()
                self?.refreshEngineButtons()
            })
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = backupModelsBtn
            pop.sourceRect = backupModelsBtn.bounds
        }
        present(alert, animated: true)
    }

    private func promptCustomModelID(isBackup: Bool) {
        let prompt = UIAlertController(title: isBackup ? "Add Backup Model ID" : "Custom Model ID", message: nil, preferredStyle: .alert)
        prompt.addTextField { tf in
            tf.text = isBackup ? "" : self.selectedModel
            tf.placeholder = "e.g. gpt-4o-mini, gemini-2.5-flash"
        }
        prompt.addAction(UIAlertAction(title: isBackup ? "Add" : "Use Model", style: .default) { [weak self] _ in
            let txt = prompt.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !txt.isEmpty, let self else { return }
            if isBackup {
                if !self.selectedFallbackModels.contains(txt) {
                    self.selectedFallbackModels.append(txt)
                }
            } else {
                self.selectedModel = txt
            }
            self.refreshEngineButtons()
        })
        prompt.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(prompt, animated: true)
    }

    @objc private func didTapFallbackPicker() {
        let alert = UIAlertController(title: "Select Fallback Free Engine", message: nil, preferredStyle: .actionSheet)
        for fb in OmniTranslateFallbackEngine.allCases {
            let mark = fb == selectedFallbackEngine ? "✓ " : ""
            alert.addAction(UIAlertAction(title: "\(mark)\(fb.displayName)", style: .default) { [weak self] _ in
                self?.selectedFallbackEngine = fb
                self?.refreshEngineButtons()
            })
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = fallbackBtn
            pop.sourceRect = fallbackBtn.bounds
        }
        present(alert, animated: true)
    }

    @objc private func didTapLanguagePicker() {
        let alert = UIAlertController(title: "Select Target Language", message: nil, preferredStyle: .actionSheet)
        for lang in languages {
            let mark = lang == selectedLanguage ? "✓ " : ""
            alert.addAction(UIAlertAction(title: "\(mark)\(lang)", style: .default) { [weak self] _ in
                self?.selectedLanguage = lang
                self?.refreshEngineButtons()
            })
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = langBtn
            pop.sourceRect = langBtn.bounds
        }
        present(alert, animated: true)
    }

    @objc private func didTapOCREnginePicker() {
        let available = OmniTranslateOCREngine.availableForCurrentIOS
        let alert = UIAlertController(
            title: "Select OCR Engine (\(OmniTranslateSystemCapabilities.iosVersionString))",
            message: "Showing engines compatible with \(OmniTranslateSystemCapabilities.iosVersionString). Cloud engines auto-fallback to Apple Vision if offline.",
            preferredStyle: .actionSheet
        )
        for eng in available {
            let mark = eng == selectedOCREngine ? "✓ " : ""
            alert.addAction(UIAlertAction(title: "\(mark)\(eng.displayName)", style: .default) { [weak self] _ in
                self?.selectedOCREngine = eng
                self?.refreshEngineButtons()
            })
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = ocrEngineBtn
            pop.sourceRect = ocrEngineBtn.bounds
        }
        present(alert, animated: true)
    }

    @objc private func didTapFontFamilyPicker() {
        let alert = UIAlertController(title: "Select Font Family", message: nil, preferredStyle: .actionSheet)
        for fam in OmniTranslateFontFamily.allCases {
            let mark = fam == selectedFontFamily ? "✓ " : ""
            alert.addAction(UIAlertAction(title: "\(mark)\(fam.displayName)", style: .default) { [weak self] _ in
                self?.selectedFontFamily = fam
                self?.refreshEngineButtons()
            })
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = fontFamilyBtn
            pop.sourceRect = fontFamilyBtn.bounds
        }
        present(alert, animated: true)
    }

    @objc private func didTapTestConnection() {
        testConnBtn.isEnabled = false
        testConnBtn.setTitle("Testing Connection...", for: .normal)
        testStatusLbl.isHidden = false
        testStatusLbl.textColor = .systemYellow
        testStatusLbl.text = "Sending test prompt to \(selectedEngine.shortName)..."

        var testSettings = OmniTranslateConfig.shared.effectiveSettings()
        testSettings.engineKind = selectedEngine
        testSettings.fallbackEngine = selectedFallbackEngine
        if let pid = selectedProfileID,
           let pIdx = testSettings.providerProfiles.firstIndex(where: { $0.id == pid })
        {
            testSettings.activeProfileID = pid
            if !selectedModel.isEmpty {
                testSettings.providerProfiles[pIdx].model = selectedModel
                testSettings.model = selectedModel
            }
            testSettings.providerProfiles[pIdx].visionModel = selectedVisionModel
            testSettings.visionModel = selectedVisionModel
            testSettings.providerProfiles[pIdx].fallbackModels = selectedFallbackModels
            testSettings.fallbackModels = selectedFallbackModels
        } else {
            if !selectedModel.isEmpty { testSettings.model = selectedModel }
            testSettings.visionModel = selectedVisionModel
            testSettings.fallbackModels = selectedFallbackModels
        }

        let testProfile = testSettings.activeProfile
        OmniTranslateClient.testConnection(
            settings: testSettings,
            overrideProfile: testProfile,
            overrideEngine: selectedEngine
        ) { [weak self] result in
            guard let self else { return }
            self.testConnBtn.isEnabled = true
            self.testConnBtn.setTitle("Test Active AI Connection", for: .normal)
            switch result {
            case let .success(msg):
                self.testStatusLbl.textColor = .systemGreen
                self.testStatusLbl.text = msg
            case let .failure(err):
                self.testStatusLbl.textColor = .systemOrange
                self.testStatusLbl.text = err.localizedDescription
            }
        }
    }

    @objc private func updateDynamicLabels() {
        for lbl in [bgAlphaLbl, textAlphaLbl, fontSizeLbl, minPctLbl, maxPctLbl, confLbl] {
            lbl.font = .systemFont(ofSize: 12, weight: .semibold)
            lbl.textColor = UIColor.white.withAlphaComponent(0.76)
        }
        bgAlphaLbl.text = "Background Opacity: \(Int(round(bgAlphaSlider.value * 100)))%"
        textAlphaLbl.text = "Text Opacity: \(Int(round(textAlphaSlider.value * 100)))%"
        if fontSizeModeControl.selectedSegmentIndex == 1 {
            fontSizeLbl.text = "Fixed Font Size: \(Int(round(fixedFontSlider.value))) pt"
        } else {
            fontSizeLbl.text = String(format: "Auto-Fit Scale: %.2fx", fontScaleSlider.value)
        }
        minPctLbl.text = String(format: "Min Text Height: %.1f%%", minPctSlider.value)
        maxPctLbl.text = maxPctSlider.value >= 34.8 ? "Max Text Height: Unlimited" : String(format: "Max Text Height: %.1f%% (blocks large titles)", maxPctSlider.value)
        confLbl.text = "Min OCR Clarity Confidence: \(Int(round(confSlider.value * 100)))%"
    }

    private func switchRow(_ title: String, toggle: UISwitch) -> UIStackView {
        let l = UILabel()
        l.text = title
        l.font = .systemFont(ofSize: 13.5, weight: .medium)
        l.textColor = .white
        l.numberOfLines = 2
        let row = UIStackView(arrangedSubviews: [l, toggle])
        row.axis = .horizontal
        row.spacing = 8
        row.alignment = .center
        return row
    }

    @objc private func didTapCancel() {
        dismiss(animated: true)
    }

    @objc private func didTapManageRegions() {
        dismiss(animated: true) {
            self.onOpenRegionManager?()
        }
    }

    @objc private func didTapInspectOCR() {
        dismiss(animated: true) {
            self.onOpenOCRInspector?()
        }
    }

    @objc private func didTapOfflinePacks() {
        let host = UIHostingController(rootView: OmniTranslateOfflinePacksView())
        let nav = OfflinePacksNavController(rootViewController: host)
        nav.onDismiss = { [weak self] in
            self?.refreshEngineButtons()
        }
        host.navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done,
            target: nav,
            action: #selector(OfflinePacksNavController.dismissSelf)
        )
        nav.modalPresentationStyle = .pageSheet
        present(nav, animated: true)
    }

    @objc private func didTapClearCacheBtn(_ sender: UIButton) {
        didTapClearCache = true
        sender.setTitle("Cache Will Clear on Apply ✓", for: .normal)
        sender.isEnabled = false
    }

    @objc private func didTapDone() {
        options.targetLanguage = selectedLanguage
        let chosenRecog = OmniTranslateRecognitionMode.allCases[max(0, min(OmniTranslateRecognitionMode.allCases.count - 1, recogControl.selectedSegmentIndex))]
        options.bgStyle = OmniTranslateOverlayStyle.allCases[max(0, min(OmniTranslateOverlayStyle.allCases.count - 1, styleControl.selectedSegmentIndex))]
        options.layoutMode = RealtimeLayoutMode.allCases[max(0, min(1, layoutControl.selectedSegmentIndex))]
        switch speedControl.selectedSegmentIndex {
        case 0: options.intervalSeconds = 0.55
        case 2: options.intervalSeconds = 2.0
        default: options.intervalSeconds = 1.0
        }
        options.overlayAlpha = Double(bgAlphaSlider.value)
        options.textAlpha = Double(textAlphaSlider.value)
        options.fontScale = Double(fontScaleSlider.value)
        options.instantClearOnChange = instantClearSwitch.isOn
        options.matchOriginalInk = matchInkSwitch.isOn
        options.dualLanguageSubtitle = dualLangSwitch.isOn
        options.ignorePureNumbers = ignoreNumbersSwitch.isOn
        options.passThroughTouches = passThroughSwitch.isOn
        options.showRegionGuides = showGuidesSwitch.isOn

        let chosenFontMode: OmniTranslateFontSizeMode = (fontSizeModeControl.selectedSegmentIndex == 1) ? .fixed : .autoFit
        let chosenFixedSize = Double(round(fixedFontSlider.value))
        let minP = Double(minPctSlider.value)
        let maxP = maxPctSlider.value >= 34.8 ? 100.0 : Double(maxPctSlider.value)
        let conf = Double(confSlider.value)
        let useBlur = blurEffectSwitch.isOn

        let chosenPromptStyle = OmniTranslatePromptStyle.allCases[max(0, min(OmniTranslatePromptStyle.allCases.count - 1, promptControl.selectedSegmentIndex))]
        let trimmedGlossary = (glossaryField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let saveAppOnly = (scopeControl.selectedSegmentIndex == 1)
        let autoDetectOCR = ocrAutoDetectSwitch.isOn
        let debounceTypewriter = typewriterDebounceSwitch.isOn
        let persistCache = persistentCacheSwitch.isOn

        if saveAppOnly, let bid = Bundle.main.bundleIdentifier, !bid.isEmpty {
            let globalProfFallbacks = OmniTranslateConfig.shared.settings.providerProfiles
                .first(where: { $0.id == self.selectedProfileID })?.fallbackModels ?? []
            OmniTranslateConfig.shared.updateCurrentAppOverride { ov in
                ov.engineKind = self.selectedEngine
                ov.profileID = self.selectedProfileID
                ov.modelOverride = self.selectedModel
                ov.visionModelOverride = self.selectedVisionModel.isEmpty ? nil : self.selectedVisionModel
                ov.fallbackModelsOverride = self.selectedFallbackModels.isEmpty
                    ? (globalProfFallbacks.isEmpty ? nil : [])
                    : self.selectedFallbackModels
                ov.targetLanguage = self.options.targetLanguage
                ov.recognitionMode = chosenRecog
                ov.ocrEngine = self.selectedOCREngine
                ov.ocrAutoDetectLanguage = autoDetectOCR
                ov.promptStyle = chosenPromptStyle
                ov.overlayStyle = self.options.bgStyle
                ov.layoutModeRaw = self.options.layoutModeRaw
                ov.bgOpacity = self.options.overlayAlpha
                ov.textOpacity = self.options.textAlpha
                ov.fontFamily = self.selectedFontFamily
                ov.fontSizeMode = chosenFontMode
                ov.fixedFontSize = chosenFixedSize
                ov.autoFontScale = self.options.fontScale
                ov.instantClearOnChange = self.options.instantClearOnChange
                ov.scanIntervalSeconds = self.options.intervalSeconds
                ov.dualLanguageSubtitle = self.options.dualLanguageSubtitle
                ov.textColorMode = self.options.matchOriginalInk ? .autoOriginalInk : .autoContrast
                ov.ignorePureNumbers = self.options.ignorePureNumbers
                ov.passThroughTouches = self.options.passThroughTouches
                ov.showRegionGuides = self.options.showRegionGuides
                ov.typewriterDebounceEnabled = debounceTypewriter
                ov.persistentCacheEnabled = persistCache
                ov.minTextHeightPercent = minP
                ov.maxTextHeightPercent = maxP
                ov.minOCRConfidence = conf
                ov.enableOverlayBlur = useBlur
                ov.glossaryEntries = trimmedGlossary.isEmpty ? [] : OmniTranslateGlossaryEntry.parseLines(trimmedGlossary)
            }
        } else {
            let bid = Bundle.main.bundleIdentifier ?? ""
            OmniTranslateConfig.shared.update { s in
                s.engineKind = self.selectedEngine
                s.fallbackEngine = self.selectedFallbackEngine
                if let pid = self.selectedProfileID,
                   let pIdx = s.providerProfiles.firstIndex(where: { $0.id == pid })
                {
                    s.activeProfileID = pid
                    if !self.selectedModel.isEmpty {
                        s.providerProfiles[pIdx].model = self.selectedModel
                    }
                    s.providerProfiles[pIdx].visionModel = self.selectedVisionModel
                    s.providerProfiles[pIdx].fallbackModels = self.selectedFallbackModels
                }
                s.defaultTargetLanguage = self.options.targetLanguage
                s.recognitionMode = chosenRecog
                s.ocrEngine = self.selectedOCREngine
                s.ocrAutoDetectLanguage = autoDetectOCR
                s.promptStyle = chosenPromptStyle
                s.defaultOverlayStyle = self.options.bgStyle
                s.bgOpacity = self.options.overlayAlpha
                s.textOpacity = self.options.textAlpha
                s.fontFamily = self.selectedFontFamily
                s.fontSizeMode = chosenFontMode
                s.fixedFontSize = chosenFixedSize
                s.autoFontScale = self.options.fontScale
                s.dualLanguageSubtitle = self.options.dualLanguageSubtitle
                s.textColorMode = self.options.matchOriginalInk ? .autoOriginalInk : .autoContrast
                s.matchOriginalInkColor = self.options.matchOriginalInk
                s.instantClearOnChange = self.options.instantClearOnChange
                s.defaultScanIntervalSeconds = self.options.intervalSeconds
                s.defaultLayoutModeRaw = self.options.layoutModeRaw
                s.ignorePureNumbers = self.options.ignorePureNumbers
                s.defaultPassThroughTouches = self.options.passThroughTouches
                s.showRegionGuides = self.options.showRegionGuides
                s.typewriterDebounceEnabled = debounceTypewriter
                s.persistentCacheEnabled = persistCache
                s.minTextHeightPercent = minP
                s.maxTextHeightPercent = maxP
                s.minOCRConfidence = conf
                s.enableOverlayBlur = useBlur

                // Remove stale app-level overrides on those shared keys so Global Settings take immediate effect
                if !bid.isEmpty, let ovIdx = s.appOverrides.firstIndex(where: { $0.bundleID.caseInsensitiveCompare(bid) == .orderedSame }) {
                    s.appOverrides[ovIdx].engineKind = nil
                    s.appOverrides[ovIdx].profileID = nil
                    s.appOverrides[ovIdx].modelOverride = nil
                    s.appOverrides[ovIdx].visionModelOverride = nil
                    s.appOverrides[ovIdx].fallbackModelsOverride = nil
                    s.appOverrides[ovIdx].targetLanguage = nil
                    s.appOverrides[ovIdx].recognitionMode = nil
                    s.appOverrides[ovIdx].ocrEngine = nil
                    s.appOverrides[ovIdx].ocrAutoDetectLanguage = nil
                    s.appOverrides[ovIdx].promptStyle = nil
                    s.appOverrides[ovIdx].overlayStyle = nil
                    s.appOverrides[ovIdx].layoutModeRaw = nil
                    s.appOverrides[ovIdx].bgOpacity = nil
                    s.appOverrides[ovIdx].textOpacity = nil
                    s.appOverrides[ovIdx].fontFamily = nil
                    s.appOverrides[ovIdx].fontSizeMode = nil
                    s.appOverrides[ovIdx].fixedFontSize = nil
                    s.appOverrides[ovIdx].autoFontScale = nil
                    s.appOverrides[ovIdx].dualLanguageSubtitle = nil
                    s.appOverrides[ovIdx].scanIntervalSeconds = nil
                    s.appOverrides[ovIdx].textColorMode = nil
                    s.appOverrides[ovIdx].instantClearOnChange = nil
                    s.appOverrides[ovIdx].ignorePureNumbers = nil
                    s.appOverrides[ovIdx].passThroughTouches = nil
                    s.appOverrides[ovIdx].showRegionGuides = nil
                    s.appOverrides[ovIdx].typewriterDebounceEnabled = nil
                    s.appOverrides[ovIdx].persistentCacheEnabled = nil
                    s.appOverrides[ovIdx].minTextHeightPercent = nil
                    s.appOverrides[ovIdx].maxTextHeightPercent = nil
                    s.appOverrides[ovIdx].minOCRConfidence = nil
                    s.appOverrides[ovIdx].enableOverlayBlur = nil
                }
            }
        }

        let shouldClear = didTapClearCache
        dismiss(animated: true) {
            self.onApply(self.options, trimmedGlossary)
            if shouldClear {
                self.onClearCache?()
            }
        }
    }
}

private final class OfflinePacksNavController: UINavigationController {
    var onDismiss: (() -> Void)?

    @objc func dismissSelf() {
        let cb = onDismiss
        onDismiss = nil
        dismiss(animated: true) {
            cb?()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed {
            onDismiss?()
            onDismiss = nil
        }
    }
}
