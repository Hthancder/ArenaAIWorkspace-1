//
//  RealtimeScreenTranslator.swift
//  OmniTranslateCore
//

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
        get { RealtimeLayoutMode(rawValue: layoutModeRaw) ?? .tightInPlace }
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

    private(set) var isActive: Bool = false
    private var isPaused: Bool = false
    private var isCompareOriginal: Bool = false
    private var isCycleInFlight: Bool = false
    private var isSelectingRegion: Bool = false
    private var autoPausedBySystem: Bool = false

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
    private var lastRawSnapshot: UIImage?
    private var activeSessionToken: UUID = UUID()

    // Translation memory LRU cache (up to 2,000 entries persisted per game+language)
    private var translationCache: [String: String] = [:]
    private var cacheOrder: [String] = []
    private var loadedCacheSignature: String = ""
    private var pendingDiskSaveWork: DispatchWorkItem?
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
        gameGlossary = text
        UserDefaults.standard.set(text, forKey: Self.glossaryPrefixKey + Self.currentGameID)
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
        let sig = "\(Self.currentGameID)||\(options.targetLanguage)||\(globalEpoch)"
        guard loadedCacheSignature != sig else { return }
        loadedCacheSignature = sig
        translationCache.removeAll()
        cacheOrder.removeAll()

        guard OmniTranslateConfig.shared.effectiveSettings().persistentCacheEnabled,
              let url = Self.cacheFileURL(for: Self.currentGameID, language: options.targetLanguage),
              let data = try? Data(contentsOf: url),
              let payload = try? JSONDecoder().decode(DiskCachePayload.self, from: data),
              payload.epoch == globalEpoch
        else { return }

        translationCache = payload.entries
        cacheOrder = payload.order.filter { payload.entries[$0] != nil }
    }

    private func scheduleDiskCacheSave() {
        guard OmniTranslateConfig.shared.effectiveSettings().persistentCacheEnabled,
              let url = Self.cacheFileURL(for: Self.currentGameID, language: options.targetLanguage)
        else { return }
        pendingDiskSaveWork?.cancel()
        let payload = DiskCachePayload(
            epoch: OmniTranslateConfig.shared.cacheClearEpoch,
            order: cacheOrder,
            entries: translationCache
        )
        let work = DispatchWorkItem {
            DispatchQueue.global(qos: .utility).async {
                if let data = try? JSONEncoder().encode(payload) {
                    try? data.write(to: url, options: .atomic)
                }
            }
        }
        pendingDiskSaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    private func lookupCache(_ key: String) -> String? {
        ensureDiskCacheLoaded()
        return translationCache[key]
    }

    private func storeCache(key: String, value: String) {
        ensureDiskCacheLoaded()
        if translationCache[key] != nil {
            cacheOrder.removeAll { $0 == key }
        }
        translationCache[key] = value
        cacheOrder.append(key)
        while cacheOrder.count > maxCacheEntries {
            let evicted = cacheOrder.removeFirst()
            translationCache.removeValue(forKey: evicted)
        }
        scheduleDiskCacheSave()
    }

    private func clearCache() {
        translationCache.removeAll()
        cacheOrder.removeAll()
        styleCache.removeAll()
        styleCacheOrder.removeAll()
        lastSubmittedKeys.removeAll()
        pendingDiskSaveWork?.cancel()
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
        hudController?.setHUDHiddenForRegionPick(false)
        if !isPaused && !isSelectingRegion {
            scheduleTimers()
            triggerScanCycle(force: true)
        }
    }

    @objc private func handleAppResignActive() {
        guard isActive, OmniTranslateConfig.shared.effectiveSettings().autoPauseOnBackground else { return }
        stopTimers()
    }

    @objc private func handleAppDidBecomeActive() {
        guard isActive, !isPaused, !isSelectingRegion, !autoPausedBySystem else { return }
        scheduleTimers()
        triggerScanCycle(force: false)
    }

    @objc private func handleConfigDidUpdate() {
        guard isActive else { return }
        let eff = OmniTranslateConfig.shared.effectiveSettings()
        options.targetLanguage = eff.defaultTargetLanguage
        options.bgStyle = eff.defaultOverlayStyle
        options.overlayAlpha = eff.bgOpacity
        options.textAlpha = eff.textOpacity
        options.fontScale = eff.autoFontScale
        options.matchOriginalInk = (eff.textColorMode == .autoOriginalInk)
        options.dualLanguageSubtitle = eff.dualLanguageSubtitle
        options.instantClearOnChange = eff.instantClearOnChange
        saveOptions()
        styleCache.removeAll()
        styleCacheOrder.removeAll()
        ensureDiskCacheLoaded()
        hudController?.applyVisualConfig(eff)
        hudController?.render(items: isCompareOriginal ? [] : currentItems, options: options, settings: eff)
        scheduleTimers()
        if !isPaused && !isSelectingRegion {
            triggerScanCycle(force: true)
        }
    }

    // MARK: - Lifecycle

    func start(in window: UIWindow) {
        let eff = OmniTranslateConfig.shared.effectiveSettings()
        options.targetLanguage = eff.defaultTargetLanguage
        options.bgStyle = eff.defaultOverlayStyle
        options.overlayAlpha = eff.bgOpacity
        options.textAlpha = eff.textOpacity
        options.fontScale = eff.autoFontScale
        options.matchOriginalInk = (eff.textColorMode == .autoOriginalInk)
        options.dualLanguageSubtitle = eff.dualLanguageSubtitle
        options.instantClearOnChange = eff.instantClearOnChange

        if isActive {
            if sourceWindow !== window {
                stop()
            } else {
                isPaused = false
                isCompareOriginal = false
                hudController?.updateState(
                    isPaused: isPaused,
                    isTranslating: isCycleInFlight,
                    isComparingOriginal: isCompareOriginal,
                    options: options,
                    glossary: gameGlossary
                )
                scheduleTimers()
                triggerScanCycle(force: true)
                return
            }
        }

        InPlaceTextReplacementManager.shared.clearAll()

        sourceWindow = window
        isActive = true
        isPaused = false
        isCompareOriginal = false
        isCycleInFlight = false
        autoPausedBySystem = false
        lastFrameSignature = nil
        lastWatchdogSignature = nil
        lastOCRExecutedAt = .distantPast
        lastSubmittedKeys = []
        currentItems = []
        lastRawDetections = []
        lastRawSnapshot = nil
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
        vc.onTranslateOnce = { [weak self] in self?.triggerScanCycle(force: true) }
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
                self.relayoutCurrentItems()
                if !self.isPaused {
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

        scheduleTimers()
        triggerScanCycle(force: true)
    }

    func stop() {
        activeSessionToken = UUID()
        typewriterDebounceWork?.cancel()
        typewriterDebounceWork = nil
        stopTimers()
        isActive = false
        isPaused = false
        isCompareOriginal = false
        isCycleInFlight = false
        isSelectingRegion = false
        autoPausedBySystem = false
        currentItems.removeAll()
        lastRawDetections.removeAll()
        lastRawSnapshot = nil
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
            alert.addAction(UIAlertAction(title: "Clear Log", style: .destructive) { [weak self] _ in
                self?.sessionHistoryLog.removeAll()
            })
        }
        alert.addAction(UIAlertAction(title: "Close", style: .cancel))
        hudVC.present(alert, animated: true)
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
            tightParagraphMerge: true
        ) { [weak self] blocks in
            self?.lastRawDetections = blocks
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
        scanTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self, self.isActive, !self.isPaused, !self.isSelectingRegion, !self.autoPausedBySystem else { return }
            self.triggerScanCycle(force: false)
        }

        // Lightweight 0.38s watchdog at 0.65x scale to avoid GPU stalls while immediately clearing stale overlays
        if options.instantClearOnChange {
            motionWatchdogTimer = Timer.scheduledTimer(withTimeInterval: 0.38, repeats: true) { [weak self] _ in
                self?.runFastMotionWatchdog()
            }
        }
    }

    private func runFastMotionWatchdog() {
        guard isActive, !isPaused, !isSelectingRegion, !autoPausedBySystem, !isCycleInFlight,
              options.instantClearOnChange, !currentItems.isEmpty,
              let win = sourceWindow,
              let snapshot = ScreenTextScanner.captureFastSnapshot(of: win, scale: 0.65),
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
                lastFrameSignature = nil
                triggerScanCycle(force: true)
            }
        }
    }

    // MARK: - Scan Cycle (Apple Vision OCR OR Direct Vision AI)

    private func triggerScanCycle(force: Bool) {
        guard isActive, !isCycleInFlight, !isSelectingRegion, let win = sourceWindow else { return }
        if let hudWin = hudWindow, hudWin.bounds.size != win.bounds.size {
            hudWin.frame = win.bounds
        }

        guard let snapshot = ScreenTextScanner.captureFastSnapshot(of: win, scale: 1.0),
              let cgImage = snapshot.cgImage
        else { return }

        let eff = OmniTranslateConfig.shared.effectiveSettings()
        let watchRects = options.activeWatchRects(in: win.bounds)
        let watchUnion = options.unionActiveWatchRect(in: win.bounds)
        let sig = Self.computeFrameSignature(of: cgImage, windowBounds: win.bounds, regionInWindow: watchUnion)
        let now = Date()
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
            tightParagraphMerge: true
        ) { [weak self] rawBlocks in
            guard let self, self.isActive, self.activeSessionToken == token else { return }
            self.lastRawDetections = rawBlocks
            self.lastRawSnapshot = snapshot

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
                guard let self, self.isActive, self.activeSessionToken == token else { return }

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
                        }

                        let key = Self.normalizeCacheKey(det.originalText)
                        self.storeCache(key: key, value: det.translatedText)
                        self.recordHistory(original: det.originalText, translated: det.translatedText)
                        matchedBlocks.append((blk, det.translatedText))
                    }

                    self.buildDisplayItemsAsync(
                        from: matchedBlocks.map(\.block),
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
            return
        }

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
            }
        }

        if !force && cfg.typewriterDebounceEnabled && !lastSubmittedKeys.isEmpty {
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
            "[\(idx + 1)] \(blk.text.replacingOccurrences(of: "\n", with: " "))"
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
                guard let self, self.isActive, self.activeSessionToken == token else { return }

                switch result {
                case let .success(raw):
                    let parsed = Self.parseNumberedTranslations(raw, expectedCount: uncachedBlocks.count)
                    for (localIdx, blk) in uncachedBlocks.enumerated() {
                        if let translated = parsed[localIdx], !translated.isEmpty {
                            let key = Self.normalizeCacheKey(blk.text)
                            self.storeCache(key: key, value: translated)
                            self.recordHistory(original: blk.text, translated: translated)
                        }
                    }
                    self.buildDisplayItemsAsync(from: limited, snapshot: snapshot, windowBounds: windowBounds, settings: cfg) { [weak self] finalItems in
                        guard let self, self.isActive, self.activeSessionToken == token else { return }
                        self.isCycleInFlight = false
                        self.currentItems = finalItems
                        self.hudController?.render(items: self.isCompareOriginal ? [] : finalItems, options: self.options, settings: cfg)
                        self.hudController?.updateState(isPaused: self.isPaused, isTranslating: false, isComparingOriginal: self.isCompareOriginal, options: self.options, glossary: self.gameGlossary)
                    }

                case let .failure(err):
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
        var resolvedPairs: [(block: DetectedScreenTextBlock, key: String, translated: String, cachedStyle: CachedRegionStyle?)] = []
        for blk in blocks {
            let key = Self.normalizeCacheKey(blk.text)
            guard let translated = lookupCache(key), !translated.isEmpty else { continue }
            let sKey = styleCacheKey(key: key, rect: blk.rectInWindow, settings: settings)
            resolvedPairs.append((blk, key, translated, styleCache[sKey]))
        }

        let safeInsets = sourceWindow?.safeAreaInsets ?? .zero
        let currentOpts = options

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
            var computedStyles: [(sKey: String, style: CachedRegionStyle)] = []
            computedStyles.reserveCapacity(resolvedPairs.count)

            for pair in resolvedPairs {
                if let cached = pair.cachedStyle {
                    computedStyles.append(("", cached))
                } else {
                    let computed = Self.computeRegionStyle(
                        rectInWindow: pair.block.rectInWindow,
                        snapshot: snapshot,
                        windowBounds: windowBounds,
                        options: currentOpts,
                        settings: settings
                    )
                    let sk = "\(pair.key)|\(Int(round(pair.block.rectInWindow.minX / 4)))_\(Int(round(pair.block.rectInWindow.minY / 4)))_\(Int(round(pair.block.rectInWindow.width / 4)))_\(Int(round(pair.block.rectInWindow.height / 4)))|\(currentOpts.bgStyleRaw)|\(Int(round(currentOpts.overlayAlpha * 20)))|\(Int(round(currentOpts.textAlpha * 20)))|\(currentOpts.matchOriginalInk ? 1 : 0)|\(settings.textColorMode.rawValue)"
                    computedStyles.append((sk, computed))
                }
            }

            let rawItems: [LiveTranslatedItem] = zip(resolvedPairs, computedStyles).map { pair, st in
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

            DispatchQueue.main.async {
                if let self {
                    for (sKey, st) in computedStyles where !sKey.isEmpty {
                        self.storeStyleCache(key: sKey, style: st)
                    }
                }
                completion(laidOut)
            }
        }
    }

    private func styleCacheKey(key: String, rect: CGRect, settings: OmniTranslateSettings) -> String {
        "\(key)|\(Int(round(rect.minX / 4)))_\(Int(round(rect.minY / 4)))_\(Int(round(rect.width / 4)))_\(Int(round(rect.height / 4)))|\(options.bgStyleRaw)|\(Int(round(options.overlayAlpha * 20)))|\(Int(round(options.textAlpha * 20)))|\(options.matchOriginalInk ? 1 : 0)|\(settings.textColorMode.rawValue)"
    }

    private func storeStyleCache(key: String, style: CachedRegionStyle) {
        if styleCache[key] != nil {
            styleCacheOrder.removeAll { $0 == key }
        }
        styleCache[key] = style
        styleCacheOrder.append(key)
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
        let isCentered = rectInWindow.width < windowBounds.width * 0.86
            && abs(rectInWindow.midX - windowBounds.midX) <= 42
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
                // Match large source typography cleanly (no 18pt cap!)
                startingFont = min(64.0, max(11.0, estLineH * 0.84)) * scale
            }

            // Allow wider expansion for large titles/headers so translated text keeps matching scale
            let extraW: CGFloat = estLineH >= 22 ? 140.0 : 76.0
            let widthFactor: CGFloat = estLineH >= 22 ? 1.65 : 1.38
            let maxAllowedW = min(safeRect.width, max(item.sourceRect.width + extraW, min(safeRect.width * 0.88, item.sourceRect.width * widthFactor)))
            let maxAllowedH = max(item.sourceRect.height * 1.48, estLineH * 2.2)

            let (fitSize, chosenFont) = measureTightBox(
                text: item.translatedText,
                preferredWidth: max(item.sourceRect.width, 40),
                maxWidth: maxAllowedW,
                maxPreferredHeight: maxAllowedH,
                startingFontSize: startingFont,
                minFontFloor: max(9.5, min(startingFont, estLineH * 0.56)),
                fixedMode: settings.fontSizeMode == .fixed,
                padding: pad,
                settings: settings
            )

            let boxW = options.bgStyle == .seamlessInpaint
                ? min(safeRect.width, max(item.sourceRect.width, fitSize.width))
                : min(safeRect.width, max(fitSize.width, 32))
            let boxH = options.bgStyle == .seamlessInpaint
                ? min(safeRect.height * 0.52, max(item.sourceRect.height, fitSize.height))
                : min(safeRect.height * 0.52, max(fitSize.height, 20))

            // Keep centered labels horizontally centered on their source center when expanded
            let desiredX: CGFloat
            if item.textAlignment == .center && boxW > item.sourceRect.width {
                desiredX = item.sourceRect.midX - boxW * 0.5
            } else {
                desiredX = item.sourceRect.minX
            }
            let clampedX = max(safeRect.minX, min(safeRect.maxX - boxW, desiredX))
            let clampedY = max(safeRect.minY, min(safeRect.maxY - boxH, item.sourceRect.minY))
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
        settings: OmniTranslateSettings
    ) -> (size: CGSize, fontSize: CGFloat) {
        let padH = padding * 2 + 4
        let padV = max(4, padding + 2)
        let weight = settings.overlayFontWeight.uiFontWeight

        if fixedMode {
            let font = settings.fontFamily.makeUIFont(size: startingFontSize, weight: weight, customName: settings.customFontName)
            let singleRect = (text as NSString).boundingRect(
                with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: 120),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font],
                context: nil
            )
            let targetW = min(maxWidth, max(preferredWidth, ceil(singleRect.width) + padH))
            let measured = (text as NSString).boundingRect(
                with: CGSize(width: max(24, targetW - padH), height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font],
                context: nil
            )
            return (CGSize(width: targetW, height: ceil(measured.height) + padV), startingFontSize)
        }

        var chosenFont = startingFontSize
        var bestSize = CGSize(width: preferredWidth, height: maxPreferredHeight)
        let step: CGFloat = startingFontSize > 26 ? 1.5 : 0.8
        let lowerBound = min(startingFontSize, max(9.2, minFontFloor))

        for stepFont in stride(from: startingFontSize, through: lowerBound, by: -step) {
            chosenFont = stepFont
            let font = settings.fontFamily.makeUIFont(size: stepFont, weight: weight, customName: settings.customFontName)
            let singleRect = (text as NSString).boundingRect(
                with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: 120),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font],
                context: nil
            )
            let targetW = min(maxWidth, max(preferredWidth, ceil(singleRect.width) + padH))
            let measured = (text as NSString).boundingRect(
                with: CGSize(width: max(24, targetW - padH), height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font],
                context: nil
            )
            bestSize = CGSize(width: targetW, height: ceil(measured.height) + padV)
            if bestSize.height <= maxPreferredHeight {
                return (bestSize, stepFont)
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

    private static func normalizeCacheKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .lowercased()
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

        let grid = 32
        var pixels = [UInt8](repeating: 0, count: grid * grid)
        guard let ctx = CGContext(
            data: &pixels,
            width: grid,
            height: grid,
            bitsPerComponent: 8,
            bytesPerRow: grid,
            space: CGColorSpaceCreateDeviceGray(),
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
        var result: [Int: String] = [:]
        let lines = raw.components(separatedBy: .newlines)
        var currentIdx: Int?
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("["),
               let closeIdx = trimmed.firstIndex(of: "]"),
               let num = Int(trimmed[trimmed.index(after: trimmed.startIndex) ..< closeIdx]),
               num >= 1, num <= expectedCount
            {
                let after = trimmed[trimmed.index(after: closeIdx)...].trimmingCharacters(in: .whitespaces)
                currentIdx = num - 1
                if !after.isEmpty {
                    result[num - 1] = after
                }
            } else if let idx = currentIdx {
                result[idx] = (result[idx].map { $0 + " " } ?? "") + trimmed
            }
        }
        if result.isEmpty && expectedCount == 1 {
            let fallback = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !fallback.isEmpty { result[0] = fallback }
        }
        return result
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

    var onTogglePause: (() -> Void)?
    var onTranslateOnce: (() -> Void)?
    var onToggleCompare: (() -> Void)?
    var onShowHistory: (() -> Void)?
    var onManageRegions: (() -> Void)?
    var onInspectOCR: (() -> Void)?
    var onTogglePassThrough: (() -> Void)?
    var onUpdateOptions: ((RealtimeTranslateOptions, String) -> Void)?
    var onInspectItem: ((LiveTranslatedItem) -> Void)?
    var onStop: (() -> Void)?

    private let overlayLayerView = PassthroughOverlayContainerView()
    private let regionGuideLayer = CAShapeLayer()
    private let excludeGuideLayer = CAShapeLayer()
    private var pillViews: [LiveTranslatedPillView] = []
    private var lastRenderConfigSig: String = ""

    private let subtitleDock = UIView()
    private var subtitleBlurView: UIVisualEffectView?
    private let subtitleOrigLabel = UILabel()
    private let subtitleLabel = UILabel()

    private let hudContainer = UIView()
    private var hudBlurView: UIVisualEffectView?
    private let statusDot = UIView()
    private let playPauseBtn = UIButton(type: .system)
    private let onceBtn = UIButton(type: .system)
    private let compareBtn = UIButton(type: .system)
    private let inspectBtn = UIButton(type: .system)
    private let regionBtn = UIButton(type: .system)
    private let historyBtn = UIButton(type: .system)
    private let passBtn = UIButton(type: .system)
    private let settingsBtn = UIButton(type: .system)
    private let minimizeBtn = UIButton(type: .system)
    private let closeBtn = UIButton(type: .system)

    private let miniBubbleBtn = UIButton(type: .custom)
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
        applyVisualConfig(OmniTranslateConfig.shared.effectiveSettings())
        updateRegionGuides()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        regionGuideLayer.frame = overlayLayerView.bounds
        excludeGuideLayer.frame = overlayLayerView.bounds
        updateRegionGuides()
        clampHUDInsideBounds()
    }

    func applyVisualConfig(_ settings: OmniTranslateSettings) {
        let useBlur = settings.enableOverlayBlur
        if useBlur {
            if hudBlurView == nil {
                let bv = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
                bv.frame = hudContainer.bounds
                bv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                hudContainer.insertSubview(bv, at: 0)
                hudBlurView = bv
            }
            hudContainer.backgroundColor = .clear

            if subtitleBlurView == nil {
                let sbv = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
                sbv.frame = subtitleDock.bounds
                sbv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                subtitleDock.insertSubview(sbv, at: 0)
                subtitleBlurView = sbv
            }
            subtitleDock.backgroundColor = .clear
        } else {
            hudBlurView?.removeFromSuperview()
            hudBlurView = nil
            hudContainer.backgroundColor = UIColor(red: 0.06, green: 0.09, blue: 0.14, alpha: 0.88)

            subtitleBlurView?.removeFromSuperview()
            subtitleBlurView = nil
            subtitleDock.backgroundColor = UIColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 0.88)
        }
    }

    private func setupSubtitleDock() {
        subtitleDock.isHidden = true
        subtitleDock.backgroundColor = UIColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 0.88)
        subtitleDock.layer.cornerRadius = 12
        subtitleDock.clipsToBounds = true
        subtitleDock.layer.borderWidth = 0.6
        subtitleDock.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        subtitleDock.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(subtitleDock)

        subtitleOrigLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        subtitleOrigLabel.textColor = UIColor.white.withAlphaComponent(0.68)
        subtitleOrigLabel.numberOfLines = 2
        subtitleOrigLabel.textAlignment = .center
        subtitleOrigLabel.isHidden = true

        subtitleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        subtitleLabel.textColor = .white
        subtitleLabel.numberOfLines = 4
        subtitleLabel.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [subtitleOrigLabel, subtitleLabel])
        stack.axis = .vertical
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        subtitleDock.addSubview(stack)

        NSLayoutConstraint.activate([
            subtitleDock.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            subtitleDock.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            subtitleDock.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.90),
            stack.topAnchor.constraint(equalTo: subtitleDock.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: subtitleDock.bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: subtitleDock.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: subtitleDock.trailingAnchor, constant: -14),
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleSubtitlePan(_:)))
        subtitleDock.addGestureRecognizer(pan)
    }

    private func setupHUD() {
        hudContainer.backgroundColor = UIColor(red: 0.06, green: 0.09, blue: 0.14, alpha: 0.88)
        hudContainer.layer.cornerRadius = 18
        hudContainer.clipsToBounds = true
        hudContainer.layer.borderWidth = 0.8
        hudContainer.layer.borderColor = UIColor.systemCyan.withAlphaComponent(0.6).cgColor
        let hudW: CGFloat = min(372, max(296, view.bounds.width - 16))
        hudContainer.frame = CGRect(x: max(8, view.bounds.midX - hudW / 2), y: max(46, view.safeAreaInsets.top + 8), width: hudW, height: 36)
        view.addSubview(hudContainer)

        statusDot.layer.cornerRadius = 4
        statusDot.backgroundColor = .systemGreen
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8),
        ])

        playPauseBtn.setImage(UIImage(systemName: "pause.fill"), for: .normal)
        playPauseBtn.tintColor = .systemGreen
        playPauseBtn.addTarget(self, action: #selector(didTapPlayPause), for: .touchUpInside)

        onceBtn.setImage(UIImage(systemName: "bolt.fill"), for: .normal)
        onceBtn.tintColor = .systemYellow
        onceBtn.addTarget(self, action: #selector(didTapOnce), for: .touchUpInside)

        compareBtn.setImage(UIImage(systemName: "eye"), for: .normal)
        compareBtn.tintColor = .white
        compareBtn.addTarget(self, action: #selector(didTapCompare), for: .touchUpInside)

        inspectBtn.setImage(UIImage(systemName: "doc.text.magnifyingglass"), for: .normal)
        inspectBtn.tintColor = .systemMint
        inspectBtn.addTarget(self, action: #selector(didTapInspectOCR), for: .touchUpInside)

        regionBtn.setImage(UIImage(systemName: "crop"), for: .normal)
        regionBtn.tintColor = .white
        regionBtn.addTarget(self, action: #selector(didTapRegion), for: .touchUpInside)

        historyBtn.setImage(UIImage(systemName: "list.bullet.rectangle"), for: .normal)
        historyBtn.tintColor = .white
        historyBtn.addTarget(self, action: #selector(didTapHistory), for: .touchUpInside)

        passBtn.setImage(UIImage(systemName: "hand.raised.slash.fill"), for: .normal)
        passBtn.tintColor = .systemCyan
        passBtn.addTarget(self, action: #selector(didTapPassThrough), for: .touchUpInside)

        settingsBtn.setImage(UIImage(systemName: "slider.horizontal.3"), for: .normal)
        settingsBtn.tintColor = .white
        settingsBtn.addTarget(self, action: #selector(didTapSettings), for: .touchUpInside)

        minimizeBtn.setImage(UIImage(systemName: "minus"), for: .normal)
        minimizeBtn.tintColor = UIColor.white.withAlphaComponent(0.85)
        minimizeBtn.addTarget(self, action: #selector(didTapMinimize), for: .touchUpInside)

        closeBtn.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeBtn.tintColor = .systemOrange
        closeBtn.addTarget(self, action: #selector(didTapClose), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [
            statusDot, playPauseBtn, onceBtn, compareBtn, inspectBtn, regionBtn, historyBtn, passBtn, settingsBtn, minimizeBtn, closeBtn,
        ])
        stack.axis = .horizontal
        stack.distribution = .equalSpacing
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        hudContainer.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: hudContainer.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: hudContainer.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: hudContainer.topAnchor),
            stack.bottomAnchor.constraint(equalTo: hudContainer.bottomAnchor),
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleHUDPan(_:)))
        hudContainer.addGestureRecognizer(pan)

        errorToastLabel.isHidden = true
        errorToastLabel.backgroundColor = UIColor.systemRed.withAlphaComponent(0.88)
        errorToastLabel.textColor = .white
        errorToastLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        errorToastLabel.textAlignment = .center
        errorToastLabel.layer.cornerRadius = 8
        errorToastLabel.clipsToBounds = true
        errorToastLabel.numberOfLines = 2
        errorToastLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(errorToastLabel)

        NSLayoutConstraint.activate([
            errorToastLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 50),
            errorToastLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            errorToastLabel.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.85),
        ])
    }

    private func setupMiniBubble() {
        miniBubbleBtn.isHidden = true
        miniBubbleBtn.frame = CGRect(x: max(12, view.bounds.width - 52), y: max(80, view.safeAreaInsets.top + 16), width: 36, height: 36)
        miniBubbleBtn.layer.cornerRadius = 18
        miniBubbleBtn.backgroundColor = UIColor.black.withAlphaComponent(0.80)
        miniBubbleBtn.layer.borderWidth = 1.1
        miniBubbleBtn.layer.borderColor = UIColor.systemCyan.withAlphaComponent(0.85).cgColor
        miniBubbleBtn.setImage(UIImage(systemName: "character.bubble.fill"), for: .normal)
        miniBubbleBtn.tintColor = .systemCyan
        miniBubbleBtn.addTarget(self, action: #selector(didTapRestoreFromMini), for: .touchUpInside)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleMiniPan(_:)))
        miniBubbleBtn.addGestureRecognizer(pan)
        view.addSubview(miniBubbleBtn)
    }

    func setHUDHiddenForRegionPick(_ hidden: Bool) {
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
        playPauseBtn.setImage(UIImage(systemName: isPaused ? "play.fill" : "pause.fill"), for: .normal)
        playPauseBtn.tintColor = isPaused ? .systemOrange : .systemGreen

        if isComparingOriginal {
            statusDot.backgroundColor = .systemPurple
        } else if isPaused {
            statusDot.backgroundColor = .systemOrange
        } else if isTranslating {
            statusDot.backgroundColor = .systemYellow
        } else {
            statusDot.backgroundColor = .systemGreen
        }

        compareBtn.setImage(UIImage(systemName: isComparingOriginal ? "eye.slash.fill" : "eye"), for: .normal)
        compareBtn.tintColor = isComparingOriginal ? .systemPurple : .white

        let hasWatch = options.hasActiveWatchRegions
        let hasExclude = options.hasActiveExcludeRegions
        if hasWatch && hasExclude {
            regionBtn.tintColor = .systemTeal
        } else if hasWatch {
            regionBtn.tintColor = .systemCyan
        } else if hasExclude {
            regionBtn.tintColor = .systemRed
        } else {
            regionBtn.tintColor = .white
        }

        passBtn.setImage(UIImage(systemName: options.passThroughTouches ? "hand.raised.slash.fill" : "hand.tap.fill"), for: .normal)
        passBtn.tintColor = options.passThroughTouches ? .systemCyan : .systemYellow

        updateRegionGuides()
    }

    func render(items: [LiveTranslatedItem], options: RealtimeTranslateOptions, settings: OmniTranslateSettings) {
        self.options = options
        overlayLayerView.isPassThrough = options.passThroughTouches

        if options.layoutMode == .subtitleDock {
            pillViews.forEach { $0.removeFromSuperview() }
            pillViews.removeAll()
            lastRenderConfigSig = ""

            let combinedTrans = items.map(\.translatedText).joined(separator: "\n")
            let combinedOrig = items.map(\.originalText).joined(separator: " / ")
            if combinedTrans.isEmpty {
                subtitleDock.isHidden = true
                subtitleLabel.text = nil
                subtitleOrigLabel.text = nil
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
                } else {
                    subtitleOrigLabel.isHidden = true
                }
                subtitleDock.alpha = CGFloat(max(0.15, min(1.0, options.overlayAlpha)))
                subtitleDock.isHidden = false
            }
            return
        }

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
                    cornerRadius: corner,
                    padding: pad,
                    settings: settings
                )
                pill.onTap = { [weak self] tapped in
                    self?.onInspectItem?(tapped)
                }
                overlayLayerView.addSubview(pill)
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

    func showErrorBanner(_ message: String) {
        errorHideWork?.cancel()
        errorToastLabel.text = "  \(message)  "
        errorToastLabel.isHidden = false
        let work = DispatchWorkItem { [weak self] in
            self?.errorToastLabel.isHidden = true
        }
        errorHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: work)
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
    }

    @objc private func didTapPlayPause() { onTogglePause?() }
    @objc private func didTapOnce() { onTranslateOnce?() }
    @objc private func didTapCompare() { onToggleCompare?() }
    @objc private func didTapInspectOCR() { onInspectOCR?() }
    @objc private func didTapHistory() { onShowHistory?() }
    @objc private func didTapRegion() { onManageRegions?() }
    @objc private func didTapPassThrough() { onTogglePassThrough?() }

    @objc private func didTapSettings() {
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
    }

    @objc private func didTapRestoreFromMini() {
        isMinimized = false
        miniBubbleBtn.isHidden = true
        hudContainer.isHidden = false
    }

    @objc private func didTapClose() { onStop?() }

    @objc private func handleHUDPan(_ gesture: UIPanGestureRecognizer) {
        let delta = gesture.translation(in: view)
        gesture.setTranslation(.zero, in: view)
        hudContainer.center = CGPoint(x: hudContainer.center.x + delta.x, y: hudContainer.center.y + delta.y)
        clampHUDInsideBounds()
    }

    @objc private func handleMiniPan(_ gesture: UIPanGestureRecognizer) {
        let delta = gesture.translation(in: view)
        gesture.setTranslation(.zero, in: view)
        let safe = view.safeAreaInsets
        miniBubbleBtn.center = CGPoint(
            x: max(safe.left + 22, min(view.bounds.width - safe.right - 22, miniBubbleBtn.center.x + delta.x)),
            y: max(safe.top + 22, min(view.bounds.height - safe.bottom - 22, miniBubbleBtn.center.y + delta.y))
        )
    }

    @objc private func handleSubtitlePan(_ gesture: UIPanGestureRecognizer) {
        let delta = gesture.translation(in: view)
        gesture.setTranslation(.zero, in: view)
        subtitleDock.center = CGPoint(
            x: max(120, min(view.bounds.width - 120, subtitleDock.center.x + delta.x)),
            y: max(80, min(view.bounds.height - 40, subtitleDock.center.y + delta.y))
        )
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
        cornerRadius: CGFloat,
        padding: CGFloat,
        settings: OmniTranslateSettings
    ) {
        self.item = item
        self.renderHash = item.renderHash
        super.init(frame: item.displayRect)

        clipsToBounds = true
        layer.cornerRadius = bgStyle == .transparentOutline ? 2 : cornerRadius

        switch bgStyle {
        case .seamlessInpaint:
            if let patch = item.inpaintedPatch {
                patchImageView.image = patch
                patchImageView.frame = bounds
                patchImageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                patchImageView.contentMode = .scaleToFill
                patchImageView.alpha = CGFloat(max(0.0, min(1.0, settings.bgOpacity)))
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

        label.frame = bounds.insetBy(dx: max(2, padding), dy: 1)
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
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
        gradientLayer.frame = bounds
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
    private var watchRegions: [RealtimeRegionBox]
    private var excludeRegions: [RealtimeRegionBox]
    private let onDone: ([RealtimeRegionBox]?, [RealtimeRegionBox]?) -> Void

    var ownedWindow: UIWindow?

    private var drawingExcludeMode = false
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
        watchRegions: [RealtimeRegionBox],
        excludeRegions: [RealtimeRegionBox],
        onDone: @escaping ([RealtimeRegionBox]?, [RealtimeRegionBox]?) -> Void
    ) {
        self.watchRegions = watchRegions
        self.excludeRegions = excludeRegions
        self.onDone = onDone
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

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

        applyBtn.setTitle("Done & Apply", for: .normal)
        applyBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        applyBtn.tintColor = .systemCyan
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
            dragStart = pt
            activeDraftRect = CGRect(origin: pt, size: .zero)
            draftBorderView.layer.borderColor = (drawingExcludeMode ? UIColor.systemRed : UIColor.systemCyan).cgColor
            draftBorderView.backgroundColor = (drawingExcludeMode ? UIColor.systemRed : UIColor.systemCyan).withAlphaComponent(0.14)
            draftBorderView.isHidden = false
            draftBorderView.frame = activeDraftRect
        case .changed:
            activeDraftRect = CGRect(
                x: min(dragStart.x, pt.x),
                y: min(dragStart.y, pt.y),
                width: abs(pt.x - dragStart.x),
                height: abs(pt.y - dragStart.y)
            ).intersection(view.bounds)
            draftBorderView.frame = activeDraftRect
        case .ended, .cancelled:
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
            break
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
        blocks: [DetectedScreenTextBlock],
        windowBounds: CGRect,
        options: RealtimeTranslateOptions,
        onDone: @escaping (RealtimeTranslateOptions?, Bool) -> Void
    ) {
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

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        dimView.backgroundColor = UIColor.black.withAlphaComponent(0.36)
        dimView.frame = view.bounds
        dimView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(dimView)

        setupControlPanel()
        rebuildDetectedBoxes()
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

        let eff = OmniTranslateConfig.shared.effectiveSettings()
        let excludeRects = options.activeExcludeRects(in: windowBounds)
        let watchRects = options.activeWatchRects(in: windowBounds)

        for (idx, blk) in blocks.enumerated() {
            let reason = RealtimeScreenTranslator.blockFilterReason(
                blk,
                windowBounds: windowBounds,
                ignorePureNumbers: options.ignorePureNumbers,
                excludeRects: excludeRects,
                watchRects: watchRects,
                settings: eff
            )
            let pct = blk.heightPercent(in: windowBounds)
            let pt = Int(round(blk.estimatedPointSize))
            let conf = Int(round(blk.confidence * 100))
            let badgeText = reason == nil
                ? String(format: "%.1f%% · ~%dpt · %d%%", pct, pt, conf)
                : String(format: "SKIP (%@) · %.1f%% · ~%dpt", reason ?? "", pct, pt)

            let color: UIColor = reason == nil ? .systemGreen : .systemYellow
            let box = OCRInspectBoxView(frame: blk.rectInWindow, badgeText: badgeText, tint: color, isFiltered: reason != nil)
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

// MARK: - In-Game Settings Sheet

private final class RealtimeGameSettingsController: UIViewController {
    private var options: RealtimeTranslateOptions
    private var glossary: String
    private let onApply: (RealtimeTranslateOptions, String) -> Void

    private let langControl = UISegmentedControl()
    private let recogControl = UISegmentedControl(items: OmniTranslateRecognitionMode.allCases.map(\.shortName))
    private let styleControl = UISegmentedControl(items: OmniTranslateOverlayStyle.allCases.map(\.shortHUDTitle))
    private let layoutControl = UISegmentedControl(items: RealtimeLayoutMode.allCases.map(\.displayTitle))
    private let speedControl = UISegmentedControl(items: ["Fast 0.55s", "Normal 1.0s", "Eco 2.0s"])
    private let promptControl = UISegmentedControl(items: ["UI", "RPG", "Manga", "Literal", "Custom"])

    private let bgAlphaSlider = UISlider()
    private let textAlphaSlider = UISlider()
    private let fontSlider = UISlider()
    private let minPctSlider = UISlider()
    private let maxPctSlider = UISlider()
    private let confSlider = UISlider()

    private let fontScaleLbl = UILabel()
    private let minPctLbl = UILabel()
    private let maxPctLbl = UILabel()
    private let confLbl = UILabel()

    private let instantClearSwitch = UISwitch()
    private let matchInkSwitch = UISwitch()
    private let dualLangSwitch = UISwitch()
    private let ignoreNumbersSwitch = UISwitch()
    private let passThroughSwitch = UISwitch()
    private let showGuidesSwitch = UISwitch()
    private let blurEffectSwitch = UISwitch()
    private let saveAppOverrideSwitch = UISwitch()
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
        self.options = options
        self.glossary = glossary
        self.onApply = onApply
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 1.0)
        let eff = OmniTranslateConfig.shared.effectiveSettings()

        let titleLbl = UILabel()
        titleLbl.text = "OmniTranslate · Game HUD"
        titleLbl.font = .systemFont(ofSize: 16, weight: .bold)
        titleLbl.textColor = .white

        let doneBtn = UIButton(type: .system)
        doneBtn.setTitle("Apply", for: .normal)
        doneBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        doneBtn.tintColor = .systemCyan
        doneBtn.addTarget(self, action: #selector(didTapDone), for: .touchUpInside)

        let header = UIStackView(arrangedSubviews: [titleLbl, UIView(), doneBtn])
        header.axis = .horizontal
        header.alignment = .center

        for (idx, l) in ["VI", "EN", "ZH", "JA", "KO"].enumerated() {
            langControl.insertSegment(withTitle: l, at: idx, animated: false)
        }
        let langCodes = ["Vietnamese", "English", "Chinese", "Japanese", "Korean"]
        langControl.selectedSegmentIndex = langCodes.firstIndex(of: options.targetLanguage) ?? 0

        recogControl.selectedSegmentIndex = OmniTranslateRecognitionMode.allCases.firstIndex(of: eff.recognitionMode) ?? 0
        styleControl.selectedSegmentIndex = OmniTranslateOverlayStyle.allCases.firstIndex(of: options.bgStyle) ?? 0
        layoutControl.selectedSegmentIndex = RealtimeLayoutMode.allCases.firstIndex(of: options.layoutMode) ?? 0
        if options.intervalSeconds < 0.8 {
            speedControl.selectedSegmentIndex = 0
        } else if options.intervalSeconds > 1.5 {
            speedControl.selectedSegmentIndex = 2
        } else {
            speedControl.selectedSegmentIndex = 1
        }
        promptControl.selectedSegmentIndex = OmniTranslatePromptStyle.allCases.firstIndex(of: eff.promptStyle) ?? 0

        bgAlphaSlider.minimumValue = 0.0
        bgAlphaSlider.maximumValue = 1.0
        bgAlphaSlider.value = Float(options.overlayAlpha)

        textAlphaSlider.minimumValue = 0.25
        textAlphaSlider.maximumValue = 1.0
        textAlphaSlider.value = Float(options.textAlpha)

        fontSlider.minimumValue = 0.70
        fontSlider.maximumValue = 2.20
        fontSlider.value = Float(min(2.20, max(0.70, options.fontScale)))
        fontSlider.addTarget(self, action: #selector(updateDynamicLabels), for: .valueChanged)

        minPctSlider.minimumValue = 0.0
        minPctSlider.maximumValue = 8.0
        minPctSlider.value = Float(min(8.0, eff.minTextHeightPercent))
        minPctSlider.addTarget(self, action: #selector(updateDynamicLabels), for: .valueChanged)

        maxPctSlider.minimumValue = 2.0
        maxPctSlider.maximumValue = 35.0
        maxPctSlider.value = Float(eff.maxTextHeightPercent >= 35.0 ? 35.0 : max(2.0, eff.maxTextHeightPercent))
        maxPctSlider.addTarget(self, action: #selector(updateDynamicLabels), for: .valueChanged)

        confSlider.minimumValue = 0.0
        confSlider.maximumValue = 0.95
        confSlider.value = Float(eff.minOCRConfidence)
        confSlider.addTarget(self, action: #selector(updateDynamicLabels), for: .valueChanged)

        updateDynamicLabels()

        instantClearSwitch.isOn = options.instantClearOnChange
        matchInkSwitch.isOn = options.matchOriginalInk
        dualLangSwitch.isOn = options.dualLanguageSubtitle
        ignoreNumbersSwitch.isOn = options.ignorePureNumbers
        passThroughSwitch.isOn = options.passThroughTouches
        showGuidesSwitch.isOn = options.showRegionGuides
        blurEffectSwitch.isOn = eff.enableOverlayBlur
        saveAppOverrideSwitch.isOn = true

        glossaryField.text = glossary
        glossaryField.font = .systemFont(ofSize: 13)
        glossaryField.textColor = .white
        glossaryField.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        glossaryField.layer.cornerRadius = 8
        glossaryField.heightAnchor.constraint(equalToConstant: 72).isActive = true

        let manageRegionsBtn = UIButton(type: .system)
        manageRegionsBtn.setTitle("Manage Watch & Exclude Regions (\(options.watchRegions.count) / \(options.excludeRegions.count))", for: .normal)
        manageRegionsBtn.tintColor = .systemCyan
        manageRegionsBtn.addTarget(self, action: #selector(didTapManageRegions), for: .touchUpInside)

        let inspectOCRBtn = UIButton(type: .system)
        inspectOCRBtn.setTitle("Inspect Detected OCR Text & Sizes", for: .normal)
        inspectOCRBtn.tintColor = .systemMint
        inspectOCRBtn.addTarget(self, action: #selector(didTapInspectOCR), for: .touchUpInside)

        let clearCacheBtn = UIButton(type: .system)
        clearCacheBtn.setTitle("Clear Translation Memory Cache", for: .normal)
        clearCacheBtn.tintColor = .systemOrange
        clearCacheBtn.addTarget(self, action: #selector(didTapClearCacheBtn(_:)), for: .touchUpInside)

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)

        let stack = UIStackView(arrangedSubviews: [
            header,
            manageRegionsBtn,
            inspectOCRBtn,
            sectionLabel("Target Language"), langControl,
            sectionLabel("Text Recognition (OCR vs Vision AI)"), recogControl,
            sectionLabel("Background Blending Style"), styleControl,
            sectionLabel("Background Opacity"), bgAlphaSlider,
            sectionLabel("Text Opacity"), textAlphaSlider,
            sectionLabel("Layout Mode"), layoutControl,
            sectionLabel("Translation Prompt Style"), promptControl,
            fontScaleLbl, fontSlider,
            minPctLbl, minPctSlider,
            maxPctLbl, maxPctSlider,
            confLbl, confSlider,
            sectionLabel("Scan Speed"), speedControl,
            switchRow("Instant Clear Old Text When Scene Changes", toggle: instantClearSwitch),
            switchRow("Show Region Outlines on Screen", toggle: showGuidesSwitch),
            switchRow("Enable Blur Effect (Higher GPU Usage)", toggle: blurEffectSwitch),
            switchRow("Match Original Text Ink Color", toggle: matchInkSwitch),
            switchRow("Dual-Language in Subtitle Box", toggle: dualLangSwitch),
            switchRow("Ignore Pure Numbers / FPS / HP Counters", toggle: ignoreNumbersSwitch),
            switchRow("Pass-Through Touches to Game", toggle: passThroughSwitch),
            switchRow("Save Changes to This App's Profile", toggle: saveAppOverrideSwitch),
            sectionLabel("Game Context / Glossary (saved per game)"), glossaryField,
            clearCacheBtn,
        ])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            stack.topAnchor.constraint(equalTo: scroll.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.widthAnchor),
        ])
    }

    @objc private func updateDynamicLabels() {
        for lbl in [fontScaleLbl, minPctLbl, maxPctLbl, confLbl] {
            lbl.font = .systemFont(ofSize: 12, weight: .semibold)
            lbl.textColor = UIColor.white.withAlphaComponent(0.76)
        }
        fontScaleLbl.text = String(format: "Text Size Scale: %.2fx", fontSlider.value)
        minPctLbl.text = String(format: "Min Text Height Threshold: %.1f%%", minPctSlider.value)
        maxPctLbl.text = maxPctSlider.value >= 34.8 ? "Max Text Height Threshold: Unlimited" : String(format: "Max Text Height Threshold: %.1f%% (blocks large titles)", maxPctSlider.value)
        confLbl.text = "Min OCR Clarity Confidence: \(Int(round(confSlider.value * 100)))%"
    }

    private func sectionLabel(_ title: String) -> UILabel {
        let l = UILabel()
        l.text = title
        l.font = .systemFont(ofSize: 12, weight: .semibold)
        l.textColor = UIColor.white.withAlphaComponent(0.7)
        return l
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

    @objc private func didTapClearCacheBtn(_ sender: UIButton) {
        didTapClearCache = true
        sender.setTitle("Cache Will Clear on Apply ✓", for: .normal)
        sender.isEnabled = false
    }

    @objc private func didTapDone() {
        let langCodes = ["Vietnamese", "English", "Chinese", "Japanese", "Korean"]
        let idx = max(0, min(langCodes.count - 1, langControl.selectedSegmentIndex))
        options.targetLanguage = langCodes[idx]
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
        options.fontScale = Double(fontSlider.value)
        options.instantClearOnChange = instantClearSwitch.isOn
        options.matchOriginalInk = matchInkSwitch.isOn
        options.dualLanguageSubtitle = dualLangSwitch.isOn
        options.ignorePureNumbers = ignoreNumbersSwitch.isOn
        options.passThroughTouches = passThroughSwitch.isOn
        options.showRegionGuides = showGuidesSwitch.isOn

        let minP = Double(minPctSlider.value)
        let maxP = maxPctSlider.value >= 34.8 ? 100.0 : Double(maxPctSlider.value)
        let conf = Double(confSlider.value)
        let useBlur = blurEffectSwitch.isOn

        let chosenPromptStyle = OmniTranslatePromptStyle.allCases[max(0, min(OmniTranslatePromptStyle.allCases.count - 1, promptControl.selectedSegmentIndex))]
        let trimmedGlossary = (glossaryField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let saveForThisApp = saveAppOverrideSwitch.isOn

        if saveForThisApp, let bid = Bundle.main.bundleIdentifier, !bid.isEmpty {
            OmniTranslateConfig.shared.updateCurrentAppOverride { ov in
                ov.targetLanguage = self.options.targetLanguage
                ov.recognitionMode = chosenRecog
                ov.promptStyle = chosenPromptStyle
                ov.overlayStyle = self.options.bgStyle
                ov.bgOpacity = self.options.overlayAlpha
                ov.textOpacity = self.options.textAlpha
                ov.autoFontScale = self.options.fontScale
                ov.instantClearOnChange = self.options.instantClearOnChange
                ov.dualLanguageSubtitle = self.options.dualLanguageSubtitle
                ov.textColorMode = self.options.matchOriginalInk ? .autoOriginalInk : .autoContrast
                ov.minTextHeightPercent = minP
                ov.maxTextHeightPercent = maxP
                ov.minOCRConfidence = conf
                ov.enableOverlayBlur = useBlur
                if !trimmedGlossary.isEmpty {
                    ov.glossaryEntries = OmniTranslateGlossaryEntry.parseLines(trimmedGlossary)
                }
            }
        } else {
            OmniTranslateConfig.shared.update { s in
                s.recognitionMode = chosenRecog
                s.promptStyle = chosenPromptStyle
                s.instantClearOnChange = self.options.instantClearOnChange
                s.minTextHeightPercent = minP
                s.maxTextHeightPercent = maxP
                s.minOCRConfidence = conf
                s.enableOverlayBlur = useBlur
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
