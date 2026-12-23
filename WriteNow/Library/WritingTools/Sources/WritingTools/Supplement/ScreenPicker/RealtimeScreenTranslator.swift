//
//  RealtimeScreenTranslator.swift
//  WritingTools
//

import OpenAI
import UIKit

enum RealtimeOverlayBgStyle: String, CaseIterable {
    case transparentOutline = "transparent"
    case darkGlass = "dark_glass"
    case adaptive = "adaptive"

    var displayTitle: String {
        switch self {
        case .transparentOutline: return "Transparent"
        case .darkGlass: return "Dark HUD"
        case .adaptive: return "Adaptive"
        }
    }
}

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
    var targetLanguage: String = {
        let lang = Locale.preferredLanguages.first?.lowercased() ?? "vi"
        return lang.hasPrefix("vi") ? "Vietnamese" : "English"
    }()
    var intervalSeconds: Double = 1.1
    var bgStyleRaw: String = RealtimeOverlayBgStyle.transparentOutline.rawValue
    var overlayAlpha: Double = 0.35
    var layoutModeRaw: String = RealtimeLayoutMode.tightInPlace.rawValue
    var ignorePureNumbers: Bool = true
    var passThroughTouches: Bool = true
    var fontScale: Double = 1.0
    var watchRegionX: Double? = nil
    var watchRegionY: Double? = nil
    var watchRegionW: Double? = nil
    var watchRegionH: Double? = nil

    var bgStyle: RealtimeOverlayBgStyle {
        get { RealtimeOverlayBgStyle(rawValue: bgStyleRaw) ?? .transparentOutline }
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
                watchRegionX = Double(max(0, min(0.95, r.origin.x)))
                watchRegionY = Double(max(0, min(0.95, r.origin.y)))
                watchRegionW = Double(max(0.05, min(1.0, r.width)))
                watchRegionH = Double(max(0.05, min(1.0, r.height)))
            } else {
                watchRegionX = nil
                watchRegionY = nil
                watchRegionW = nil
                watchRegionH = nil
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
}

private struct LiveTranslatedItem {
    let id = UUID()
    let originalText: String
    let normalizedKey: String
    let sourceRect: CGRect
    var displayRect: CGRect
    let translatedText: String
    let fontSize: CGFloat
    let bgColor: UIColor
    let fgColor: UIColor
}

final class RealtimeScreenTranslator: NSObject {
    static let shared = RealtimeScreenTranslator()

    private static let optionsDefaultsKey = "OmniAIRealtimeTranslateOptionsV1"
    private static let glossaryPrefixKey = "OmniAIGameGlossaryV1_"

    private(set) var isActive: Bool = false
    private var isPaused: Bool = false
    private var isCycleInFlight: Bool = false
    private var isSelectingRegion: Bool = false

    private weak var sourceWindow: UIWindow?
    private var hudWindow: RealtimeGameOverlayWindow?
    private weak var hudController: RealtimeGameOverlayViewController?
    private var scanTimer: Timer?

    private var options: RealtimeTranslateOptions = RealtimeScreenTranslator.loadOptions()
    private var gameGlossary: String = RealtimeScreenTranslator.loadGlossary()

    private var lastFrameSignature: [UInt8]?
    private var lastOCRExecutedAt: Date = .distantPast
    private var lastSubmittedKeys: [String] = []
    private var currentItems: [LiveTranslatedItem] = []

    // LRU Translation Memory (max 500 phrases)
    private var translationCache: [String: String] = [:]
    private var cacheOrder: [String] = []
    private let maxCacheCount = 500
    private var activeSessionToken = UUID()

    override private init() {
        super.init()
    }

    private static var currentBundleKey: String {
        let bid = Bundle.main.bundleIdentifier ?? "default"
        return glossaryPrefixKey + bid
    }

    private static func loadOptions() -> RealtimeTranslateOptions {
        guard let data = UserDefaults.standard.data(forKey: optionsDefaultsKey),
              let decoded = try? JSONDecoder().decode(RealtimeTranslateOptions.self, from: data)
        else {
            return RealtimeTranslateOptions()
        }
        return decoded
    }

    private func saveOptions() {
        if let data = try? JSONEncoder().encode(options) {
            UserDefaults.standard.set(data, forKey: Self.optionsDefaultsKey)
        }
    }

    private static func loadGlossary() -> String {
        UserDefaults.standard.string(forKey: currentBundleKey) ?? ""
    }

    private func saveGlossary(_ value: String) {
        gameGlossary = value
        UserDefaults.standard.set(value, forKey: Self.currentBundleKey)
        clearCache()
    }

    private func clearCache() {
        translationCache.removeAll()
        cacheOrder.removeAll()
        lastSubmittedKeys.removeAll()
    }

