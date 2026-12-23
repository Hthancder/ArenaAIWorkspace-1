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
    var watchRegionX: Double? = nil
    var watchRegionY: Double? = nil
    var watchRegionW: Double? = nil
    var watchRegionH: Double? = nil
    var excludeRegionX: Double? = nil
    var excludeRegionY: Double? = nil
    var excludeRegionW: Double? = nil
    var excludeRegionH: Double? = nil

    var bgStyle: OmniTranslateOverlayStyle {
        get { OmniTranslateOverlayStyle(rawValue: bgStyleRaw) ?? .seamlessInpaint }
        set { bgStyleRaw = newValue.rawValue }
    }

    var layoutMode: RealtimeLayoutMode {
        get { RealtimeLayoutMode(rawValue: layoutModeRaw) ?? .tightInPlace }
        set { layoutModeRaw = newValue.rawValue }
    }

    var watchRegionNormalized: CGRect? {
        get {
            guard let x = watchRegionX, let y = watchRegionY, let w = watchRegionW, let h = watchRegionH,
                  w > 0.04, h > 0.04
            else { return nil }
            return CGRect(x: x, y: y, width: w, height: h)
        }
        set {
            if let r = newValue {
                watchRegionX = Double(r.minX)
                watchRegionY = Double(r.minY)
                watchRegionW = Double(r.width)
                watchRegionH = Double(r.height)
            } else {
                watchRegionX = nil
                watchRegionY = nil
                watchRegionW = nil
                watchRegionH = nil
            }
        }
    }

    var excludeRegionNormalized: CGRect? {
        get {
            guard let x = excludeRegionX, let y = excludeRegionY, let w = excludeRegionW, let h = excludeRegionH,
                  w > 0.03, h > 0.03
            else { return nil }
            return CGRect(x: x, y: y, width: w, height: h)
        }
        set {
            if let r = newValue {
                excludeRegionX = Double(r.minX)
                excludeRegionY = Double(r.minY)
                excludeRegionW = Double(r.width)
                excludeRegionH = Double(r.height)
            } else {
                excludeRegionX = nil
                excludeRegionY = nil
                excludeRegionW = nil
                excludeRegionH = nil
            }
        }
    }

    func watchRegion(in bounds: CGRect) -> CGRect? {
        guard let norm = watchRegionNormalized else { return nil }
        return CGRect(
            x: bounds.minX + norm.minX * bounds.width,
            y: bounds.minY + norm.minY * bounds.height,
            width: norm.width * bounds.width,
            height: norm.height * bounds.height
        ).intersection(bounds)
    }

    func excludeRegion(in bounds: CGRect) -> CGRect? {
        guard let norm = excludeRegionNormalized else { return nil }
        return CGRect(
            x: bounds.minX + norm.minX * bounds.width,
            y: bounds.minY + norm.minY * bounds.height,
            width: norm.width * bounds.width,
            height: norm.height * bounds.height
        ).intersection(bounds)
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
    let topBgColor: UIColor
    let bottomBgColor: UIColor
    let fgColor: UIColor
    let needsStroke: Bool
    let strokeColor: UIColor
    let strokeWidth: CGFloat
    let inpaintedPatch: UIImage?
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
    private var activeSessionToken: UUID = UUID()

    // Translation memory LRU cache (up to 2,000 entries persisted per game+language)
    private var translationCache: [String: String] = [:]
    private var cacheOrder: [String] = []
    private var loadedCacheSignature: String = ""
    private var pendingDiskSaveWork: DispatchWorkItem?
    private let maxCacheEntries = 2000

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
        options.watchRegionNormalized = norm
        saveOptions()
        lastFrameSignature = nil
        lastWatchdogSignature = nil
        lastSubmittedKeys = []
        start(in: window)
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
        ensureDiskCacheLoaded()
        hudController?.render(items: isCompareOriginal ? [] : currentItems, options: options, settings: eff)
        scheduleTimers()
    }

    // MARK: - Lifecycle

    func start(in window: UIWindow) {
        let eff = OmniTranslateConfig.shared.effectiveSettings()
        // Sync defaults from Global / Per-App override if user configured one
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
        vc.onPickRegion = { [weak self] in self?.toggleOrPickRegion(isExclude: false) }
        vc.onPickExcludeRegion = { [weak self] in self?.toggleOrPickRegion(isExclude: true) }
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
            if langChanged {
                self.ensureDiskCacheLoaded()
                self.clearDisplayedItemsImmediately()
                self.lastFrameSignature = nil
                self.lastSubmittedKeys = []
                self.recentDialogueHistory.removeAll()
                self.triggerScanCycle(force: true)
            } else if styleChanged {
                self.lastFrameSignature = nil
                self.triggerScanCycle(force: true)
            } else {
                self.relayoutCurrentItems()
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

    /// Immediately evict stale pills whose source text disappeared or changed on screen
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

    // MARK: - Alerts / History / Region Selection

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

        let alert = UIAlertController(
            title: "Inspect Translation",
            message: "Original:\n\(item.originalText)\n\nTranslated:\n\(item.translatedText)",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Copy Translation", style: .default) { _ in
            UIPasteboard.general.string = item.translatedText
        })
        alert.addAction(UIAlertAction(title: "Copy Original", style: .default) { _ in
            UIPasteboard.general.string = item.originalText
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

    private func toggleOrPickRegion(isExclude: Bool) {
        guard let win = sourceWindow else { return }
        if !isExclude && options.watchRegionNormalized != nil {
            options.watchRegionNormalized = nil
            saveOptions()
            lastFrameSignature = nil
            lastWatchdogSignature = nil
            lastSubmittedKeys = []
            hudController?.updateState(isPaused: isPaused, isTranslating: isCycleInFlight, isComparingOriginal: isCompareOriginal, options: options, glossary: gameGlossary)
            triggerScanCycle(force: true)
            return
        }
        if isExclude && options.excludeRegionNormalized != nil {
            options.excludeRegionNormalized = nil
            saveOptions()
            lastFrameSignature = nil
            lastWatchdogSignature = nil
            lastSubmittedKeys = []
            hudController?.updateState(isPaused: isPaused, isTranslating: isCycleInFlight, isComparingOriginal: isCompareOriginal, options: options, glossary: gameGlossary)
            triggerScanCycle(force: true)
            return
        }
        presentRegionSelector(in: win, isExclude: isExclude)
    }

    private func presentRegionSelector(in window: UIWindow, isExclude: Bool) {
        guard !isSelectingRegion else { return }
        isSelectingRegion = true
        let wasPaused = isPaused
        stopTimers()
        hudController?.setHUDHiddenForRegionPick(true)

        let selectorVC = RealtimeRegionSelectViewController(isExcludeMode: isExclude) { [weak self] normalizedRect in
            guard let self else { return }
            self.isSelectingRegion = false
            self.hudController?.setHUDHiddenForRegionPick(false)
            if let normalizedRect {
                if isExclude {
                    self.options.excludeRegionNormalized = (normalizedRect == .zero) ? nil : normalizedRect
                } else {
                    self.options.watchRegionNormalized = (normalizedRect.width >= 0.99 && normalizedRect.height >= 0.99) ? nil : normalizedRect
                }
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
            if !wasPaused {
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
        pickerWin.rootViewController = selectorVC
        pickerWin.makeKeyAndVisible()
        selectorVC.ownedWindow = pickerWin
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

        // Fast lightweight 0.28s watchdog to immediately wipe old translations when the screen changes
        if options.instantClearOnChange {
            motionWatchdogTimer = Timer.scheduledTimer(withTimeInterval: 0.28, repeats: true) { [weak self] _ in
                self?.runFastMotionWatchdog()
            }
        }
    }

    private func runFastMotionWatchdog() {
        guard isActive, !isPaused, !isSelectingRegion, !autoPausedBySystem,
              options.instantClearOnChange, !currentItems.isEmpty,
              let win = sourceWindow,
              let snapshot = ScreenTextScanner.captureSnapshot(of: win, afterScreenUpdates: false),
              let cgImage = snapshot.cgImage
        else { return }

        let watchRect = options.watchRegion(in: win.bounds)
        guard let sig = Self.computeFrameSignature(of: cgImage, windowBounds: win.bounds, regionInWindow: watchRect) else { return }
        defer { lastWatchdogSignature = sig }

        let eff = OmniTranslateConfig.shared.effectiveSettings()
        let clearThreshold = max(2.2, eff.sceneCutClearThreshold)
        if let ref = lastFrameSignature ?? lastWatchdogSignature {
            let mad = Self.meanAbsoluteDiff(ref, sig)
            if mad >= clearThreshold {
                clearDisplayedItemsImmediately()
                lastFrameSignature = nil
                if !isCycleInFlight {
                    triggerScanCycle(force: true)
                }
            }
        }
    }

    // MARK: - Scan Cycle (Apple Vision OCR OR Direct Vision AI)

    private func triggerScanCycle(force: Bool) {
        guard isActive, !isCycleInFlight, !isSelectingRegion, let win = sourceWindow else { return }
        if let hudWin = hudWindow, hudWin.bounds.size != win.bounds.size {
            hudWin.frame = win.bounds
        }

        guard let snapshot = ScreenTextScanner.captureSnapshot(of: win, afterScreenUpdates: false),
              let cgImage = snapshot.cgImage
        else { return }

        let eff = OmniTranslateConfig.shared.effectiveSettings()
        let watchRect = options.watchRegion(in: win.bounds)
        let sig = Self.computeFrameSignature(of: cgImage, windowBounds: win.bounds, regionInWindow: watchRect)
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
                watchRect: watchRect,
                settings: eff,
                token: token
            )
            return
        }

        ScreenTextScanner.recognizeText(
            in: snapshot,
            windowBounds: win.bounds,
            regionInWindow: watchRect,
            preferredLanguages: eff.ocrPreferredLanguages,
            tightParagraphMerge: true
        ) { [weak self] rawBlocks in
            guard let self, self.isActive, self.activeSessionToken == token else { return }
            if rawBlocks.isEmpty && eff.recognitionMode == .hybridVision {
                self.runDirectVisionAICycle(
                    snapshot: snapshot,
                    windowBounds: win.bounds,
                    watchRect: watchRect,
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
                self.isCycleInFlight = false

                switch result {
                case let .success(detections):
                    let excludeRect = self.options.excludeRegion(in: windowBounds)
                    var rawItems: [LiveTranslatedItem] = []

                    for det in detections {
                        let winRect = CGRect(
                            x: targetArea.minX + det.normalizedRect.minX * targetArea.width,
                            y: targetArea.minY + det.normalizedRect.minY * targetArea.height,
                            width: max(48, det.normalizedRect.width * targetArea.width),
                            height: max(22, det.normalizedRect.height * targetArea.height)
                        ).intersection(windowBounds)

                        if let excludeRect, excludeRect.contains(CGPoint(x: winRect.midX, y: winRect.midY)) {
                            continue
                        }
                        guard Self.isTranslatableGameText(det.originalText, ignorePureNumbers: self.options.ignorePureNumbers, ignorePhrases: settings.ignorePhrases)
                            || det.originalText == "(Vision AI)"
                        else { continue }

                        let key = Self.normalizeCacheKey(det.originalText)
                        self.storeCache(key: key, value: det.translatedText)
                        self.recordHistory(original: det.originalText, translated: det.translatedText)

                        let styled = self.makeStyledLiveItem(
                            original: det.originalText,
                            key: key,
                            rectInWindow: winRect,
                            translated: det.translatedText,
                            snapshot: snapshot,
                            windowBounds: windowBounds,
                            settings: settings
                        )
                        rawItems.append(styled)
                    }

                    let laidOut = Self.solveTightNonOverlappingLayout(
                        rawItems: rawItems,
                        bounds: windowBounds,
                        safeInsets: self.sourceWindow?.safeAreaInsets ?? .zero,
                        options: self.options,
                        settings: settings
                    )
                    self.currentItems = laidOut
                    self.hudController?.render(items: self.isCompareOriginal ? [] : laidOut, options: self.options, settings: settings)
                    self.hudController?.updateState(isPaused: self.isPaused, isTranslating: false, isComparingOriginal: self.isCompareOriginal, options: self.options, glossary: self.gameGlossary)

                case let .failure(err):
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
        let excludeRect = options.excludeRegion(in: windowBounds)

        let filtered = rawBlocks.filter { block in
            if let excludeRect {
                let center = CGPoint(x: block.rectInWindow.midX, y: block.rectInWindow.midY)
                if excludeRect.contains(center) {
                    return false
                }
            }
            return Self.isTranslatableGameText(
                block.text,
                ignorePureNumbers: options.ignorePureNumbers,
                ignorePhrases: cfg.ignorePhrases
            )
        }

        guard !filtered.isEmpty else {
            isCycleInFlight = false
            clearDisplayedItemsImmediately()
            lastSubmittedKeys.removeAll()
            hudController?.updateState(isPaused: isPaused, isTranslating: false, isComparingOriginal: isCompareOriginal, options: options, glossary: gameGlossary)
            return
        }

        let limited = Array(filtered.prefix(16))
        let newKeys = limited.map { Self.normalizeCacheKey($0.text) }

        // IMMEDIATELY remove any old translated pills whose original text has disappeared or changed!
        if options.instantClearOnChange {
            pruneStaleDisplayedItems(matching: limited)
        }

        if !force && Self.blockSetsAreEquivalent(lastSubmittedKeys, newKeys) && !currentItems.isEmpty {
            isCycleInFlight = false
            let refreshed = buildDisplayItems(from: limited, snapshot: snapshot, windowBounds: windowBounds, settings: cfg)
            if !refreshed.isEmpty {
                currentItems = refreshed
                hudController?.render(items: isCompareOriginal ? [] : refreshed, options: options, settings: cfg)
            }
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
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.40, execute: work)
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
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.40, execute: work)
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
            isCycleInFlight = false
            let built = buildDisplayItems(from: limited, snapshot: snapshot, windowBounds: windowBounds, settings: cfg)
            currentItems = built
            hudController?.render(items: isCompareOriginal ? [] : built, options: options, settings: cfg)
            hudController?.updateState(isPaused: isPaused, isTranslating: false, isComparingOriginal: isCompareOriginal, options: options, glossary: gameGlossary)
            return
        }

        // Show already-cached blocks immediately while uncached new blocks wait for API
        let partialCached = buildDisplayItems(from: limited, snapshot: snapshot, windowBounds: windowBounds, settings: cfg)
        currentItems = partialCached
        hudController?.render(items: isCompareOriginal ? [] : partialCached, options: options, settings: cfg)
        hudController?.updateState(isPaused: isPaused, isTranslating: true, isComparingOriginal: isCompareOriginal, options: options, glossary: gameGlossary)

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
                self.isCycleInFlight = false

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
                    let finalItems = self.buildDisplayItems(from: limited, snapshot: snapshot, windowBounds: windowBounds, settings: cfg)
                    self.currentItems = finalItems
                    self.hudController?.render(items: self.isCompareOriginal ? [] : finalItems, options: self.options, settings: cfg)
                    self.hudController?.updateState(isPaused: self.isPaused, isTranslating: false, isComparingOriginal: self.isCompareOriginal, options: self.options, glossary: self.gameGlossary)

                case let .failure(err):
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

    private func buildDisplayItems(
        from blocks: [DetectedScreenTextBlock],
        snapshot: UIImage,
        windowBounds: CGRect,
        settings: OmniTranslateSettings
    ) -> [LiveTranslatedItem] {
        var rawItems: [LiveTranslatedItem] = []
        for blk in blocks {
            let key = Self.normalizeCacheKey(blk.text)
            guard let translated = lookupCache(key), !translated.isEmpty else { continue }
            rawItems.append(makeStyledLiveItem(
                original: blk.text,
                key: key,
                rectInWindow: blk.rectInWindow,
                translated: translated,
                snapshot: snapshot,
                windowBounds: windowBounds,
                settings: settings
            ))
        }

        return Self.solveTightNonOverlappingLayout(
            rawItems: rawItems,
            bounds: windowBounds,
            safeInsets: sourceWindow?.safeAreaInsets ?? .zero,
            options: options,
            settings: settings
        )
    }

    private func makeStyledLiveItem(
        original: String,
        key: String,
        rectInWindow: CGRect,
        translated: String,
        snapshot: UIImage,
        windowBounds: CGRect,
        settings: OmniTranslateSettings
    ) -> LiveTranslatedItem {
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
            topBg = UIColor.black.withAlphaComponent(bgAlpha)
            bottomBg = UIColor.black.withAlphaComponent(bgAlpha)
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

        return LiveTranslatedItem(
            originalText: original,
            normalizedKey: key,
            sourceRect: rectInWindow,
            displayRect: rectInWindow,
            translatedText: translated,
            fontSize: 13.0,
            topBgColor: topBg,
            bottomBgColor: bottomBg,
            fgColor: fg,
            needsStroke: needsStroke,
            strokeColor: strokeColor,
            strokeWidth: CGFloat(max(0.8, min(5.0, settings.strokeWidth))),
            inpaintedPatch: patch
        )
    }

    // MARK: - Tight-Fit & Non-Overlapping Collision Solver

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
            let scale = CGFloat(max(0.70, min(1.65, options.fontScale)))
            let startingFont: CGFloat
            if settings.fontSizeMode == .fixed {
                startingFont = CGFloat(max(9.0, min(32.0, settings.fixedFontSize)))
            } else {
                startingFont = min(18.0, max(10.5, estLineH * 0.68)) * scale
            }

            let maxAllowedW = min(safeRect.width, max(item.sourceRect.width + 64, min(safeRect.width * 0.72, item.sourceRect.width * 1.30)))
            let (fitSize, chosenFont) = measureTightBox(
                text: item.translatedText,
                preferredWidth: max(item.sourceRect.width, 40),
                maxWidth: maxAllowedW,
                maxPreferredHeight: max(item.sourceRect.height * 1.42, estLineH * 2.3),
                startingFontSize: startingFont,
                fixedMode: settings.fontSizeMode == .fixed,
                padding: pad,
                settings: settings
            )

            let boxW = options.bgStyle == .seamlessInpaint
                ? min(safeRect.width, max(item.sourceRect.width, fitSize.width))
                : min(safeRect.width, max(fitSize.width, 32))
            let boxH = options.bgStyle == .seamlessInpaint
                ? min(safeRect.height * 0.45, max(item.sourceRect.height, fitSize.height))
                : min(safeRect.height * 0.45, max(fitSize.height, 20))
            let clampedX = max(safeRect.minX, min(safeRect.maxX - boxW, item.sourceRect.minX))
            let clampedY = max(safeRect.minY, min(safeRect.maxY - boxH, item.sourceRect.minY))
            var rect = CGRect(x: clampedX, y: clampedY, width: boxW, height: boxH)

            var safety = 0
            while safety < 20 {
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
        fixedMode: Bool,
        padding: CGFloat,
        settings: OmniTranslateSettings
    ) -> (size: CGSize, fontSize: CGFloat) {
        let padH = padding * 2 + 2
        let padV = max(3, padding)
        let weight = settings.overlayFontWeight.uiFontWeight

        if fixedMode {
            let font = settings.fontFamily.makeUIFont(size: startingFontSize, weight: weight, customName: settings.customFontName)
            let singleRect = (text as NSString).boundingRect(
                with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: 60),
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
        for stepFont in stride(from: startingFontSize, through: 9.2, by: -0.8) {
            chosenFont = stepFont
            let font = settings.fontFamily.makeUIFont(size: stepFont, weight: weight, customName: settings.customFontName)
            let singleRect = (text as NSString).boundingRect(
                with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: 48),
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

    // MARK: - Helpers: Crop, Noise Filter, Similarity, Pixel Diff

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

// MARK: - Game Overlay View Controller & HUD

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
    var onPickRegion: (() -> Void)?
    var onPickExcludeRegion: (() -> Void)?
    var onTogglePassThrough: (() -> Void)?
    var onUpdateOptions: ((RealtimeTranslateOptions, String) -> Void)?
    var onInspectItem: ((LiveTranslatedItem) -> Void)?
    var onStop: (() -> Void)?

    private let overlayLayerView = PassthroughOverlayContainerView()
    private let regionGuideLayer = CAShapeLayer()
    private let excludeGuideLayer = CAShapeLayer()
    private var pillViews: [LiveTranslatedPillView] = []

    private let subtitleDock = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let subtitleOrigLabel = UILabel()
    private let subtitleLabel = UILabel()

    private let hudContainer = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let statusDot = UIView()
    private let playPauseBtn = UIButton(type: .system)
    private let onceBtn = UIButton(type: .system)
    private let compareBtn = UIButton(type: .system)
    private let historyBtn = UIButton(type: .system)
    private let regionBtn = UIButton(type: .system)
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
        regionGuideLayer.strokeColor = UIColor.systemCyan.withAlphaComponent(0.35).cgColor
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
        updateRegionGuides()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        regionGuideLayer.frame = overlayLayerView.bounds
        excludeGuideLayer.frame = overlayLayerView.bounds
        updateRegionGuides()
        clampHUDInsideBounds()
    }

    private func setupSubtitleDock() {
        subtitleDock.isHidden = true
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
        subtitleDock.contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            subtitleDock.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            subtitleDock.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            subtitleDock.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.90),
            stack.topAnchor.constraint(equalTo: subtitleDock.contentView.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: subtitleDock.contentView.bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: subtitleDock.contentView.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: subtitleDock.contentView.trailingAnchor, constant: -14),
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleSubtitlePan(_:)))
        subtitleDock.addGestureRecognizer(pan)
    }

    private func setupHUD() {
        hudContainer.layer.cornerRadius = 18
        hudContainer.clipsToBounds = true
        hudContainer.layer.borderWidth = 0.8
        hudContainer.layer.borderColor = UIColor.systemCyan.withAlphaComponent(0.6).cgColor
        let hudW: CGFloat = min(352, max(280, view.bounds.width - 20))
        hudContainer.frame = CGRect(x: max(10, view.bounds.midX - hudW / 2), y: max(46, view.safeAreaInsets.top + 8), width: hudW, height: 36)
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

        historyBtn.setImage(UIImage(systemName: "list.bullet.rectangle"), for: .normal)
        historyBtn.tintColor = .white
        historyBtn.addTarget(self, action: #selector(didTapHistory), for: .touchUpInside)

        regionBtn.setImage(UIImage(systemName: "crop"), for: .normal)
        regionBtn.tintColor = .white
        regionBtn.addTarget(self, action: #selector(didTapRegion), for: .touchUpInside)
        let regionHold = UILongPressGestureRecognizer(target: self, action: #selector(didHoldRegion(_:)))
        regionHold.minimumPressDuration = 0.42
        regionBtn.addGestureRecognizer(regionHold)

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
            statusDot, playPauseBtn, onceBtn, compareBtn, historyBtn, regionBtn, passBtn, settingsBtn, minimizeBtn, closeBtn,
        ])
        stack.axis = .horizontal
        stack.distribution = .equalSpacing
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        hudContainer.contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: hudContainer.contentView.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: hudContainer.contentView.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: hudContainer.contentView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: hudContainer.contentView.bottomAnchor),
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
        miniBubbleBtn.backgroundColor = UIColor.black.withAlphaComponent(0.75)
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

        let hasWatch = options.watchRegionNormalized != nil
        let hasExclude = options.excludeRegionNormalized != nil
        regionBtn.tintColor = hasWatch ? .systemCyan : (hasExclude ? .systemRed : .white)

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
            let combinedTrans = items.map(\.translatedText).joined(separator: "\n")
            let combinedOrig = items.map(\.originalText).joined(separator: " / ")
            if combinedTrans.isEmpty {
                subtitleDock.isHidden = true
                subtitleLabel.text = nil
                subtitleOrigLabel.text = nil
            } else {
                let sz = settings.fontSizeMode == .fixed
                    ? CGFloat(max(11, min(28, settings.fixedFontSize)))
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
        pillViews.forEach { $0.removeFromSuperview() }
        pillViews.removeAll()

        let corner = CGFloat(max(0, min(18, settings.overlayCornerRadius)))
        let pad = CGFloat(max(1, min(12, settings.boxPadding)))

        for item in items {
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
            pillViews.append(pill)
        }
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
        if let r = options.watchRegion(in: overlayLayerView.bounds) {
            regionGuideLayer.path = UIBezierPath(roundedRect: r, cornerRadius: 8).cgPath
            regionGuideLayer.isHidden = false
        } else {
            regionGuideLayer.path = nil
            regionGuideLayer.isHidden = true
        }

        if let ex = options.excludeRegion(in: overlayLayerView.bounds) {
            excludeGuideLayer.path = UIBezierPath(roundedRect: ex, cornerRadius: 8).cgPath
            excludeGuideLayer.isHidden = false
        } else {
            excludeGuideLayer.path = nil
            excludeGuideLayer.isHidden = true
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
    @objc private func didTapHistory() { onShowHistory?() }
    @objc private func didTapRegion() { onPickRegion?() }

    @objc private func didHoldRegion(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onPickExcludeRegion?()
    }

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
    private let item: LiveTranslatedItem
    private let patchImageView = UIImageView()
    private let gradientLayer = CAGradientLayer()
    private let label = UILabel()
    var onTap: ((LiveTranslatedItem) -> Void)?

    init(
        item: LiveTranslatedItem,
        bgStyle: OmniTranslateOverlayStyle,
        cornerRadius: CGFloat,
        padding: CGFloat,
        settings: OmniTranslateSettings
    ) {
        self.item = item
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
        label.textAlignment = .left
        label.adjustsFontSizeToFitWidth = settings.fontSizeMode != .fixed
        label.minimumScaleFactor = 0.72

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
            label.layer.shadowColor = item.strokeColor.cgColor
            label.layer.shadowOffset = CGSize(width: 0, height: 1)
            label.layer.shadowRadius = bgStyle == .transparentOutline ? 2.2 : 1.4
            label.layer.shadowOpacity = 0.9
        } else {
            label.font = font
            label.textColor = item.fgColor
            label.text = item.translatedText
        }
        addSubview(label)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)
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

// MARK: - Watch / Exclude Region Selector

private final class RealtimeRegionSelectViewController: UIViewController {
    private let isExcludeMode: Bool
    private let onDone: (CGRect?) -> Void
    var ownedWindow: UIWindow?

    private let dimLayer = CAShapeLayer()
    private let borderView = UIView()
    private let hintPill = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let hintLabel = UILabel()
    private let bar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let confirmBtn = UIButton(type: .system)
    private let fullBtn = UIButton(type: .system)
    private let cancelBtn = UIButton(type: .system)

    private var dragStart: CGPoint = .zero
    private var selectedRect: CGRect = .zero {
        didSet { updateMask() }
    }

    init(isExcludeMode: Bool = false, onDone: @escaping (CGRect?) -> Void) {
        self.isExcludeMode = isExcludeMode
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

        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = UIColor.black.withAlphaComponent(0.35).cgColor
        view.layer.addSublayer(dimLayer)

        borderView.isHidden = true
        borderView.isUserInteractionEnabled = false
        borderView.layer.borderWidth = 2.0
        borderView.layer.borderColor = (isExcludeMode ? UIColor.systemRed : UIColor.systemCyan).cgColor
        borderView.layer.cornerRadius = 8
        view.addSubview(borderView)

        hintPill.layer.cornerRadius = 15
        hintPill.clipsToBounds = true
        hintPill.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hintPill)

        hintLabel.text = isExcludeMode
            ? "Drag an Exclude Zone (ignore chat / FPS / minimap)"
            : "Drag to choose Watch Region (dialogue / subtitles)"
        hintLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        hintLabel.textColor = .white
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        hintPill.contentView.addSubview(hintLabel)

        bar.layer.cornerRadius = 18
        bar.clipsToBounds = true
        bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)

        confirmBtn.setTitle(isExcludeMode ? "Set Exclude Zone" : "Use Region", for: .normal)
        confirmBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        confirmBtn.tintColor = isExcludeMode ? .systemRed : .systemCyan
        confirmBtn.isEnabled = false
        confirmBtn.addTarget(self, action: #selector(didTapConfirm), for: .touchUpInside)

        fullBtn.setTitle(isExcludeMode ? "Clear Exclude" : "Full Screen", for: .normal)
        fullBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        fullBtn.tintColor = .white
        fullBtn.addTarget(self, action: #selector(didTapClearOrFull), for: .touchUpInside)

        cancelBtn.setTitle("Cancel", for: .normal)
        cancelBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        cancelBtn.tintColor = UIColor.white.withAlphaComponent(0.75)
        cancelBtn.addTarget(self, action: #selector(didTapCancel), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [confirmBtn, fullBtn, cancelBtn])
        stack.axis = .horizontal
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        bar.contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            hintPill.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            hintPill.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hintLabel.topAnchor.constraint(equalTo: hintPill.contentView.topAnchor, constant: 7),
            hintLabel.bottomAnchor.constraint(equalTo: hintPill.contentView.bottomAnchor, constant: -7),
            hintLabel.leadingAnchor.constraint(equalTo: hintPill.contentView.leadingAnchor, constant: 14),
            hintLabel.trailingAnchor.constraint(equalTo: hintPill.contentView.trailingAnchor, constant: -14),

            bar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            bar.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.topAnchor.constraint(equalTo: bar.contentView.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: bar.contentView.bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: bar.contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: bar.contentView.trailingAnchor, constant: -16),
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleDrag(_:)))
        view.addGestureRecognizer(pan)
        updateMask()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        dimLayer.frame = view.bounds
        updateMask()
    }

    private func updateMask() {
        let outer = UIBezierPath(rect: view.bounds)
        if selectedRect.width > 20, selectedRect.height > 20 {
            outer.append(UIBezierPath(roundedRect: selectedRect, cornerRadius: 8))
            borderView.isHidden = false
            borderView.frame = selectedRect
            confirmBtn.isEnabled = true
        } else {
            borderView.isHidden = true
            confirmBtn.isEnabled = false
        }
        dimLayer.path = outer.cgPath
    }

    @objc private func handleDrag(_ gesture: UIPanGestureRecognizer) {
        let pt = gesture.location(in: view)
        switch gesture.state {
        case .began:
            dragStart = pt
            selectedRect = CGRect(origin: pt, size: .zero)
        case .changed, .ended:
            selectedRect = CGRect(
                x: min(startX: dragStart.x, pt.x),
                y: min(startY: dragStart.y, pt.y),
                width: abs(pt.x - dragStart.x),
                height: abs(pt.y - dragStart.y)
            ).intersection(view.bounds)
        default:
            break
        }
    }

    private func min(startX a: CGFloat, _ b: CGFloat) -> CGFloat { Swift.min(a, b) }
    private func min(startY a: CGFloat, _ b: CGFloat) -> CGFloat { Swift.min(a, b) }

    @objc private func didTapConfirm() {
        guard view.bounds.width > 0, view.bounds.height > 0 else {
            closeWith(nil)
            return
        }
        let norm = CGRect(
            x: selectedRect.minX / view.bounds.width,
            y: selectedRect.minY / view.bounds.height,
            width: selectedRect.width / view.bounds.width,
            height: selectedRect.height / view.bounds.height
        )
        closeWith(norm)
    }

    @objc private func didTapClearOrFull() {
        closeWith(isExcludeMode ? .zero : CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    @objc private func didTapCancel() {
        closeWith(nil)
    }

    private func closeWith(_ rect: CGRect?) {
        ownedWindow?.isHidden = true
        ownedWindow?.rootViewController = nil
        ownedWindow = nil
        onDone(rect)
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
    private let instantClearSwitch = UISwitch()
    private let matchInkSwitch = UISwitch()
    private let dualLangSwitch = UISwitch()
    private let ignoreNumbersSwitch = UISwitch()
    private let passThroughSwitch = UISwitch()
    private let saveAppOverrideSwitch = UISwitch()
    private let glossaryField = UITextView()
    private var didTapClearCache = false

    var onClearCache: (() -> Void)?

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
        fontSlider.maximumValue = 1.60
        fontSlider.value = Float(options.fontScale)

        instantClearSwitch.isOn = options.instantClearOnChange
        matchInkSwitch.isOn = options.matchOriginalInk
        dualLangSwitch.isOn = options.dualLanguageSubtitle
        ignoreNumbersSwitch.isOn = options.ignorePureNumbers
        passThroughSwitch.isOn = options.passThroughTouches
        saveAppOverrideSwitch.isOn = false

        glossaryField.text = glossary
        glossaryField.font = .systemFont(ofSize: 13)
        glossaryField.textColor = .white
        glossaryField.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        glossaryField.layer.cornerRadius = 8
        glossaryField.heightAnchor.constraint(equalToConstant: 72).isActive = true

        let resetRegionBtn = UIButton(type: .system)
        resetRegionBtn.setTitle("Reset Watch Region (Full Screen)", for: .normal)
        resetRegionBtn.tintColor = .systemCyan
        resetRegionBtn.isHidden = options.watchRegionNormalized == nil
        resetRegionBtn.addTarget(self, action: #selector(didTapResetRegionBtn(_:)), for: .touchUpInside)

        let resetExcludeBtn = UIButton(type: .system)
        resetExcludeBtn.setTitle("Clear Exclude Zone", for: .normal)
        resetExcludeBtn.tintColor = .systemRed
        resetExcludeBtn.isHidden = options.excludeRegionNormalized == nil
        resetExcludeBtn.addTarget(self, action: #selector(didTapResetExcludeBtn(_:)), for: .touchUpInside)

        let clearCacheBtn = UIButton(type: .system)
        clearCacheBtn.setTitle("Clear Translation Memory Cache", for: .normal)
        clearCacheBtn.tintColor = .systemOrange
        clearCacheBtn.addTarget(self, action: #selector(didTapClearCacheBtn(_:)), for: .touchUpInside)

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)

        let stack = UIStackView(arrangedSubviews: [
            header,
            sectionLabel("Target Language"), langControl,
            sectionLabel("Text Recognition (OCR vs Vision AI)"), recogControl,
            sectionLabel("Background Blending Style"), styleControl,
            sectionLabel("Background Opacity"), bgAlphaSlider,
            sectionLabel("Text Opacity"), textAlphaSlider,
            sectionLabel("Layout Mode"), layoutControl,
            sectionLabel("Translation Prompt Style"), promptControl,
            sectionLabel("Text Size Scale"), fontSlider,
            sectionLabel("Scan Speed"), speedControl,
            switchRow("Instant Clear Old Text When Scene Changes", toggle: instantClearSwitch),
            switchRow("Match Original Text Ink Color", toggle: matchInkSwitch),
            switchRow("Dual-Language in Subtitle Box", toggle: dualLangSwitch),
            switchRow("Ignore Pure Numbers / FPS / HP Counters", toggle: ignoreNumbersSwitch),
            switchRow("Pass-Through Touches to Game", toggle: passThroughSwitch),
            switchRow("Save Language/Style as Per-App Profile", toggle: saveAppOverrideSwitch),
            sectionLabel("Game Context / Glossary (saved per game)"), glossaryField,
            resetRegionBtn,
            resetExcludeBtn,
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

    @objc private func didTapResetRegionBtn(_ sender: UIButton) {
        options.watchRegionNormalized = nil
        sender.setTitle("Watch Region Reset ✓", for: .normal)
        sender.isEnabled = false
    }

    @objc private func didTapResetExcludeBtn(_ sender: UIButton) {
        options.excludeRegionNormalized = nil
        sender.setTitle("Exclude Zone Cleared ✓", for: .normal)
        sender.isEnabled = false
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

        let chosenPromptStyle = OmniTranslatePromptStyle.allCases[max(0, min(OmniTranslatePromptStyle.allCases.count - 1, promptControl.selectedSegmentIndex))]
        let trimmedGlossary = (glossaryField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let saveForThisApp = saveAppOverrideSwitch.isOn

        OmniTranslateConfig.shared.update { s in
            if saveForThisApp, let bid = Bundle.main.bundleIdentifier, !bid.isEmpty {
                let appName = (Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String)
                    ?? (Bundle.main.infoDictionary?["CFBundleName"] as? String)
                    ?? bid
                var ov = s.appOverrides.first(where: { $0.bundleID.caseInsensitiveCompare(bid) == .orderedSame })
                    ?? OmniTranslateAppOverride(bundleID: bid, appName: appName)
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
                if !trimmedGlossary.isEmpty {
                    ov.glossaryEntries = OmniTranslateGlossaryEntry.parseLines(trimmedGlossary)
                }
                if let existingIdx = s.appOverrides.firstIndex(where: { $0.bundleID.caseInsensitiveCompare(bid) == .orderedSame }) {
                    s.appOverrides[existingIdx] = ov
                } else {
                    s.appOverrides.append(ov)
                }
            } else {
                s.recognitionMode = chosenRecog
                s.promptStyle = chosenPromptStyle
                s.instantClearOnChange = self.options.instantClearOnChange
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
