//
//  ScreenTextScanner.swift
//  WritingTools
//

import CoreImage
import UIKit
import Vision
import WebKit

struct DetectedScreenTextBlock: Identifiable {
    enum SourceKind {
        case uiKit
        case webKit
        case accessibility
        case ocr
    }

    let id = UUID()
    let text: String
    let rectInWindow: CGRect
    weak var sourceView: UIView?
    let sourceKind: SourceKind
    let confidence: Float
    let lineCount: Int

    init(
        text: String,
        rectInWindow: CGRect,
        sourceView: UIView? = nil,
        sourceKind: SourceKind,
        confidence: Float = 1.0,
        lineCount: Int = 1
    ) {
        self.text = text
        self.rectInWindow = rectInWindow
        self.sourceView = sourceView
        self.sourceKind = sourceKind
        self.confidence = confidence
        self.lineCount = max(1, lineCount)
    }

    var averageLineHeight: CGFloat {
        rectInWindow.height / CGFloat(max(1, lineCount))
    }

    func heightPercent(in windowBounds: CGRect) -> Double {
        guard windowBounds.height > 1 else { return 0 }
        return Double(averageLineHeight / windowBounds.height) * 100.0
    }

    var estimatedPointSize: CGFloat {
        max(6, averageLineHeight * 0.78)
    }
}