    func start(in window: UIWindow) {
        if isActive {
            if sourceWindow !== window {
                stop()
            } else {
                isPaused = false
                hudController?.updateState(
                    isPaused: isPaused,
                    isTranslating: isCycleInFlight,
                    options: options,
                    glossary: gameGlossary
                )
                scheduleTimer()
                triggerScanCycle(force: true)
                return
            }
        }

        // Dismiss static overlay if any so screen stays clean
        InPlaceTextReplacementManager.shared.clearAll()

        sourceWindow = window
        isActive = true
        isPaused = false
        isCycleInFlight = false
        lastFrameSignature = nil
        lastOCRExecutedAt = .distantPast
        lastSubmittedKeys = []
        currentItems = []
        activeSessionToken = UUID()

        let vc = RealtimeGameOverlayViewController(
            sourceWindow: window,
            options: options,
            glossary: gameGlossary
        )
        vc.onTogglePause = { [weak self] in
            self?.togglePause()
        }
        vc.onTranslateOnce = { [weak self] in
            self?.triggerScanCycle(force: true)
        }
        vc.onPickRegion = { [weak self] in
            self?.toggleOrPickRegion()
        }
        vc.onUpdateOptions = { [weak self] updated, newGlossary in
            guard let self else { return }
            let langChanged = updated.targetLanguage != self.options.targetLanguage
            let intervalChanged = abs(updated.intervalSeconds - self.options.intervalSeconds) > 0.05
            let regionChanged = updated.watchRegionNormalized != self.options.watchRegionNormalized
            self.options = updated
            self.saveOptions()
            if let newGlossary, newGlossary != self.gameGlossary {
                self.saveGlossary(newGlossary)
            }
            if langChanged {
                self.clearCache()
            }
            if regionChanged {
                self.lastFrameSignature = nil
                self.lastSubmittedKeys = []
            }
            if intervalChanged && !self.isPaused {
                self.scheduleTimer()
            }
            self.relayoutCurrentItems()
            if langChanged || regionChanged {
                self.triggerScanCycle(force: true)
            }
        }
        vc.onInspectItem = { [weak self] item in
            guard let self, let win = self.sourceWindow else { return }
            self.isPaused = true
            self.scanTimer?.invalidate()
            self.hudController?.updateState(isPaused: true, isTranslating: false, options: self.options, glossary: self.gameGlossary)
            let host = UIView(frame: item.sourceRect)
            host.backgroundColor = .clear
            host.isUserInteractionEnabled = false
            win.addSubview(host)
            Presenter.shared.presentExtractedText(
                item.originalText,
                fromHostView: host,
                parentController: nil,
                anchorRectInHost: host.bounds,
                slotIndex: 0,
                onCompleteAndClose: { [weak host] in host?.removeFromSuperview() }
            )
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
        win.isHidden = false

        hudWindow = win
        hudController = vc

        scheduleTimer()
        triggerScanCycle(force: true)
    }

    func stop() {
        activeSessionToken = UUID()
        scanTimer?.invalidate()
        scanTimer = nil
        isActive = false
        isPaused = false
        isCycleInFlight = false
        isSelectingRegion = false
        currentItems.removeAll()
        lastFrameSignature = nil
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
            scanTimer?.invalidate()
            scanTimer = nil
        } else {
            scheduleTimer()
            triggerScanCycle(force: true)
        }
        hudController?.updateState(
            isPaused: isPaused,
            isTranslating: isCycleInFlight,
            options: options,
            glossary: gameGlossary
        )
    }

    func resetCacheAndRescan() {
        clearCache()
        lastFrameSignature = nil
        if isActive && !isPaused {
            triggerScanCycle(force: true)
        }
    }

    private func toggleOrPickRegion() {
        guard let win = sourceWindow else { return }
        if options.watchRegionNormalized != nil {
            options.watchRegionNormalized = nil
            saveOptions()
            lastFrameSignature = nil
            lastSubmittedKeys = []
            hudController?.updateState(isPaused: isPaused, isTranslating: isCycleInFlight, options: options, glossary: gameGlossary)
            triggerScanCycle(force: true)
            return
        }
        presentWatchRegionSelector(in: win)
    }

