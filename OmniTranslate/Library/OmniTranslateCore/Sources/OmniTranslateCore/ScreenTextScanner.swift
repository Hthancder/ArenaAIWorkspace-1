//
//  ScreenTextScanner.swift
//  WritingTools
//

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

    static func captureSnapshot(of window: UIWindow, afterScreenUpdates: Bool = true) -> UIImage? {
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
            return primary
        }

        let fallback = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { ctx in
            window.layer.render(in: ctx.cgContext)
        }
        return imageHasVisibleContent(fallback) ? fallback : primary
    }

    /// Ultra-lightweight snapshot for realtime polling & motion watchdog (avoids Retina 2x/3x framebuffer stalls)
    static func captureFastSnapshot(of window: UIWindow, scale: CGFloat = 1.0) -> UIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(0.5, min(1.5, scale))
        format.opaque = true

        let primary = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        if imageHasVisibleContent(primary) {
            return primary
        }
        let fallback = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { ctx in
            window.layer.render(in: ctx.cgContext)
        }
        return imageHasVisibleContent(fallback) ? fallback : primary
    }

    private static func imageHasVisibleContent(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage, cg.width >= 8, cg.height >= 8 else { return false }
        let sampleSize = 8
        var pixels = [UInt8](repeating: 0, count: sampleSize * sampleSize * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: sampleSize,
            height: sampleSize,
            bitsPerComponent: 8,
            bytesPerRow: sampleSize * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return true }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))
        var maxBrightness: Int = 0
        for idx in stride(from: 0, to: pixels.count, by: 4) {
            let sum = Int(pixels[idx]) + Int(pixels[idx + 1]) + Int(pixels[idx + 2])
            if sum > maxBrightness { maxBrightness = sum }
            if maxBrightness > 18 { return true }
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
        completion: @escaping ([DetectedScreenTextBlock]) -> Void
    ) {
        let regions = regionInWindow.map { [$0] } ?? []
        recognizeText(
            in: image,
            windowBounds: windowBounds,
            regionsInWindow: regions,
            preferredLanguages: preferredLanguages,
            tightParagraphMerge: tightParagraphMerge,
            completion: completion
        )
    }

    static func recognizeText(
        in image: UIImage,
        windowBounds: CGRect,
        regionsInWindow: [CGRect],
        preferredLanguages: [String],
        tightParagraphMerge: Bool = false,
        completion: @escaping ([DetectedScreenTextBlock]) -> Void
    ) {
        guard let cgImage = image.cgImage else {
            DispatchQueue.main.async { completion([]) }
            return
        }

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

        DispatchQueue.global(qos: .userInitiated).async {
            var allGrouped: [DetectedScreenTextBlock] = []
            for slice in targetSlices {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true

                if let supported = try? request.supportedRecognitionLanguages(), !supported.isEmpty {
                    let filtered = preferredLanguages.filter { supported.contains($0) }
                    if !filtered.isEmpty {
                        request.recognitionLanguages = filtered
                    }
                }

                let handler = VNImageRequestHandler(cgImage: slice.cropCGImage, options: [:])
                do {
                    try handler.perform([request])
                    let observations = request.results ?? []
                    let blocks: [DetectedScreenTextBlock] = observations.compactMap { obs in
                        guard let top = obs.topCandidates(1).first else { return nil }
                        let text = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return nil }
                        let bb = obs.boundingBox
                        let rect = CGRect(
                            x: slice.targetWindowRect.minX + bb.minX * slice.targetWindowRect.width,
                            y: slice.targetWindowRect.minY + (1.0 - bb.maxY) * slice.targetWindowRect.height,
                            width: max(18, bb.width * slice.targetWindowRect.width),
                            height: max(16, bb.height * slice.targetWindowRect.height)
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
                    allGrouped.append(contentsOf: mergeAdjacentOCRBlocks(blocks, tight: tightParagraphMerge))
                } catch {
                    continue
                }
            }

            let deduped = deduplicateAndSort(allGrouped)
            DispatchQueue.main.async {
                completion(deduped)
            }
        }
    }

    private static func mergeAdjacentOCRBlocks(_ lines: [DetectedScreenTextBlock], tight: Bool = false) -> [DetectedScreenTextBlock] {
        guard lines.count > 1 else { return lines }
        let sorted = lines.sorted {
            if abs($0.rectInWindow.minY - $1.rectInWindow.minY) > 10 {
                return $0.rectInWindow.minY < $1.rectInWindow.minY
            }
            return $0.rectInWindow.minX < $1.rectInWindow.minX
        }

        var merged: [DetectedScreenTextBlock] = []
        var currentText = sorted[0].text
        var currentRect = sorted[0].rectInWindow
        var lastLineRect = sorted[0].rectInWindow
        var confSum = Double(sorted[0].confidence)
        var count = 1

        for next in sorted.dropFirst() {
            let lineHeight = max(14, min(lastLineRect.height, next.rectInWindow.height))
            let verticalGap = next.rectInWindow.minY - lastLineRect.maxY
            let horizontalOverlap = min(currentRect.maxX, next.rectInWindow.maxX) - max(currentRect.minX, next.rectInWindow.minX)
            let alignedLeft = abs(next.rectInWindow.minX - currentRect.minX) <= (tight ? 22 : 32)
            let alignedCenter = abs(next.rectInWindow.midX - currentRect.midX) <= 22
            let maxGapRatio: CGFloat = tight ? 0.68 : 1.15
            let sameParagraph = verticalGap >= -lineHeight * 0.35
                && verticalGap <= lineHeight * maxGapRatio
                && (alignedLeft || (tight ? (alignedCenter && horizontalOverlap > 28) : (horizontalOverlap > 24)))
                && (!tight || abs(next.rectInWindow.height - lastLineRect.height) <= max(8, lineHeight * 0.45))

            if sameParagraph {
                currentText += "\n" + next.text
                currentRect = currentRect.union(next.rectInWindow)
                lastLineRect = next.rectInWindow
                confSum += Double(next.confidence)
                count += 1
            } else {
                merged.append(DetectedScreenTextBlock(
                    text: currentText,
                    rectInWindow: currentRect,
                    sourceView: nil,
                    sourceKind: .ocr,
                    confidence: Float(confSum / Double(count)),
                    lineCount: count
                ))
                currentText = next.text
                currentRect = next.rectInWindow
                lastLineRect = next.rectInWindow
                confSum = Double(next.confidence)
                count = 1
            }
        }
        merged.append(DetectedScreenTextBlock(
            text: currentText,
            rectInWindow: currentRect,
            sourceView: nil,
            sourceKind: .ocr,
            confidence: Float(confSum / Double(count)),
            lineCount: count
        ))
        return merged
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

        // Only capture accessibility text / accessibilityElements if no child already produced a text block inside this container
        if blocks.count == beforeCount {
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
        for candidate in raw {
            let dup = result.contains { existing in
                let inter = existing.rectInWindow.intersection(candidate.rectInWindow)
                let minArea = min(
                    existing.rectInWindow.width * existing.rectInWindow.height,
                    candidate.rectInWindow.width * candidate.rectInWindow.height
                )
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