enum ScreenTextScanner {
    private static let floatingBubbleTags: Set<Int> = [0x4F544255, 0x574E4255]
    private static let sharedRGBSpace = CGColorSpaceCreateDeviceRGB()
    private static let sharedGraySpace = CGColorSpaceCreateDeviceGray()
    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false, .priorityRequestLow: true])
    private static let ocrWorkQueue = DispatchQueue(label: "wiki.qaq.omnitranslate.ocr", qos: .utility)
    private static let supportedAccurateVisionLanguages: Set<String> = {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        if #available(iOS 16.0, *) {
            req.revision = VNRecognizeTextRequestRevision3
        }
        return Set((try? req.supportedRecognitionLanguages()) ?? [])
    }()
    private static let supportedFastVisionLanguages: Set<String> = {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .fast
        if #available(iOS 16.0, *) {
            req.revision = VNRecognizeTextRequestRevision3
        }
        return Set((try? req.supportedRecognitionLanguages()) ?? [])
    }()
    private static let listItemRegex = try? NSRegularExpression(pattern: #"^\d+[\.\)\:]\s*"#, options: [])

    private struct SliceLumaMap {
        let width: Int
        let height: Int
        let pixels: [UInt8]

        init?(cgImage: CGImage) {
            let maxW = 140
            let maxH = 240
            let scale = min(1.0, min(Double(maxW) / Double(max(1, cgImage.width)), Double(maxH) / Double(max(1, cgImage.height))))
            let w = max(8, Int(round(Double(cgImage.width) * scale)))
            let h = max(8, Int(round(Double(cgImage.height) * scale)))
            var buf = [UInt8](repeating: 0, count: w * h)
            guard let ctx = CGContext(
                data: &buf,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w,
                space: ScreenTextScanner.sharedGraySpace,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return nil }
            ctx.interpolationQuality = .low
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            self.width = w
            self.height = h
            self.pixels = buf
        }
    }

    private enum FastCaptureMethod: Int {
        case drawHierarchy = 0
        case snapshotView = 1
        case layerRender = 2
    }
    private static var fastMethodByWindow: [ObjectIdentifier: FastCaptureMethod] = [:]

    static func captureSnapshot(of window: UIWindow, afterScreenUpdates: Bool = true) -> UIImage? {
        guard window.bounds.width >= 2, window.bounds.height >= 2 else { return nil }
        var temporarilyHidden: [UIView] = []
        for sub in window.subviews where floatingBubbleTags.contains(sub.tag) && !sub.isHidden {
            sub.isHidden = true
            temporarilyHidden.append(sub)
        }
        defer {
            temporarilyHidden.forEach { $0.isHidden = false }
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = afterScreenUpdates ? min(window.screen.scale, 2.0) : 1.0
        format.opaque = !afterScreenUpdates

        let primary = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: afterScreenUpdates)
        }
        if imageHasVisibleContent(primary) {
            fastMethodByWindow[ObjectIdentifier(window)] = .drawHierarchy
            return primary
        }

        // Fallback 1: snapshotView captures GPU/Metal composited surfaces (Unity/Unreal/Metal games)
        if let snapView = window.snapshotView(afterScreenUpdates: false) {
            snapView.frame = window.bounds
            let snapImg = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                snapView.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            if imageHasVisibleContent(snapImg) {
                fastMethodByWindow[ObjectIdentifier(window)] = .snapshotView
                return snapImg
            }
        }

        // Fallback 2: UIScreen snapshotView
        let screenSnap = window.screen.snapshotView(afterScreenUpdates: false)
        screenSnap.frame = window.bounds
        let screenImg = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            screenSnap.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        if imageHasVisibleContent(screenImg) {
            return screenImg
        }

        let fallback = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { ctx in
            window.layer.render(in: ctx.cgContext)
        }
        if imageHasVisibleContent(fallback) {
            fastMethodByWindow[ObjectIdentifier(window)] = .layerRender
            return fallback
        }
        return primary
    }

    /// Ultra-lightweight snapshot for realtime polling & motion watchdog (avoids Retina 2x/3x framebuffer stalls)
    static func captureFastSnapshot(of window: UIWindow, scale: CGFloat = 1.0, avoidMainThreadStall: Bool = false) -> UIImage? {
        guard window.bounds.width >= 2, window.bounds.height >= 2 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(0.5, min(1.5, scale))
        format.opaque = true

        let winKey = ObjectIdentifier(window)
        let preferred = fastMethodByWindow[winKey] ?? .drawHierarchy
        let skipContentProbe = (avoidMainThreadStall && fastMethodByWindow[winKey] != nil)

        func tryDrawHierarchy() -> UIImage? {
            let img = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            }
            if skipContentProbe { return img.cgImage != nil ? img : nil }
            return imageHasVisibleContent(img) ? img : nil
        }

        func trySnapshotView() -> UIImage? {
            guard let snapView = window.snapshotView(afterScreenUpdates: false) else { return nil }
            snapView.frame = window.bounds
            let snapImg = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                snapView.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            }
            if skipContentProbe, snapImg.cgImage != nil { return snapImg }
            if imageHasVisibleContent(snapImg) { return snapImg }
            guard !avoidMainThreadStall else { return nil }
            let syncImg = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                snapView.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            return imageHasVisibleContent(syncImg) ? syncImg : nil
        }

        func tryLayerRender() -> UIImage? {
            let img = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { ctx in
                window.layer.render(in: ctx.cgContext)
            }
            if skipContentProbe, img.cgImage != nil { return img }
            return imageHasVisibleContent(img) ? img : nil
        }

        switch preferred {
        case .drawHierarchy:
            if let img = tryDrawHierarchy() { return img }
            if let img = trySnapshotView() { fastMethodByWindow[winKey] = .snapshotView; return img }
            if let img = tryLayerRender() { fastMethodByWindow[winKey] = .layerRender; return img }
        case .snapshotView:
            if let img = trySnapshotView() { return img }
            if let img = tryDrawHierarchy() { fastMethodByWindow[winKey] = .drawHierarchy; return img }
            if let img = tryLayerRender() { fastMethodByWindow[winKey] = .layerRender; return img }
        case .layerRender:
            if let img = tryLayerRender() { return img }
            if let img = tryDrawHierarchy() { fastMethodByWindow[winKey] = .drawHierarchy; return img }
            if let img = trySnapshotView() { fastMethodByWindow[winKey] = .snapshotView; return img }
        }
        return nil
    }

    private static func imageHasVisibleContent(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage, cg.width >= 8, cg.height >= 8 else { return false }
        let sampleSize = 4
        var pixels = [UInt8](repeating: 0, count: sampleSize * sampleSize * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: sampleSize,
            height: sampleSize,
            bitsPerComponent: 8,
            bytesPerRow: sampleSize * 4,
            space: sharedRGBSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return true }
        ctx.interpolationQuality = .none
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))
        for idx in stride(from: 0, to: pixels.count, by: 4) {
            let sum = Int(pixels[idx]) + Int(pixels[idx + 1]) + Int(pixels[idx + 2])
            if sum > 18 { return true }
        }
        return false
    }

    static func recognizePlainText(
        in image: UIImage,
        preferredLanguages: [String],
        completion: @escaping (String) -> Void
    ) {
        let bounds = CGRect(origin: .zero, size: image.size)
        recognizeText(
            in: image,
            windowBounds: bounds,
            regionInWindow: nil,
            preferredLanguages: preferredLanguages
        ) { blocks in
            let text = blocks.map(\.text).joined(separator: "\n\n")
            completion(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    static func scanVisibleText(in window: UIWindow, completion: @escaping ([DetectedScreenTextBlock]) -> Void) {
        var collected: [DetectedScreenTextBlock] = []
        var webViews: [WKWebView] = []

        traverse(view: window, in: window, blocks: &collected, webViews: &webViews)

        guard !webViews.isEmpty else {
            completion(deduplicateAndSort(collected))
            return
        }

        let group = DispatchGroup()
        var webBlocks: [DetectedScreenTextBlock] = []
        let lock = NSLock()

        for webView in webViews.prefix(4) {
            group.enter()
            scanWebView(webView, in: window) { blocks in
                lock.lock()
                webBlocks.append(contentsOf: blocks)
                lock.unlock()
                group.leave()
            }
        }

        var finished = false
        let timeoutWork = DispatchWorkItem {
            guard !finished else { return }
            finished = true
            lock.lock()
            let merged = collected + webBlocks
            lock.unlock()
            completion(deduplicateAndSort(merged))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: timeoutWork)

        group.notify(queue: .main) {
            guard !finished else { return }
            finished = true
            timeoutWork.cancel()
            lock.lock()
            let merged = collected + webBlocks
            lock.unlock()
            completion(deduplicateAndSort(merged))
        }
    }

    static func recognizeText(
        in image: UIImage,
        windowBounds: CGRect,
        regionInWindow: CGRect?,
        preferredLanguages: [String],
        tightParagraphMerge: Bool = false,
        ocrEngine: OmniTranslateOCREngine? = nil,
        sourceWindow: UIWindow? = nil,
        completion: @escaping ([DetectedScreenTextBlock]) -> Void
    ) {
        let regions = regionInWindow.map { [$0] } ?? []
        recognizeText(
            in: image,
            windowBounds: windowBounds,
            regionsInWindow: regions,
            preferredLanguages: preferredLanguages,
            tightParagraphMerge: tightParagraphMerge,
            ocrEngine: ocrEngine,
            sourceWindow: sourceWindow,
            completion: completion
        )
    }

    static func recognizeText(
        in image: UIImage,
        windowBounds: CGRect,
        regionsInWindow: [CGRect],
        preferredLanguages: [String],
        tightParagraphMerge: Bool = false,
        ocrEngine: OmniTranslateOCREngine? = nil,
        sourceWindow: UIWindow? = nil,
        completion: @escaping ([DetectedScreenTextBlock]) -> Void
    ) {
        guard let cgImage = image.cgImage else {
            DispatchQueue.main.async { completion([]) }
            return
        }

        let effectiveSettings = OmniTranslateConfig.shared.effectiveSettings()
        let rawSelected = ocrEngine ?? effectiveSettings.ocrEngine
        let selectedEngine: OmniTranslateOCREngine = rawSelected.isSupportedOnCurrentIOS ? rawSelected : .appleAccurate
        let useAutoDetect = effectiveSettings.ocrAutoDetectLanguage && OmniTranslateSystemCapabilities.isIOS16OrLater
        let minVisionHeight = Float(max(0.008, min(0.06, effectiveSettings.minTextHeightPercent / 100.0)))

        let validRegions = regionsInWindow
            .map { $0.standardized.intersection(windowBounds) }
            .filter { !$0.isEmpty && $0.width >= 12 && $0.height >= 12 }

        let targetSlices: [(targetWindowRect: CGRect, cropCGImage: CGImage)]
        if validRegions.isEmpty {
            targetSlices = [(windowBounds, cgImage)]
        } else {
            let scaleX = CGFloat(cgImage.width) / max(1, windowBounds.width)
            let scaleY = CGFloat(cgImage.height) / max(1, windowBounds.height)
            var slices: [(CGRect, CGImage)] = []
            for clamped in validRegions {
                let pixelRect = CGRect(
                    x: clamped.minX * scaleX,
                    y: clamped.minY * scaleY,
                    width: clamped.width * scaleX,
                    height: clamped.height * scaleY
                ).integral
                if let cropped = cgImage.cropping(to: pixelRect) {
                    slices.append((clamped, cropped))
                }
            }
            targetSlices = slices.isEmpty ? [(windowBounds, cgImage)] : slices
        }

        // Cloud OCR Engines (Google Vision, Azure Read, OCR.space, Baidu, Youdao) with automatic on-device fallback
        if selectedEngine.isCloudEngine {
            let group = DispatchGroup()
            let lock = NSLock()
            var allGrouped: [DetectedScreenTextBlock] = []

            for slice in targetSlices {
                group.enter()
                OmniTranslateClient.performCloudOCR(
                    cgImage: slice.cropCGImage,
                    sliceWindowRect: slice.targetWindowRect,
                    engine: selectedEngine,
                    preferredLanguages: preferredLanguages,
                    settings: effectiveSettings
                ) { res in
                    let rawLines: [DetectedScreenTextBlock]
                    switch res {
                    case let .success(cloudLines):
                        rawLines = cloudLines.map {
                            DetectedScreenTextBlock(
                                text: $0.text,
                                rectInWindow: $0.rectInWindow,
                                sourceView: nil,
                                sourceKind: .ocr,
                                confidence: $0.confidence,
                                lineCount: 1
                            )
                        }
                    case .failure:
                        // Seamless fallback to Apple Vision Accurate if Cloud OCR fails or lacks key
                        rawLines = runRawAppleVisionOCR(
                            cgImage: slice.cropCGImage,
                            sliceWindowRect: slice.targetWindowRect,
                            preferredLanguages: preferredLanguages,
                            fast: false,
                            autoDetectLanguage: useAutoDetect,
                            minTextHeight: minVisionHeight
                        )
                    }
                    let lumaMap = SliceLumaMap(cgImage: slice.cropCGImage)
                    let grouped = mergeAdjacentOCRBlocks(
                        rawLines,
                        lumaMap: lumaMap,
                        sliceWindowRect: slice.targetWindowRect,
                        tight: tightParagraphMerge
                    )
                    lock.lock()
                    allGrouped.append(contentsOf: grouped)
                    lock.unlock()
                    group.leave()
                }
            }

            group.notify(queue: .main) {
                completion(deduplicateAndSort(allGrouped))
            }
            return
        }

        // Hybrid Native UI + Apple Vision OCR
        if selectedEngine == .appleNativePlusOCR, let win = sourceWindow {
            scanVisibleText(in: win) { nativeBlocks in
                let filteredNative: [DetectedScreenTextBlock]
                if validRegions.isEmpty {
                    filteredNative = nativeBlocks
                } else {
                    filteredNative = nativeBlocks.filter { blk in
                        validRegions.contains { $0.intersects(blk.rectInWindow) }
                    }
                }
                ocrWorkQueue.async {
                    var ocrGrouped: [DetectedScreenTextBlock] = []
                    for slice in targetSlices {
                        let raw = runRawAppleVisionOCR(
                            cgImage: slice.cropCGImage,
                            sliceWindowRect: slice.targetWindowRect,
                            preferredLanguages: preferredLanguages,
                            fast: false,
                            autoDetectLanguage: useAutoDetect,
                            minTextHeight: minVisionHeight
                        )
                        let lumaMap = SliceLumaMap(cgImage: slice.cropCGImage)
                        ocrGrouped.append(contentsOf: mergeAdjacentOCRBlocks(
                            raw,
                            lumaMap: lumaMap,
                            sliceWindowRect: slice.targetWindowRect,
                            tight: tightParagraphMerge
                        ))
                    }
                    // Keep native UIKit/WebKit blocks first (exact strings), supplement with OCR blocks in uncovered areas
                    let extraOCR = ocrGrouped.filter { ocrBlk in
                        !filteredNative.contains { nat in
                            let inter = nat.rectInWindow.intersection(ocrBlk.rectInWindow)
                            let area = max(1, ocrBlk.rectInWindow.width * ocrBlk.rectInWindow.height)
                            return (inter.width * inter.height) / area > 0.45
                        }
                    }
                    let combined = deduplicateAndSort(filteredNative + extraOCR)
                    DispatchQueue.main.async {
                        completion(combined)
                    }
                }
            }
            return
        }

        // On-Device Apple Vision Engines (Accurate, Fast, Game/Manga CoreImage Enhancer)
        ocrWorkQueue.async {
            var allGrouped: [DetectedScreenTextBlock] = []
            for slice in targetSlices {
                let lumaMap = SliceLumaMap(cgImage: slice.cropCGImage)
                switch selectedEngine {
                case .appleFast:
                    let raw = runRawAppleVisionOCR(
                        cgImage: slice.cropCGImage,
                        sliceWindowRect: slice.targetWindowRect,
                        preferredLanguages: preferredLanguages,
                        fast: true,
                        autoDetectLanguage: false,
                        minTextHeight: minVisionHeight
                    )
                    allGrouped.append(contentsOf: mergeAdjacentOCRBlocks(
                        raw,
                        lumaMap: lumaMap,
                        sliceWindowRect: slice.targetWindowRect,
                        tight: tightParagraphMerge
                    ))

                case .appleVisionRev3Auto:
                    let raw = runRawAppleVisionOCR(
                        cgImage: slice.cropCGImage,
                        sliceWindowRect: slice.targetWindowRect,
                        preferredLanguages: preferredLanguages,
                        fast: false,
                        autoDetectLanguage: true,
                        minTextHeight: minVisionHeight
                    )
                    allGrouped.append(contentsOf: mergeAdjacentOCRBlocks(
                        raw,
                        lumaMap: lumaMap,
                        sliceWindowRect: slice.targetWindowRect,
                        tight: tightParagraphMerge
                    ))

                case .appleGameEnhanced:
                    // Pass 1: Enhanced contrast + moderate upscale + unsharp mask
                    let enhancedCG = enhanceGameImageForOCR(slice.cropCGImage, invert: false) ?? slice.cropCGImage
                    var raw = runRawAppleVisionOCR(
                        cgImage: enhancedCG,
                        sliceWindowRect: slice.targetWindowRect,
                        preferredLanguages: preferredLanguages,
                        fast: false,
                        autoDetectLanguage: useAutoDetect,
                        minTextHeight: minVisionHeight
                    )
                    // Pass 2: Only run inverted contrast pass if Pass 1 found nothing on a dark scene
                    if raw.isEmpty && isMostlyDarkSlice(lumaMap) {
                        if let invertedCG = enhanceGameImageForOCR(slice.cropCGImage, invert: true) {
                            let invRaw = runRawAppleVisionOCR(
                                cgImage: invertedCG,
                                sliceWindowRect: slice.targetWindowRect,
                                preferredLanguages: preferredLanguages,
                                fast: false,
                                autoDetectLanguage: useAutoDetect,
                                minTextHeight: minVisionHeight
                            )
                            raw = invRaw
                        }
                    }
                    allGrouped.append(contentsOf: mergeAdjacentOCRBlocks(
                        raw,
                        lumaMap: lumaMap,
                        sliceWindowRect: slice.targetWindowRect,
                        tight: tightParagraphMerge
                    ))

                default:
                    let raw = runRawAppleVisionOCR(
                        cgImage: slice.cropCGImage,
                        sliceWindowRect: slice.targetWindowRect,
                        preferredLanguages: preferredLanguages,
                        fast: false,
                        autoDetectLanguage: useAutoDetect,
                        minTextHeight: minVisionHeight
                    )
                    allGrouped.append(contentsOf: mergeAdjacentOCRBlocks(
                        raw,
                        lumaMap: lumaMap,
                        sliceWindowRect: slice.targetWindowRect,
                        tight: tightParagraphMerge
                    ))
                }
            }

            let deduped = deduplicateAndSort(allGrouped)
            DispatchQueue.main.async {
                completion(deduped)
            }
        }
    }

    private static func runRawAppleVisionOCR(
        cgImage: CGImage,
        sliceWindowRect: CGRect,
        preferredLanguages: [String],
        fast: Bool,
        autoDetectLanguage: Bool = false,
        minTextHeight: Float = 0.01
    ) -> [DetectedScreenTextBlock] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = fast ? .fast : .accurate
        request.usesLanguageCorrection = !fast
        request.minimumTextHeight = minTextHeight

        if #available(iOS 16.0, *) {
            request.revision = VNRecognizeTextRequestRevision3
            if autoDetectLanguage && !fast {
                request.automaticallyDetectsLanguage = true
            }
        }

        let supported = fast ? supportedFastVisionLanguages : supportedAccurateVisionLanguages
        if !autoDetectLanguage && !supported.isEmpty {
            let filtered = preferredLanguages.filter { supported.contains($0) }
            if !filtered.isEmpty {
                request.recognitionLanguages = filtered
            }
        }

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
            let observations = request.results ?? []
            return observations.compactMap { obs in
                guard let top = obs.topCandidates(1).first else { return nil }
                let text = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return nil }
                let bb = obs.boundingBox
                let rect = CGRect(
                    x: sliceWindowRect.minX + bb.minX * sliceWindowRect.width,
                    y: sliceWindowRect.minY + (1.0 - bb.maxY) * sliceWindowRect.height,
                    width: max(12, bb.width * sliceWindowRect.width),
                    height: max(12, bb.height * sliceWindowRect.height)
                )
                return DetectedScreenTextBlock(
                    text: text,
                    rectInWindow: rect,
                    sourceView: nil,
                    sourceKind: .ocr,
                    confidence: top.confidence,
                    lineCount: 1
                )
            }
        } catch {
            return []
        }
    }

    private static func enhanceGameImageForOCR(_ cgImage: CGImage, invert: Bool) -> CGImage? {
        var ci = CIImage(cgImage: cgImage)
        let maxDim = max(cgImage.width, cgImage.height)
        if maxDim < 1000 {
            let scaleFilter = CIFilter(name: "CILanczosScaleTransform")
            scaleFilter?.setValue(ci, forKey: kCIInputImageKey)
            scaleFilter?.setValue(1.35, forKey: kCIInputScaleKey)
            scaleFilter?.setValue(1.0, forKey: kCIInputAspectRatioKey)
            if let out = scaleFilter?.outputImage { ci = out }
        }
        let colorCtrl = CIFilter(name: "CIColorControls")
        colorCtrl?.setValue(ci, forKey: kCIInputImageKey)
        colorCtrl?.setValue(1.26, forKey: kCIInputContrastKey)
        colorCtrl?.setValue(0.0, forKey: kCIInputSaturationKey)
        if let out = colorCtrl?.outputImage { ci = out }

        let unsharp = CIFilter(name: "CIUnsharpMask")
        unsharp?.setValue(ci, forKey: kCIInputImageKey)
        unsharp?.setValue(1.2, forKey: kCIInputRadiusKey)
        unsharp?.setValue(0.75, forKey: kCIInputIntensityKey)
        if let out = unsharp?.outputImage { ci = out }

        if invert {
            let inv = CIFilter(name: "CIColorInvert")
            inv?.setValue(ci, forKey: kCIInputImageKey)
            if let out = inv?.outputImage { ci = out }
        }
        return sharedCIContext.createCGImage(ci, from: ci.extent)
    }

    private static func isMostlyDarkSlice(_ map: SliceLumaMap?) -> Bool {
        guard let map, !map.pixels.isEmpty else { return false }
        var sum = 0
        let step = max(1, map.pixels.count / 256)
        var count = 0
        var i = 0
        while i < map.pixels.count {
            sum += Int(map.pixels[i])
            count += 1
            i += step
        }
        return count > 0 && (sum / count) < 95
    }

    private static func mergeDistinctOCRPasses(
        primary: [DetectedScreenTextBlock],
        secondary: [DetectedScreenTextBlock]
    ) -> [DetectedScreenTextBlock] {
        var merged = primary
        for cand in secondary {
            let dup = primary.contains { p in
                let inter = p.rectInWindow.intersection(cand.rectInWindow)
                let minArea = max(1, min(p.rectInWindow.width * p.rectInWindow.height, cand.rectInWindow.width * cand.rectInWindow.height))
                return (inter.width * inter.height) / minArea > 0.55
            }
            if !dup {
                merged.append(cand)
            }
        }
        return merged
    }

    private static func isCJKScalar(_ scalar: UnicodeScalar?) -> Bool {
        guard let v = scalar?.value else { return false }
        return (0x4E00 ... 0x9FFF).contains(v)
            || (0x3040 ... 0x30FF).contains(v)
            || (0xAC00 ... 0xD7AF).contains(v)
            || (0x3000 ... 0x303F).contains(v)
            || (0xFF00 ... 0xFFEF).contains(v)
    }

    private static func looksLikeControlValueOrBadge(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return false }
        let upper = t.uppercased()
        let exactBadges: Set<String> = ["ON", "OFF", "AUTO", "YES", "NO", "HIGH", "LOW", "MED", "MEDIUM", "ULTRA", "MAX", "MIN", "FREE", "NEW", "HOT", "VIP"]
        if exactBadges.contains(upper) { return true }
        if t.count <= 6 && t.rangeOfCharacter(from: .decimalDigits) != nil && !t.contains(" ") {
            return true
        }
        return false
    }

    private static func looksLikeStandaloneUILine(_ text: String, nextLine: String, verticalGap: CGFloat, lineHeight: CGFloat, tight: Bool) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return true }
        if looksLikeControlValueOrBadge(t) || looksLikeControlValueOrBadge(nextLine) { return true }

        // Key: Value / Stat line (e.g. "BGM Volume: 80%", "Attack +15", "Lv. 24")
        if (t.contains(":") || t.contains("：")) && t.count <= 32 {
            return true
        }
        if let last = t.unicodeScalars.last {
            // Metric suffix / closing bracket -> likely complete label/setting item
            if CharacterSet.decimalDigits.contains(last) || last == "%" || last == "]" || last == ")" || last == "°" {
                return true
            }
            // Sentence terminator inside tight RPG/VN/Manga dialogue should stay together if closely spaced prose,
            // only splitting short UI items or wide vertical gaps.
            if last == "." || last == "!" || last == "?" || last == "。" || last == "！" || last == "？" {
                let nextTrim = nextLine.trimmingCharacters(in: .whitespacesAndNewlines)
                let bothShort = t.count <= 22 && nextTrim.count <= 22
                let wideGap = verticalGap > lineHeight * (tight ? 0.44 : 0.62)
                if bothShort || wideGap {
                    return true
                }
            }
        }
        return false
    }

    private static func startsNewListItem(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = t.first else { return false }
        if ["•", "-", "*", "▪", "▸", "►", "●", "○", "[", "("].contains(first) {
            return true
        }
        if let regex = listItemRegex,
           regex.firstMatch(in: t, range: NSRange(location: 0, length: t.utf16.count)) != nil
        {
            return true
        }
        return false
    }

    private static func hasVisualRowSeparator(
        between topRect: CGRect,
        and bottomRect: CGRect,
        in lumaMap: SliceLumaMap?,
        sliceWindowRect: CGRect
    ) -> Bool {
        guard let map = lumaMap else { return false }
        let gapY = bottomRect.minY - topRect.maxY
        guard gapY >= 2.5, sliceWindowRect.width > 1, sliceWindowRect.height > 1 else { return false }

        let overlapMinX = max(topRect.minX, bottomRect.minX)
        let overlapMaxX = min(topRect.maxX, bottomRect.maxX)
        let sampleMinX = overlapMaxX - overlapMinX >= 14 ? overlapMinX + 2 : min(topRect.minX, bottomRect.minX)
        let sampleMaxX = overlapMaxX - overlapMinX >= 14 ? overlapMaxX - 2 : max(topRect.maxX, bottomRect.maxX)
        guard sampleMaxX > sampleMinX + 4 else { return false }

        let sx = CGFloat(map.width) / sliceWindowRect.width
        let sy = CGFloat(map.height) / sliceWindowRect.height

        let pxX0 = max(0, min(map.width - 1, Int(floor((sampleMinX - sliceWindowRect.minX) * sx))))
        let pxX1 = max(pxX0, min(map.width - 1, Int(ceil((sampleMaxX - sliceWindowRect.minX) * sx)) - 1))
        let pxY0 = max(0, min(map.height - 1, Int(floor((topRect.maxY - sliceWindowRect.minY) * sy))))
        let pxY1 = max(pxY0, min(map.height - 1, Int(ceil((bottomRect.minY - sliceWindowRect.minY) * sy)) - 1))
        let rows = pxY1 - pxY0 + 1
        guard rows >= 3 else { return false }

        // Sample up to 5 evenly spaced X columns directly from the pre-built luma buffer (0 allocations)
        let colStep = max(1, (pxX1 - pxX0) / 4)
        @inline(__always)
        func avgRowLuma(_ y: Int) -> Double {
            let rowOffset = y * map.width
            var sum = 0
            var count = 0
            var x = pxX0
            while x <= pxX1 {
                sum += Int(map.pixels[rowOffset + x])
                count += 1
                x += colStep
            }
            return count > 0 ? Double(sum) / Double(count) : 0
        }

        // Check strictly interior gap rows so glyph ascenders/descenders near pxY0/pxY1 don't cause false splits
        let innerStart = pxY0 + 1
        let innerEnd = pxY1 - 1
        guard innerEnd >= innerStart else { return false }

        let topInner = avgRowLuma(innerStart)
        let bottomInner = avgRowLuma(innerEnd)
        if abs(topInner - bottomInner) >= 28.0 {
            return true
        }
        if innerEnd - innerStart >= 2 {
            let baseline = (topInner + bottomInner) * 0.5
            for y in (innerStart + 1) ..< innerEnd {
                if abs(avgRowLuma(y) - baseline) >= 26.0 {
                    return true
                }
            }
        }
        return false
    }

    private static func mergeAdjacentOCRBlocks(
        _ rawBlocks: [DetectedScreenTextBlock],
        lumaMap: SliceLumaMap?,
        sliceWindowRect: CGRect,
        tight: Bool = false
    ) -> [DetectedScreenTextBlock] {
        guard rawBlocks.count > 1 else { return rawBlocks }

        // Step 1: Join broken fragments on the same horizontal baseline (conservative gap to keep adjacent buttons/values separate)
        let byTop = rawBlocks.sorted {
            if abs($0.rectInWindow.midY - $1.rectInWindow.midY) > min($0.rectInWindow.height, $1.rectInWindow.height) * 0.42 {
                return $0.rectInWindow.midY < $1.rectInWindow.midY
            }
            return $0.rectInWindow.minX < $1.rectInWindow.minX
        }

        var lines: [DetectedScreenTextBlock] = []
        for blk in byTop {
            if let last = lines.last {
                let minH = max(10, min(last.rectInWindow.height, blk.rectInWindow.height))
                let maxH = max(last.rectInWindow.height, blk.rectInWindow.height)
                let sameRow = abs(last.rectInWindow.midY - blk.rectInWindow.midY) <= minH * 0.42
                    && maxH <= minH * 1.40
                let gapX = blk.rectInWindow.minX - last.rectInWindow.maxX
                let bothCJK = isCJKScalar(last.text.unicodeScalars.last) && isCJKScalar(blk.text.unicodeScalars.first)
                let maxJoinGap = bothCJK ? (minH * 0.36) : (minH * 0.55)
                let avoidLabelValueJoin = looksLikeControlValueOrBadge(blk.text) && gapX > minH * 0.30
                if sameRow && !avoidLabelValueJoin && gapX >= -minH * 0.30 && gapX <= maxJoinGap {
                    let joinSep = bothCJK ? "" : " "
                    let combinedText = last.text + joinSep + blk.text
                    let combinedRect = last.rectInWindow.union(blk.rectInWindow)
                    let avgConf = (last.confidence + blk.confidence) * 0.5
                    lines[lines.count - 1] = DetectedScreenTextBlock(
                        text: combinedText,
                        rectInWindow: combinedRect,
                        sourceView: nil,
                        sourceKind: .ocr,
                        confidence: avgConf,
                        lineCount: 1
                    )
                    continue
                }
            }
            lines.append(blk)
        }

        guard lines.count > 1 else { return lines }

        // Step 2: Conservative column-aware vertical paragraph clustering (never mix separate UI/settings rows)
        let sorted = lines.sorted {
            if abs($0.rectInWindow.minY - $1.rectInWindow.minY) > 8 {
                return $0.rectInWindow.minY < $1.rectInWindow.minY
            }
            return $0.rectInWindow.minX < $1.rectInWindow.minX
        }

        struct Cluster {
            var text: String
            var lastLineText: String
            var rect: CGRect
            var lastLineRect: CGRect
            var confSum: Double
            var count: Int
        }

        var clusters: [Cluster] = []
        let maxGapRatio: CGFloat = tight ? 0.58 : 0.95

        for line in sorted {
            var bestIdx: Int?
            var bestGap: CGFloat = .greatestFiniteMagnitude
            let nextStartsBullet = startsNewListItem(line.text)

            if !nextStartsBullet {
                for idx in clusters.indices.reversed() {
                    let c = clusters[idx]
                    let lineHeight = max(12, min(c.lastLineRect.height, line.rectInWindow.height))
                    let verticalGap = line.rectInWindow.minY - c.lastLineRect.maxY
                    if verticalGap > lineHeight * 2.0 {
                        continue
                    }
                    guard verticalGap >= -lineHeight * 0.28 && verticalGap <= lineHeight * maxGapRatio else {
                        continue
                    }
                    guard abs(line.rectInWindow.height - c.lastLineRect.height) <= max(6, lineHeight * 0.38) else {
                        continue
                    }

                    // Do not merge independent UI labels, key-value settings rows, or short distinct items
                    if looksLikeStandaloneUILine(c.lastLineText, nextLine: line.text, verticalGap: verticalGap, lineHeight: lineHeight, tight: tight) {
                        continue
                    }

                    // Short menu labels separated vertically should remain separate items
                    let prevShort = c.lastLineText.count <= 18
                    let nextShort = line.text.count <= 18
                    let hasSoftWrapCue = c.lastLineText.hasSuffix(",") || c.lastLineText.hasSuffix("，") || c.lastLineText.hasSuffix("、")
                    if prevShort && nextShort && !hasSoftWrapCue && verticalGap > lineHeight * 0.24 {
                        continue
                    }

                    let horizontalOverlap = min(c.rect.maxX, line.rectInWindow.maxX) - max(c.rect.minX, line.rectInWindow.minX)
                    let minW = max(16, min(c.rect.width, line.rectInWindow.width))
                    let maxW = max(c.rect.width, line.rectInWindow.width)
                    let alignedLeft = abs(line.rectInWindow.minX - c.rect.minX) <= (tight ? 18 : 26)
                    let alignedCenter = abs(line.rectInWindow.midX - c.rect.midX) <= 18
                    let sameColumn = (alignedLeft && horizontalOverlap > 0)
                        || (alignedCenter && horizontalOverlap >= minW * 0.42)
                    guard sameColumn else { continue }

                    // Avoid merging rows with wildly mismatched lengths unless clearly wrapped prose
                    if c.count == 1 && !hasSoftWrapCue && minW < maxW * 0.42 && verticalGap > lineHeight * 0.28 && c.lastLineText.count < 24 {
                        continue
                    }

                    // Reject if there is a visible horizontal divider line or card background shift between rows
                    if hasVisualRowSeparator(between: c.lastLineRect, and: line.rectInWindow, in: lumaMap, sliceWindowRect: sliceWindowRect) {
                        continue
                    }

                    if verticalGap < bestGap {
                        bestGap = verticalGap
                        bestIdx = idx
                    }
                }
            }

            if let idx = bestIdx {
                clusters[idx].text += "\n" + line.text
                clusters[idx].lastLineText = line.text
                clusters[idx].rect = clusters[idx].rect.union(line.rectInWindow)
                clusters[idx].lastLineRect = line.rectInWindow
                clusters[idx].confSum += Double(line.confidence)
                clusters[idx].count += 1
            } else {
                clusters.append(Cluster(
                    text: line.text,
                    lastLineText: line.text,
                    rect: line.rectInWindow,
                    lastLineRect: line.rectInWindow,
                    confSum: Double(line.confidence),
                    count: 1
                ))
            }
        }

        return clusters.map { c in
            DetectedScreenTextBlock(
                text: c.text,
                rectInWindow: c.rect,
                sourceView: nil,
                sourceKind: .ocr,
                confidence: Float(c.confSum / Double(c.count)),
                lineCount: c.count
            )
        }
    }

    // MARK: - Private Traversal

    private static func traverse(
        view: UIView,
        in window: UIWindow,
        blocks: inout [DetectedScreenTextBlock],
        webViews: inout [WKWebView]
    ) {
        if blocks.count >= 160 { return }
        if view.isHidden || view.alpha < 0.05 { return }
        let clsName = NSStringFromClass(type(of: view))
        if clsName.contains("WriteNow") || clsName.contains("OmniTranslate") || clsName.contains("ScreenTextOverlay") || clsName.contains("RealtimeGame") { return }

        if let tf = view as? UITextField, tf.isSecureTextEntry { return }
        if let tv = view as? UITextView, tv.isSecureTextEntry { return }

        let rectInWin = view.convert(view.bounds, to: window)
        let clipped = rectInWin.intersection(window.bounds)
        if clipped.isEmpty || clipped.width < 10 || clipped.height < 10 { return }

        if let webView = view as? WKWebView {
            webViews.append(webView)
            return
        }

        if let label = view as? UILabel {
            let text = (label.text ?? label.attributedText?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if isMeaningfulText(text) {
                blocks.append(DetectedScreenTextBlock(text: text, rectInWindow: clipped, sourceView: view, sourceKind: .uiKit))
                return
            }
        } else if let tv = view as? UITextView {
            let text = (tv.text ?? tv.attributedText?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if isMeaningfulText(text) {
                blocks.append(DetectedScreenTextBlock(text: text, rectInWindow: clipped, sourceView: view, sourceKind: .uiKit))
                return
            }
        } else if let tf = view as? UITextField {
            let text = (tf.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if isMeaningfulText(text) {
                blocks.append(DetectedScreenTextBlock(text: text, rectInWindow: clipped, sourceView: view, sourceKind: .uiKit))
                return
            }
        } else if let direct = extractCustomTextSelector(from: view), isMeaningfulText(direct) {
            blocks.append(DetectedScreenTextBlock(text: direct, rectInWindow: clipped, sourceView: view, sourceKind: .uiKit))
            return
        }

        let beforeCount = blocks.count
        for sub in view.subviews {
            traverse(view: sub, in: window, blocks: &blocks, webViews: &webViews)
        }

        // Only capture UIButton title / accessibility text if no child already produced a text block inside this container
        if blocks.count == beforeCount {
            if let btn = view as? UIButton {
                let btnTitle = (btn.configuration?.title ?? btn.currentTitle ?? btn.currentAttributedTitle?.string ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if isMeaningfulText(btnTitle) {
                    blocks.append(DetectedScreenTextBlock(text: btnTitle, rectInWindow: clipped, sourceView: view, sourceKind: .uiKit))
                    return
                }
            }
            let axCount = view.accessibilityElementCount()
            if axCount != NSNotFound && axCount > 0 {
                let cap = min(axCount, 40)
                for idx in 0 ..< cap {
                    guard blocks.count < 160 else { break }
                    guard let elem = view.accessibilityElement(at: idx) as? NSObject else { continue }
                    let raw = (elem.accessibilityValue ?? elem.accessibilityLabel)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    guard isMeaningfulText(raw), raw.count >= 3 else { continue }
                    let elemFrameInWin: CGRect
                    let axFrame = elem.accessibilityFrame
                    if !axFrame.isEmpty, let winScene = window.windowScene {
                        let converted = winScene.coordinateSpace.convert(axFrame, from: UIScreen.main.coordinateSpace)
                        let c = converted.intersection(window.bounds)
                        elemFrameInWin = c.isEmpty ? clipped : c
                    } else {
                        elemFrameInWin = clipped
                    }
                    blocks.append(DetectedScreenTextBlock(text: raw, rectInWindow: elemFrameInWin, sourceView: view, sourceKind: .accessibility))
                }
            }
            if blocks.count == beforeCount {
                if let ax = (view.accessibilityValue ?? view.accessibilityLabel)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   isMeaningfulText(ax),
                   ax.count >= 3
                {
                    blocks.append(DetectedScreenTextBlock(text: ax, rectInWindow: clipped, sourceView: view, sourceKind: .accessibility))
                }
            }
        }
    }

    private static func scanWebView(
        _ webView: WKWebView,
        in window: UIWindow,
        completion: @escaping ([DetectedScreenTextBlock]) -> Void
    ) {
        let js = """
        (function(){
          var tags = 'h1,h2,h3,h4,h5,h6,p,li,blockquote,pre,code,td,th,a,span,div';
          var nodes = document.querySelectorAll(tags);
          var out = [];
          var vh = window.innerHeight || document.documentElement.clientHeight;
          var vw = window.innerWidth || document.documentElement.clientWidth;
          for (var i = 0; i < nodes.length && out.length < 120; i++) {
            var el = nodes[i];
            if (el.children && el.children.length > 0) {
              var hasDirectText = false;
              for (var c = 0; c < el.childNodes.length; c++) {
                if (el.childNodes[c].nodeType === 3 && el.childNodes[c].nodeValue.trim().length > 1) {
                  hasDirectText = true; break;
                }
              }
              if (!hasDirectText) continue;
            }
            var txt = (el.innerText || el.textContent || '').trim();
            if (txt.length < 2) continue;
            var r = el.getBoundingClientRect();
            if (r.width < 12 || r.height < 10) continue;
            if (r.bottom <= 0 || r.top >= vh || r.right <= 0 || r.left >= vw) continue;
            out.push({ t: txt.slice(0, 1200), x: r.left, y: r.top, w: r.width, h: r.height });
          }
          return out;
        })();
        """
        webView.evaluateJavaScript(js) { res, _ in
            guard let arr = res as? [[String: Any]] else {
                completion([])
                return
            }
            let webFrameInWin = webView.convert(webView.bounds, to: window)
            let blocks: [DetectedScreenTextBlock] = arr.compactMap { item in
                guard let txt = item["t"] as? String,
                      let x = item["x"] as? CGFloat,
                      let y = item["y"] as? CGFloat,
                      let w = item["w"] as? CGFloat,
                      let h = item["h"] as? CGFloat
                else { return nil }
                let rect = CGRect(
                    x: webFrameInWin.minX + x,
                    y: webFrameInWin.minY + y,
                    width: w,
                    height: h
                ).intersection(window.bounds)
                guard !rect.isEmpty else { return nil }
                return DetectedScreenTextBlock(
                    text: txt,
                    rectInWindow: rect,
                    sourceView: webView,
                    sourceKind: .webKit
                )
            }
            completion(blocks)
        }
    }

    private static func extractCustomTextSelector(from view: UIView) -> String? {
        for key in ["text", "attributedText"] {
            let sel = NSSelectorFromString(key)
            if view.responds(to: sel), let obj = view.perform(sel)?.takeUnretainedValue() {
                if let s = obj as? String {
                    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { return t }
                } else if let a = obj as? NSAttributedString {
                    let t = a.string.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { return t }
                }
            }
        }
        return nil
    }

    private static func isMeaningfulText(_ text: String) -> Bool {
        guard text.count >= 2 else { return false }
        // Ignore pure whitespace or single punctuation
        return text.rangeOfCharacter(from: .alphanumerics) != nil
    }

    private static func deduplicateAndSort(_ raw: [DetectedScreenTextBlock]) -> [DetectedScreenTextBlock] {
        var result: [DetectedScreenTextBlock] = []
        result.reserveCapacity(raw.count)
        for candidate in raw {
            let cRect = candidate.rectInWindow
            let cArea = cRect.width * cRect.height
            let dup = result.contains { existing in
                let eRect = existing.rectInWindow
                if eRect.maxY <= cRect.minY || cRect.maxY <= eRect.minY || eRect.maxX <= cRect.minX || cRect.maxX <= eRect.minX {
                    return false
                }
                let inter = eRect.intersection(cRect)
                let minArea = min(eRect.width * eRect.height, cArea)
                let overlapRatio = minArea > 0 ? (inter.width * inter.height) / minArea : 0
                return overlapRatio > 0.78 && (existing.text == candidate.text || existing.text.contains(candidate.text))
            }
            if !dup {
                result.append(candidate)
            }
        }
        return result.sorted {
            if abs($0.rectInWindow.minY - $1.rectInWindow.minY) > 12 {
                return $0.rectInWindow.minY < $1.rectInWindow.minY
            }
            return $0.rectInWindow.minX < $1.rectInWindow.minX
        }
    }
}