    private func presentWatchRegionSelector(in window: UIWindow) {
        guard !isSelectingRegion else { return }
        isSelectingRegion = true
        let wasPaused = isPaused
        scanTimer?.invalidate()
        hudController?.setHUDHiddenForRegionPick(true)

        let selectorVC = RealtimeRegionSelectViewController { [weak self] normalizedRect in
            guard let self else { return }
            self.isSelectingRegion = false
            self.hudController?.setHUDHiddenForRegionPick(false)
            if let normalizedRect {
                self.options.watchRegionNormalized = normalizedRect
                self.saveOptions()
                self.lastFrameSignature = nil
                self.lastSubmittedKeys = []
            }
            self.hudController?.updateState(isPaused: self.isPaused, isTranslating: self.isCycleInFlight, options: self.options, glossary: self.gameGlossary)
            if !wasPaused {
                self.scheduleTimer()
                self.triggerScanCycle(force: true)
            }
        }

        let pickerWin = UIWindow(frame: window.bounds)
        if let scene = window.windowScene {
            let sceneWin = UIWindow(windowScene: scene)
            sceneWin.frame = window.bounds
            sceneWin.backgroundColor = .clear
            sceneWin.isOpaque = false
            sceneWin.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.statusBar.rawValue + 60)
            sceneWin.rootViewController = selectorVC
            sceneWin.makeKeyAndVisible()
            selectorVC.ownedWindow = sceneWin
        } else {
            pickerWin.backgroundColor = .clear
            pickerWin.isOpaque = false
            pickerWin.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.statusBar.rawValue + 60)
            pickerWin.rootViewController = selectorVC
            pickerWin.makeKeyAndVisible()
            selectorVC.ownedWindow = pickerWin
        }
    }

    private func scheduleTimer() {
        scanTimer?.invalidate()
        let interval = max(0.55, min(3.5, options.intervalSeconds))
        scanTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self, self.isActive, !self.isPaused, !self.isSelectingRegion else { return }
            self.triggerScanCycle(force: false)
        }
    }

    private func triggerScanCycle(force: Bool) {
        guard isActive, !isCycleInFlight, !isSelectingRegion, let win = sourceWindow else { return }
        if let hudWin = hudWindow, hudWin.bounds.size != win.bounds.size {
            hudWin.frame = win.bounds
        }

        guard let snapshot = ScreenTextScanner.captureSnapshot(of: win, afterScreenUpdates: false),
              let cgImage = snapshot.cgImage
        else { return }

        let watchRect = options.watchRegion(in: win.bounds)
        let sig = Self.computeFrameSignature(of: cgImage, windowBounds: win.bounds, regionInWindow: watchRect)
        let now = Date()
        if !force,
           let prevSig = lastFrameSignature,
           let sig,
           now.timeIntervalSince(lastOCRExecutedAt) < 2.8
        {
            let mad = Self.meanAbsoluteDiff(prevSig, sig)
            if mad < 2.6 {
                return
            }
        }
        lastFrameSignature = sig
        lastOCRExecutedAt = now
        isCycleInFlight = true
        let token = activeSessionToken

        ScreenTextScanner.recognizeText(
            in: snapshot,
            windowBounds: win.bounds,
            regionInWindow: watchRect,
            preferredLanguages: Configurator.shared.settings.ocrPreferredLanguages,
            tightParagraphMerge: true
        ) { [weak self] rawBlocks in
            guard let self, self.isActive, self.activeSessionToken == token else { return }
            self.handleRecognizedBlocks(rawBlocks, snapshot: snapshot, windowBounds: win.bounds, force: force, token: token)
        }
    }

    private func handleRecognizedBlocks(
        _ rawBlocks: [DetectedScreenTextBlock],
        snapshot: UIImage,
        windowBounds: CGRect,
        force: Bool,
        token: UUID
    ) {
        let filtered = rawBlocks.filter { block in
            Self.isTranslatableGameText(block.text, ignorePureNumbers: options.ignorePureNumbers)
        }

        guard !filtered.isEmpty else {
            isCycleInFlight = false
            if !currentItems.isEmpty {
                currentItems = []
                hudController?.render(items: [], options: options)
            }
            hudController?.updateState(isPaused: isPaused, isTranslating: false, options: options, glossary: gameGlossary)
            return
        }

        let limited = Array(filtered.prefix(16))
        let newKeys = limited.map { Self.normalizeCacheKey($0.text) }

        if !force && Self.blockSetsAreEquivalent(lastSubmittedKeys, newKeys) && !currentItems.isEmpty {
            // Text content didn't meaningfully change — keep current overlays steady with updated positions if needed
            isCycleInFlight = false
            let refreshed = buildDisplayItems(from: limited, snapshot: snapshot, windowBounds: windowBounds)
            if !refreshed.isEmpty {
                currentItems = refreshed
                hudController?.render(items: refreshed, options: options)
            }
            hudController?.updateState(isPaused: isPaused, isTranslating: false, options: options, glossary: gameGlossary)
            return
        }

        lastSubmittedKeys = newKeys

        var uncachedIndices: [Int] = []
        for (idx, key) in newKeys.enumerated() {
            if lookupCache(key) == nil {
                uncachedIndices.append(idx)
            }
        }

        // Fast path: everything already in Translation Memory Cache!
        if uncachedIndices.isEmpty {
            isCycleInFlight = false
            let built = buildDisplayItems(from: limited, snapshot: snapshot, windowBounds: windowBounds)
            currentItems = built
            hudController?.render(items: built, options: options)
            hudController?.updateState(isPaused: isPaused, isTranslating: false, options: options, glossary: gameGlossary)
            return
        }

        // If some blocks are cached, render cached immediately so HUD feels responsive while AI translates new lines
        let partialCached = buildDisplayItems(from: limited, snapshot: snapshot, windowBounds: windowBounds)
        if !partialCached.isEmpty {
            currentItems = partialCached
            hudController?.render(items: partialCached, options: options)
        }

        hudController?.updateState(isPaused: isPaused, isTranslating: true, options: options, glossary: gameGlossary)

        let uncachedBlocks = uncachedIndices.map { limited[$0] }
        let numberedInput = uncachedBlocks.enumerated().map { idx, blk in
            "[\(idx + 1)] \(blk.text.replacingOccurrences(of: "\n", with: " "))"
        }.joined(separator: "\n")

        let targetLang = options.targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        let glossaryTrimmed = gameGlossary.trimmingCharacters(in: .whitespacesAndNewlines)
        let glossaryClause = glossaryTrimmed.isEmpty
            ? ""
            : "\nGame context / glossary / tone guide: \(glossaryTrimmed)"

        let sysPrompt = """
        You are a fast, accurate real-time game & screen translator.
        Translate each numbered text line into natural, concise \(targetLang.isEmpty ? "Vietnamese" : targetLang).
        Rules:
        - Keep translations concise so they fit cleanly over game dialogue boxes, buttons, and HUD labels.
        - If a line is already in \(targetLang), keep it unchanged.
        - Preserve proper names, skill names, stats, and formatting symbols where appropriate.\(glossaryClause)
        CRITICAL OUTPUT FORMAT:
        Return ONLY the translated lines using the EXACT same [1], [2], ... numbering on separate lines, with no extra commentary.
        """

        let query = ChatQuery(
            messages: [
                .system(.init(content: sysPrompt)),
                .user(.init(content: .string(numberedInput))),
            ],
            model: Configurator.shared.mid,
            temperature: 0.2
        )

        Configurator.shared.openAI.chats(query: query) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.isActive, self.activeSessionToken == token else { return }
                self.isCycleInFlight = false

                switch result {
                case let .success(res):
                    let rawJoined = res.choices.compactMap { $0.message.content?.string }.joined()
                    let raw = Configurator.shared.settings.stripThinkingTags
                        ? PromptComposer.stripThinkingTags(from: rawJoined)
                        : rawJoined
                    let parsed = Self.parseNumberedTranslations(raw, expectedCount: uncachedBlocks.count)
                    for (localIdx, blk) in uncachedBlocks.enumerated() {
                        if let translated = parsed[localIdx], !translated.isEmpty {
                            let key = Self.normalizeCacheKey(blk.text)
                            self.storeCache(key: key, value: translated)
                        }
                    }
                    let finalItems = self.buildDisplayItems(from: limited, snapshot: snapshot, windowBounds: windowBounds)
                    self.currentItems = finalItems
                    self.hudController?.render(items: finalItems, options: self.options)
                    self.hudController?.updateState(isPaused: self.isPaused, isTranslating: false, options: self.options, glossary: self.gameGlossary)

                case let .failure(err):
                    self.hudController?.showErrorBanner(err.localizedDescription)
                    self.hudController?.updateState(isPaused: self.isPaused, isTranslating: false, options: self.options, glossary: self.gameGlossary)
                }
            }
        }
    }

    private func relayoutCurrentItems() {
        guard !currentItems.isEmpty, let win = sourceWindow else {
            hudController?.render(items: [], options: options)
            return
        }
        let recomputed = Self.solveTightNonOverlappingLayout(
            rawItems: currentItems,
            bounds: win.bounds,
            safeInsets: win.safeAreaInsets,
            options: options
        )
        currentItems = recomputed
        hudController?.render(items: recomputed, options: options)
    }

    private func buildDisplayItems(
        from blocks: [DetectedScreenTextBlock],
        snapshot: UIImage,
        windowBounds: CGRect
    ) -> [LiveTranslatedItem] {
        var rawItems: [LiveTranslatedItem] = []
        for blk in blocks {
            let key = Self.normalizeCacheKey(blk.text)
            guard let translated = lookupCache(key), !translated.isEmpty else { continue }

            let colors: (bg: UIColor, fg: UIColor)
            switch options.bgStyle {
            case .transparentOutline:
                colors = (.clear, .white)
            case .darkGlass:
                colors = (UIColor.black.withAlphaComponent(CGFloat(max(0.08, min(0.88, options.overlayAlpha)))), .white)
            case .adaptive:
                let sampled = InPlaceTextReplacementManager.sampleColors(in: snapshot, rect: blk.rectInWindow, windowBounds: windowBounds)
                let a = CGFloat(max(0.25, min(0.95, options.overlayAlpha + 0.35)))
                colors = (sampled.bg.withAlphaComponent(a), sampled.fg)
            }

            rawItems.append(
                LiveTranslatedItem(
                    originalText: blk.text,
                    normalizedKey: key,
                    sourceRect: blk.rectInWindow,
                    displayRect: blk.rectInWindow,
                    translatedText: translated,
                    fontSize: 13.0,
                    bgColor: colors.bg,
                    fgColor: colors.fg
                )
            )
        }

        return Self.solveTightNonOverlappingLayout(
            rawItems: rawItems,
            bounds: windowBounds,
            safeInsets: sourceWindow?.safeAreaInsets ?? .zero,
            options: options
        )
    }

    // MARK: - Tight-Fit & Non-Overlapping Collision Solver

    private static func solveTightNonOverlappingLayout(
        rawItems: [LiveTranslatedItem],
        bounds: CGRect,
        safeInsets: UIEdgeInsets,
        options: RealtimeTranslateOptions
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

        for var item in sorted {
            let lineCount = max(1, item.originalText.components(separatedBy: .newlines).count)
            let estLineH = item.sourceRect.height / CGFloat(lineCount)
            let scale = CGFloat(max(0.75, min(1.45, options.fontScale)))
            let baseFont = min(17.5, max(10.5, estLineH * 0.68)) * scale

            let maxAllowedW = min(safeRect.width, max(item.sourceRect.width + 72, min(safeRect.width * 0.66, item.sourceRect.width * 1.28)))
            let (fitSize, chosenFont) = measureTightBox(
                text: item.translatedText,
                preferredWidth: max(item.sourceRect.width, 44),
                maxWidth: maxAllowedW,
                maxPreferredHeight: max(item.sourceRect.height * 1.38, estLineH * 2.2),
                startingFontSize: baseFont
            )

            let boxW = min(safeRect.width, max(fitSize.width, 32))
            let boxH = min(safeRect.height * 0.45, max(fitSize.height, 20))
            let clampedX = max(safeRect.minX, min(safeRect.maxX - boxW, item.sourceRect.minX))
            let clampedY = max(safeRect.minY, min(safeRect.maxY - boxH, item.sourceRect.minY))
            var rect = CGRect(x: clampedX, y: clampedY, width: boxW, height: boxH)

            // Non-overlapping pass: nudge down (or up if hitting bottom) until 0 intersections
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
                        // Try horizontal shift if room exists on the right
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
        startingFontSize: CGFloat
    ) -> (size: CGSize, fontSize: CGFloat) {
        let padH: CGFloat = 10
        let padV: CGFloat = 4
        var chosenFont = startingFontSize
        var bestSize = CGSize(width: preferredWidth, height: maxPreferredHeight)

        for stepFont in stride(from: startingFontSize, through: 9.5, by: -0.8) {
            chosenFont = stepFont
            let font = UIFont.systemFont(ofSize: stepFont, weight: .semibold)
            // First try fitting inside preferredWidth
            let singleRect = (text as NSString).boundingRect(
                with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: 40),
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
            let totalW = min(maxWidth, ceil(measured.width) + padH)
            let totalH = ceil(measured.height) + padV
            bestSize = CGSize(width: totalW, height: totalH)
            if totalH <= maxPreferredHeight {
                return (bestSize, stepFont)
            }
        }
        return (bestSize, chosenFont)
    }

    // MARK: - LRU Cache & Change Detection Helpers

    private func lookupCache(_ key: String) -> String? {
        guard let val = translationCache[key] else { return nil }
        if let idx = cacheOrder.firstIndex(of: key) {
            cacheOrder.remove(at: idx)
            cacheOrder.append(key)
        }
        return val
    }

    private func storeCache(key: String, value: String) {
        translationCache[key] = value
        if let idx = cacheOrder.firstIndex(of: key) {
            cacheOrder.remove(at: idx)
        }
        cacheOrder.append(key)
        while cacheOrder.count > maxCacheCount, let oldest = cacheOrder.first {
            cacheOrder.removeFirst()
            translationCache.removeValue(forKey: oldest)
        }
    }

    private static func normalizeCacheKey(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private static func isTranslatableGameText(_ raw: String, ignorePureNumbers: Bool) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        // Allow single CJK ideographs/kana/hangul if needed, otherwise require >= 2 chars
        let hasCJK = trimmed.unicodeScalars.contains { scalar in
            (0x4E00 ... 0x9FFF).contains(scalar.value)
                || (0x3040 ... 0x30FF).contains(scalar.value)
                || (0xAC00 ... 0xD7AF).contains(scalar.value)
        }
        if !hasCJK && trimmed.count < 2 {
            return false
        }

        let hasLetters = trimmed.unicodeScalars.contains { CharacterSet.letters.contains($0) }
        if ignorePureNumbers && !hasLetters {
            return false
        }

        // Ignore common FPS/ping counters e.g. "60 FPS", "24ms", "Lv.12" when no real sentence/word
        let lower = trimmed.lowercased()
        if ignorePureNumbers {
            if lower.hasSuffix("fps") || lower.hasSuffix("ms") || lower.hasSuffix("hz") {
                let lettersOnly = trimmed.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
                if lettersOnly <= 3 { return false }
            }
        }
        return trimmed.rangeOfCharacter(from: .alphanumerics) != nil
    }

    private static func blockSetsAreEquivalent(_ a: [String], _ b: [String]) -> Bool {
        guard a.count == b.count, !a.isEmpty else { return false }
        for (s1, s2) in zip(a, b) {
            if s1 == s2 { continue }
            if characterBigramSimilarity(s1, s2) < 0.90 {
                return false
            }
        }
        return true
    }

    private static func characterBigramSimilarity(_ s1: String, _ s2: String) -> Double {
        if s1 == s2 { return 1.0 }
        let c1 = Array(s1)
        let c2 = Array(s2)
        if c1.count < 2 || c2.count < 2 { return s1 == s2 ? 1.0 : 0.0 }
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
        return result
    }
}

// MARK: - Pass-through Game Overlay Window

private final class RealtimeGameOverlayWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        if hit === self || hit === rootViewController?.view {
            return nil
        }
        return hit
    }
}

// MARK: - Live Overlay + Game Floating HUD Controller

private final class RealtimeGameOverlayViewController: UIViewController {
    private weak var sourceWindow: UIWindow?
    private var options: RealtimeTranslateOptions
    private var glossary: String
    private var isPaused: Bool = false
    private var isTranslating: Bool = false
    private var isHUDMinimized: Bool = false

    private let overlayLayerView = PassthroughOverlayContainerView()
    private let regionGuideLayer = CAShapeLayer()
    private var labelViews: [UIView] = []
    private let subtitleDock = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let subtitleLabel = UILabel()

    private let hudContainer = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let statusDot = UIView()
    private let playPauseBtn = UIButton(type: .system)
    private let onceBtn = UIButton(type: .system)
    private let regionBtn = UIButton(type: .system)
    private let passBtn = UIButton(type: .system)
    private let settingsBtn = UIButton(type: .system)
    private let minimizeBtn = UIButton(type: .system)
    private let closeBtn = UIButton(type: .system)
    private let miniBubbleBtn = UIButton(type: .system)
    private let statusToastLabel = UILabel()

    private var currentItems: [LiveTranslatedItem] = []

    var onTogglePause: (() -> Void)?
    var onTranslateOnce: (() -> Void)?
    var onPickRegion: (() -> Void)?
    var onUpdateOptions: ((RealtimeTranslateOptions, String?) -> Void)?
    var onInspectItem: ((LiveTranslatedItem) -> Void)?
    var onStop: (() -> Void)?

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
        overlayLayerView.isPassThrough = true
        view.addSubview(overlayLayerView)

        regionGuideLayer.fillColor = UIColor.clear.cgColor
        regionGuideLayer.strokeColor = UIColor.systemCyan.withAlphaComponent(0.42).cgColor
        regionGuideLayer.lineWidth = 1.2
        regionGuideLayer.lineDashPattern = [6, 4]
        overlayLayerView.layer.addSublayer(regionGuideLayer)

        setupSubtitleDock()
        setupHUD()
        setupMiniBubble()
        updateRegionGuide()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        regionGuideLayer.frame = overlayLayerView.bounds
        updateRegionGuide()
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

        subtitleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        subtitleLabel.textColor = .white
        subtitleLabel.numberOfLines = 4
        subtitleLabel.textAlignment = .center
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleDock.contentView.addSubview(subtitleLabel)

        NSLayoutConstraint.activate([
            subtitleDock.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            subtitleDock.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            subtitleDock.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.90),
            subtitleLabel.topAnchor.constraint(equalTo: subtitleDock.contentView.topAnchor, constant: 8),
            subtitleLabel.bottomAnchor.constraint(equalTo: subtitleDock.contentView.bottomAnchor, constant: -8),
            subtitleLabel.leadingAnchor.constraint(equalTo: subtitleDock.contentView.leadingAnchor, constant: 14),
            subtitleLabel.trailingAnchor.constraint(equalTo: subtitleDock.contentView.trailingAnchor, constant: -14),
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleSubtitlePan(_:)))
        subtitleDock.addGestureRecognizer(pan)
    }

    private func setupHUD() {
        hudContainer.layer.cornerRadius = 18
        hudContainer.clipsToBounds = true
        hudContainer.layer.borderWidth = 0.8
        hudContainer.layer.borderColor = UIColor.systemCyan.withAlphaComponent(0.6).cgColor
        hudContainer.frame = CGRect(x: max(12, view.bounds.midX - 150), y: max(48, view.safeAreaInsets.top + 8), width: 300, height: 36)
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

        regionBtn.setImage(UIImage(systemName: "crop"), for: .normal)
        regionBtn.tintColor = .white
        regionBtn.addTarget(self, action: #selector(didTapRegion), for: .touchUpInside)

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

        let stack = UIStackView(arrangedSubviews: [statusDot, playPauseBtn, onceBtn, regionBtn, passBtn, settingsBtn, minimizeBtn, closeBtn])
        stack.axis = .horizontal
        stack.spacing = 10
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        hudContainer.contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: hudContainer.contentView.topAnchor, constant: 5),
            stack.bottomAnchor.constraint(equalTo: hudContainer.contentView.bottomAnchor, constant: -5),
            stack.leadingAnchor.constraint(equalTo: hudContainer.contentView.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: hudContainer.contentView.trailingAnchor, constant: -10),
        ])

        for b in [playPauseBtn, onceBtn, regionBtn, passBtn, settingsBtn, minimizeBtn, closeBtn] {
            b.widthAnchor.constraint(equalToConstant: 26).isActive = true
            b.heightAnchor.constraint(equalToConstant: 26).isActive = true
        }

        hudContainer.layoutIfNeeded()
        let fit = hudContainer.contentView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        hudContainer.frame.size = CGSize(width: max(268, fit.width), height: 36)
        hudContainer.center = CGPoint(x: view.bounds.midX, y: max(view.safeAreaInsets.top + 28, 56))

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleHUDPan(_:)))
        hudContainer.addGestureRecognizer(pan)

        statusToastLabel.isHidden = true
        statusToastLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        statusToastLabel.textColor = .white
        statusToastLabel.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        statusToastLabel.layer.cornerRadius = 8
        statusToastLabel.clipsToBounds = true
        statusToastLabel.textAlignment = .center
        statusToastLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusToastLabel)
        NSLayoutConstraint.activate([
            statusToastLabel.topAnchor.constraint(equalTo: hudContainer.bottomAnchor, constant: 6),
            statusToastLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        ])
    }

    private func setupMiniBubble() {
        miniBubbleBtn.isHidden = true
        miniBubbleBtn.frame = CGRect(x: view.bounds.width - 48, y: view.bounds.midY, width: 38, height: 38)
        miniBubbleBtn.layer.cornerRadius = 19
        miniBubbleBtn.backgroundColor = UIColor.black.withAlphaComponent(0.68)
        miniBubbleBtn.layer.borderWidth = 1
        miniBubbleBtn.layer.borderColor = UIColor.systemCyan.withAlphaComponent(0.8).cgColor
        miniBubbleBtn.setImage(UIImage(systemName: "translate"), for: .normal)
        miniBubbleBtn.tintColor = .systemCyan
        miniBubbleBtn.alpha = 0.85
        miniBubbleBtn.addTarget(self, action: #selector(didTapExpandMini), for: .touchUpInside)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleMiniPan(_:)))
        miniBubbleBtn.addGestureRecognizer(pan)
        view.addSubview(miniBubbleBtn)
    }

    func setHUDHiddenForRegionPick(_ hidden: Bool) {
        hudContainer.isHidden = hidden || isHUDMinimized
        miniBubbleBtn.isHidden = hidden || !isHUDMinimized
        overlayLayerView.isHidden = hidden
        subtitleDock.isHidden = hidden || options.layoutMode != .subtitleDock || currentItems.isEmpty
    }

    func updateState(isPaused: Bool, isTranslating: Bool, options: RealtimeTranslateOptions, glossary: String) {
        self.isPaused = isPaused
        self.isTranslating = isTranslating
        self.options = options
        self.glossary = glossary

        if isPaused {
            statusDot.backgroundColor = .systemGray
            playPauseBtn.setImage(UIImage(systemName: "play.fill"), for: .normal)
            playPauseBtn.tintColor = .systemCyan
        } else if isTranslating {
            statusDot.backgroundColor = .systemYellow
            playPauseBtn.setImage(UIImage(systemName: "pause.fill"), for: .normal)
            playPauseBtn.tintColor = .systemGreen
        } else {
            statusDot.backgroundColor = .systemGreen
            playPauseBtn.setImage(UIImage(systemName: "pause.fill"), for: .normal)
            playPauseBtn.tintColor = .systemGreen
        }

        regionBtn.tintColor = options.watchRegionNormalized != nil ? .systemCyan : .white
        passBtn.setImage(
            UIImage(systemName: options.passThroughTouches ? "hand.raised.slash.fill" : "hand.tap.fill"),
            for: .normal
        )
        passBtn.tintColor = options.passThroughTouches ? .systemCyan : .systemYellow
        overlayLayerView.isPassThrough = options.passThroughTouches
        updateRegionGuide()
    }

    func showErrorBanner(_ message: String) {
        statusToastLabel.text = "  \(message)  "
        statusToastLabel.isHidden = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            self?.statusToastLabel.isHidden = true
        }
    }

    func render(items: [LiveTranslatedItem], options: RealtimeTranslateOptions) {
        self.options = options
        self.currentItems = items

        labelViews.forEach { $0.removeFromSuperview() }
        labelViews.removeAll()

        if options.layoutMode == .subtitleDock {
            overlayLayerView.isHidden = options.watchRegionNormalized == nil
            if items.isEmpty {
                subtitleDock.isHidden = true
                return
            }
            subtitleDock.isHidden = false
            subtitleDock.isUserInteractionEnabled = !options.passThroughTouches
            let joined = items.map(\.translatedText).joined(separator: "\n")
            if options.bgStyle == .transparentOutline {
                subtitleDock.effect = nil
                subtitleDock.backgroundColor = .clear
                subtitleDock.layer.borderWidth = 0
                subtitleLabel.attributedText = Self.outlinedAttributedText(joined, fontSize: CGFloat(15.5 * options.fontScale), textColor: .white)
            } else {
                subtitleDock.effect = options.bgStyle == .darkGlass ? UIBlurEffect(style: .systemChromeMaterialDark) : nil
                subtitleDock.backgroundColor = UIColor.black.withAlphaComponent(CGFloat(max(0.18, min(0.85, options.overlayAlpha))))
                subtitleDock.layer.borderWidth = 0.6
                subtitleLabel.attributedText = nil
                subtitleLabel.font = .systemFont(ofSize: CGFloat(15.0 * options.fontScale), weight: .semibold)
                subtitleLabel.textColor = .white
                subtitleLabel.text = joined
            }
            return
        }

        subtitleDock.isHidden = true
        overlayLayerView.isHidden = false
        overlayLayerView.isPassThrough = options.passThroughTouches

        for (idx, item) in items.enumerated() {
            let pill = LiveTranslatedPillView(item: item, style: options.bgStyle, isPassThrough: options.passThroughTouches)
            pill.tag = idx
            pill.onTap = { [weak self] tappedIdx in
                guard let self, self.currentItems.indices.contains(tappedIdx) else { return }
                self.showItemQuickMenu(item: self.currentItems[tappedIdx], sourceView: pill)
            }
            overlayLayerView.addSubview(pill)
            labelViews.append(pill)
        }
    }

    private func showItemQuickMenu(item: LiveTranslatedItem, sourceView: UIView) {
        let sheet = UIAlertController(title: item.originalText, message: item.translatedText, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Copy Translation", style: .default) { _ in
            UIPasteboard.general.string = item.translatedText
        })
        sheet.addAction(UIAlertAction(title: "Copy Original", style: .default) { _ in
            UIPasteboard.general.string = item.originalText
        })
        sheet.addAction(UIAlertAction(title: "Explain / Ask OmniAI", style: .default) { [weak self] _ in
            self?.onInspectItem?(item)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = sourceView
            pop.sourceRect = sourceView.bounds
        }
        present(sheet, animated: true)
    }

    private func updateRegionGuide() {
        guard let rect = options.watchRegion(in: overlayLayerView.bounds) else {
            regionGuideLayer.path = nil
            return
        }
        regionGuideLayer.path = UIBezierPath(roundedRect: rect, cornerRadius: 8).cgPath
    }

    private func clampHUDInsideBounds() {
        let minX = view.safeAreaInsets.left + hudContainer.bounds.width * 0.5 + 8
        let maxX = max(minX, view.bounds.width - view.safeAreaInsets.right - hudContainer.bounds.width * 0.5 - 8)
        let minY = view.safeAreaInsets.top + 22
        let maxY = max(minY, view.bounds.height - view.safeAreaInsets.bottom - 22)
        hudContainer.center = CGPoint(
            x: max(minX, min(maxX, hudContainer.center.x)),
            y: max(minY, min(maxY, hudContainer.center.y))
        )

        let mMinX = view.safeAreaInsets.left + 22
        let mMaxX = max(mMinX, view.bounds.width - view.safeAreaInsets.right - 22)
        miniBubbleBtn.center = CGPoint(
            x: max(mMinX, min(mMaxX, miniBubbleBtn.center.x)),
            y: max(minY, min(maxY, miniBubbleBtn.center.y))
        )
    }

    // MARK: - HUD Actions

    @objc private func didTapPlayPause() { onTogglePause?() }
    @objc private func didTapOnce() { onTranslateOnce?() }
    @objc private func didTapRegion() { onPickRegion?() }

    @objc private func didTapPassThrough() {
        options.passThroughTouches.toggle()
        onUpdateOptions?(options, nil)
        updateState(isPaused: isPaused, isTranslating: isTranslating, options: options, glossary: glossary)
        showErrorBanner(options.passThroughTouches ? "Touch Pass-Through ON (Play Game)" : "Tap Cards Mode ON (Copy / Ask)")
    }

    @objc private func didTapMinimize() {
        isHUDMinimized = true
        hudContainer.isHidden = true
        miniBubbleBtn.isHidden = false
    }

    @objc private func didTapExpandMini() {
        isHUDMinimized = false
        miniBubbleBtn.isHidden = true
        hudContainer.isHidden = false
    }

    @objc private func didTapClose() { onStop?() }

    @objc private func didTapSettings() {
        let sheet = RealtimeGameSettingsController(options: options, glossary: glossary) { [weak self] updated, newGlossary in
            guard let self else { return }
            self.options = updated
            self.glossary = newGlossary
            self.onUpdateOptions?(updated, newGlossary)
            self.updateState(isPaused: self.isPaused, isTranslating: self.isTranslating, options: updated, glossary: newGlossary)
        }
        sheet.onClearCache = {
            RealtimeScreenTranslator.shared.resetCacheAndRescan()
        }
        sheet.modalPresentationStyle = .pageSheet
        present(sheet, animated: true)
    }

    @objc private func handleHUDPan(_ gesture: UIPanGestureRecognizer) {
        let d = gesture.translation(in: view)
        hudContainer.center = CGPoint(x: hudContainer.center.x + d.x, y: hudContainer.center.y + d.y)
        gesture.setTranslation(.zero, in: view)
        if gesture.state == .ended || gesture.state == .cancelled {
            clampHUDInsideBounds()
        }
    }

    @objc private func handleMiniPan(_ gesture: UIPanGestureRecognizer) {
        let d = gesture.translation(in: view)
        miniBubbleBtn.center = CGPoint(x: miniBubbleBtn.center.x + d.x, y: miniBubbleBtn.center.y + d.y)
        gesture.setTranslation(.zero, in: view)
        if gesture.state == .ended || gesture.state == .cancelled {
            let snapLeft = miniBubbleBtn.center.x < view.bounds.midX
            let targetX = snapLeft ? (view.safeAreaInsets.left + 22) : (view.bounds.width - view.safeAreaInsets.right - 22)
            UIView.animate(withDuration: 0.22) {
                self.miniBubbleBtn.center.x = targetX
            }
            clampHUDInsideBounds()
        }
    }

    @objc private func handleSubtitlePan(_ gesture: UIPanGestureRecognizer) {
        let d = gesture.translation(in: view)
        subtitleDock.center = CGPoint(x: subtitleDock.center.x + d.x, y: subtitleDock.center.y + d.y)
        gesture.setTranslation(.zero, in: view)
    }

    static func outlinedAttributedText(_ text: String, fontSize: CGFloat, textColor: UIColor) -> NSAttributedString {
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.95)
        shadow.shadowBlurRadius = 2.6
        shadow.shadowOffset = CGSize(width: 0, height: 1)

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineSpacing = 1.0

        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: textColor,
            .strokeColor: UIColor.black.withAlphaComponent(0.94),
            .strokeWidth: -3.4,
            .shadow: shadow,
            .paragraphStyle: paragraph,
        ]
        return NSAttributedString(string: text, attributes: attrs)
    }
}

private final class PassthroughOverlayContainerView: UIView {
    var isPassThrough: Bool = true

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if isPassThrough {
            return nil
        }
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

private final class LiveTranslatedPillView: UIView {
    private let label = UILabel()
    var onTap: ((Int) -> Void)?

    init(item: LiveTranslatedItem, style: RealtimeOverlayBgStyle, isPassThrough: Bool) {
        super.init(frame: item.displayRect)
        isUserInteractionEnabled = !isPassThrough

        layer.cornerRadius = 5
        clipsToBounds = (style != .transparentOutline)

        label.numberOfLines = 0
        label.frame = bounds.insetBy(dx: 4, dy: 1.5)
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        switch style {
        case .transparentOutline:
            backgroundColor = .clear
            label.attributedText = RealtimeGameOverlayViewController.outlinedAttributedText(
                item.translatedText,
                fontSize: item.fontSize,
                textColor: .white
            )
        case .darkGlass, .adaptive:
            backgroundColor = item.bgColor
            label.font = .systemFont(ofSize: item.fontSize, weight: .semibold)
            label.textColor = item.fgColor
            label.text = item.translatedText
        }

        addSubview(label)

        if !isPassThrough {
            layer.borderWidth = 0.7
            layer.borderColor = UIColor.systemCyan.withAlphaComponent(0.45).cgColor
            let tap = UITapGestureRecognizer(target: self, action: #selector(didTapSelf))
            addGestureRecognizer(tap)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func didTapSelf() {
        onTap?(tag)
    }
}

// MARK: - Watch Region Selector

private final class RealtimeRegionSelectViewController: UIViewController {
    private let onFinish: (CGRect?) -> Void
    var ownedWindow: UIWindow?

    private let dimLayer = CAShapeLayer()
    private let borderView = UIView()
    private let hintPill = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let hintLabel = UILabel()
    private let cancelBtn = UIButton(type: .system)

    private var dragStart: CGPoint = .zero
    private var selectedRect: CGRect = .zero

    init(onFinish: @escaping (CGRect?) -> Void) {
        self.onFinish = onFinish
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
        borderView.layer.borderWidth = 2
        borderView.layer.borderColor = UIColor.systemCyan.cgColor
        borderView.layer.cornerRadius = 8
        view.addSubview(borderView)

        hintPill.layer.cornerRadius = 16
        hintPill.clipsToBounds = true
        hintPill.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hintPill)

        hintLabel.text = "Drag over game dialogue / subtitle region"
        hintLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        hintLabel.textColor = .white

        cancelBtn.setTitle("Cancel", for: .normal)
        cancelBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
        cancelBtn.tintColor = .systemOrange
        cancelBtn.addTarget(self, action: #selector(didTapCancel), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [hintLabel, cancelBtn])
        stack.axis = .horizontal
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        hintPill.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            hintPill.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            hintPill.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.topAnchor.constraint(equalTo: hintPill.contentView.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: hintPill.contentView.bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: hintPill.contentView.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: hintPill.contentView.trailingAnchor, constant: -14),
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        view.addGestureRecognizer(pan)
        updateMask()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        dimLayer.frame = view.bounds
        updateMask()
    }

    private func updateMask() {
        let path = UIBezierPath(rect: view.bounds)
        if selectedRect.width > 12, selectedRect.height > 12 {
            path.append(UIBezierPath(roundedRect: selectedRect, cornerRadius: 8))
            borderView.isHidden = false
            borderView.frame = selectedRect
        } else {
            borderView.isHidden = true
        }
        dimLayer.path = path.cgPath
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let pt = gesture.location(in: view)
        switch gesture.state {
        case .began:
            dragStart = pt
            selectedRect = CGRect(origin: pt, size: .zero)
            updateMask()
        case .changed:
            selectedRect = CGRect(
                x: min(dragStart.x, pt.x),
                y: min(dragStart.y, pt.y),
                width: abs(pt.x - dragStart.x),
                height: abs(pt.y - dragStart.y)
            )
            updateMask()
        case .ended, .cancelled:
            if selectedRect.width >= 32, selectedRect.height >= 24, view.bounds.width > 0, view.bounds.height > 0 {
                let norm = CGRect(
                    x: selectedRect.minX / view.bounds.width,
                    y: selectedRect.minY / view.bounds.height,
                    width: selectedRect.width / view.bounds.width,
                    height: selectedRect.height / view.bounds.height
                )
                finish(with: norm)
            } else {
                selectedRect = .zero
                updateMask()
            }
        default:
            break
        }
    }

    @objc private func didTapCancel() {
        finish(with: nil)
    }

    private func finish(with norm: CGRect?) {
        ownedWindow?.isHidden = true
        ownedWindow?.rootViewController = nil
        ownedWindow = nil
        onFinish(norm)
    }
}

// MARK: - Quick Game Settings Sheet

private final class RealtimeGameSettingsController: UIViewController {
    private var options: RealtimeTranslateOptions
    private var glossary: String
    private let onApply: (RealtimeTranslateOptions, String) -> Void

    private let languages = ["Vietnamese", "English", "Chinese", "Japanese", "Korean", "Thai", "French", "Spanish"]
    private let langControl = UISegmentedControl()
    private let styleControl = UISegmentedControl(items: ["Transparent", "Dark HUD", "Adaptive"])
    private let layoutControl = UISegmentedControl(items: ["Tight Fit", "Subtitle Box"])
    private let speedControl = UISegmentedControl(items: ["Fast 0.65s", "Balanced 1.1s", "Eco 2.0s"])
    private let alphaSlider = UISlider()
    private let fontSlider = UISlider()
    private let ignoreNumbersSwitch = UISwitch()
    private let passThroughSwitch = UISwitch()
    private let glossaryField = UITextView()
    private var didTapResetRegion = false
    private var didTapClearCache = false

    var onClearCache: (() -> Void)?

    init(options: RealtimeTranslateOptions, glossary: String, onApply: @escaping (RealtimeTranslateOptions, String) -> Void) {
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
        view.backgroundColor = UIColor(white: 0.11, alpha: 1)

        let titleLbl = UILabel()
        titleLbl.text = "Realtime Game Translate"
        titleLbl.font = .systemFont(ofSize: 17, weight: .bold)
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

        styleControl.selectedSegmentIndex = RealtimeOverlayBgStyle.allCases.firstIndex(of: options.bgStyle) ?? 0
        layoutControl.selectedSegmentIndex = RealtimeLayoutMode.allCases.firstIndex(of: options.layoutMode) ?? 0
        if options.intervalSeconds < 0.85 {
            speedControl.selectedSegmentIndex = 0
        } else if options.intervalSeconds > 1.5 {
            speedControl.selectedSegmentIndex = 2
        } else {
            speedControl.selectedSegmentIndex = 1
        }

        alphaSlider.minimumValue = 0.0
        alphaSlider.maximumValue = 0.85
        alphaSlider.value = Float(options.overlayAlpha)

        fontSlider.minimumValue = 0.8
        fontSlider.maximumValue = 1.4
        fontSlider.value = Float(options.fontScale)

        ignoreNumbersSwitch.isOn = options.ignorePureNumbers
        passThroughSwitch.isOn = options.passThroughTouches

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
            sectionLabel("Overlay Background"), styleControl,
            sectionLabel("Background Opacity (for Dark HUD / Adaptive)"), alphaSlider,
            sectionLabel("Layout Mode"), layoutControl,
            sectionLabel("Text Size Scale"), fontSlider,
            sectionLabel("Scan Speed"), speedControl,
            switchRow("Ignore Pure Numbers / FPS / HP Counters", toggle: ignoreNumbersSwitch),
            switchRow("Pass-Through Touches to Game", toggle: passThroughSwitch),
            sectionLabel("Game Context / Glossary (saved per game)"), glossaryField,
            resetRegionBtn,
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
        didTapResetRegion = true
        options.watchRegionNormalized = nil
        sender.setTitle("Watch Region Reset ✓", for: .normal)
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
        options.bgStyle = RealtimeOverlayBgStyle.allCases[max(0, min(2, styleControl.selectedSegmentIndex))]
        options.layoutMode = RealtimeLayoutMode.allCases[max(0, min(1, layoutControl.selectedSegmentIndex))]
        switch speedControl.selectedSegmentIndex {
        case 0: options.intervalSeconds = 0.65
        case 2: options.intervalSeconds = 2.0
        default: options.intervalSeconds = 1.1
        }
        options.overlayAlpha = Double(alphaSlider.value)
        options.fontScale = Double(fontSlider.value)
        options.ignorePureNumbers = ignoreNumbersSwitch.isOn
        options.passThroughTouches = passThroughSwitch.isOn

        let trimmedGlossary = (glossaryField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let shouldClear = didTapClearCache
        dismiss(animated: true) {
            self.onApply(self.options, trimmedGlossary)
            if shouldClear {
                self.onClearCache?()
            }
        }
    }
}
