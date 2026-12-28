//
//  SeamlessInpainter.swift
//  OmniTranslateCore
//

import UIKit

enum SeamlessInpainter {
    struct SampledStyle {
        let primaryBg: UIColor
        let topBg: UIColor
        let bottomBg: UIColor
        let textColor: UIColor
        let needsStroke: Bool
        let strokeColor: UIColor
        let inpaintedPatch: UIImage?
        let isUniformBackground: Bool
    }

    private struct RGBPixel {
        let r: Int
        let g: Int
        let b: Int
    }

    private static let sharedRGBSpace = CGColorSpaceCreateDeviceRGB()

    static func analyzeAndInpaint(
        in snapshot: UIImage,
        rectInWindow: CGRect,
        windowBounds: CGRect,
        matchOriginalInk: Bool,
        generatePatch: Bool
    ) -> SampledStyle {
        let fallback = SampledStyle(
            primaryBg: UIColor.black.withAlphaComponent(0.76),
            topBg: UIColor.black.withAlphaComponent(0.76),
            bottomBg: UIColor.black.withAlphaComponent(0.76),
            textColor: .white,
            needsStroke: false,
            strokeColor: .black,
            inpaintedPatch: nil,
            isUniformBackground: true
        )

        guard let cg = snapshot.cgImage,
              windowBounds.width > 1,
              windowBounds.height > 1
        else { return fallback }

        let imgW = cg.width
        let imgH = cg.height
        let scaleX = CGFloat(imgW) / windowBounds.width
        let scaleY = CGFloat(imgH) / windowBounds.height

        let innerPx = CGRect(
            x: floor(rectInWindow.minX * scaleX),
            y: floor(rectInWindow.minY * scaleY),
            width: ceil(rectInWindow.width * scaleX),
            height: ceil(rectInWindow.height * scaleY)
        ).intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

        guard innerPx.width >= 4, innerPx.height >= 4 else { return fallback }

        let margin = max(4, min(14, Int(min(innerPx.width, innerPx.height) / 4)))
        let areaPx = innerPx.insetBy(dx: CGFloat(-margin), dy: CGFloat(-margin))
            .intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

        guard areaPx.width >= 6, areaPx.height >= 6,
              let croppedCG = cg.cropping(to: areaPx)
        else { return fallback }

        // Downsample analysis grid so per-frame CPU cost stays < 1.5ms even on large regions
        let maxSampleDim = 96
        let rawW = croppedCG.width
        let rawH = croppedCG.height
        let downScale = min(1.0, Double(maxSampleDim) / Double(max(rawW, rawH)))
        let sW = max(6, Int(round(Double(rawW) * downScale)))
        let sH = max(6, Int(round(Double(rawH) * downScale)))

        var rgba = [UInt8](repeating: 0, count: sW * sH * 4)
        guard let ctx = CGContext(
            data: &rgba,
            width: sW,
            height: sH,
            bitsPerComponent: 8,
            bytesPerRow: sW * 4,
            space: sharedRGBSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return fallback }
        ctx.interpolationQuality = .medium
        ctx.draw(croppedCG, in: CGRect(x: 0, y: 0, width: sW, height: sH))

        // Inner box mapped into sampled grid coordinates
        let inLeft = max(0, min(sW - 2, Int(round((innerPx.minX - areaPx.minX) * CGFloat(sW) / areaPx.width))))
        let inTop = max(0, min(sH - 2, Int(round((innerPx.minY - areaPx.minY) * CGFloat(sH) / areaPx.height))))
        let inRight = max(inLeft + 1, min(sW - 1, Int(round((innerPx.maxX - areaPx.minX) * CGFloat(sW) / areaPx.width)) - 1))
        let inBottom = max(inTop + 1, min(sH - 1, Int(round((innerPx.maxY - areaPx.minY) * CGFloat(sH) / areaPx.height)) - 1))

        var ring: [RGBPixel] = []
        var topRing: [RGBPixel] = []
        var bottomRing: [RGBPixel] = []
        var inside: [RGBPixel] = []
        ring.reserveCapacity(sW * 4)
        inside.reserveCapacity((inRight - inLeft + 1) * (inBottom - inTop + 1))

        for y in 0 ..< sH {
            for x in 0 ..< sW {
                let idx = (y * sW + x) * 4
                let px = RGBPixel(r: Int(rgba[idx]), g: Int(rgba[idx + 1]), b: Int(rgba[idx + 2]))
                if x >= inLeft && x <= inRight && y >= inTop && y <= inBottom {
                    inside.append(px)
                } else {
                    ring.append(px)
                    if y < inTop { topRing.append(px) }
                    if y > inBottom { bottomRing.append(px) }
                }
            }
        }

        let bgPool = ring.isEmpty ? inside : ring
        let domBg = dominantColor(in: bgPool)
        let topDom = topRing.isEmpty ? domBg : dominantColor(in: topRing)
        let bottomDom = bottomRing.isEmpty ? domBg : dominantColor(in: bottomRing)

        // Check how uniform the background ring is (RMS avoids N per-pixel sqrt calls)
        let avgRingDeviation: Double = {
            guard !bgPool.isEmpty else { return 0 }
            var sumSq = 0
            for px in bgPool {
                sumSq += colorDistanceSq(px, domBg)
            }
            return sqrt(Double(sumSq) / Double(bgPool.count))
        }()
        let isUniform = avgRingDeviation < 28.0

        let primaryBgColor = UIColor(
            red: CGFloat(domBg.r) / 255.0,
            green: CGFloat(domBg.g) / 255.0,
            blue: CGFloat(domBg.b) / 255.0,
            alpha: 1.0
        )
        let topBgColor = UIColor(
            red: CGFloat(topDom.r) / 255.0,
            green: CGFloat(topDom.g) / 255.0,
            blue: CGFloat(topDom.b) / 255.0,
            alpha: 1.0
        )
        let bottomBgColor = UIColor(
            red: CGFloat(bottomDom.r) / 255.0,
            green: CGFloat(bottomDom.g) / 255.0,
            blue: CGFloat(bottomDom.b) / 255.0,
            alpha: 1.0
        )

        // Extract original glyph ink color (pixels sufficiently distant from background: 56^2 = 3136)
        var resolvedTextColor: UIColor?
        if matchOriginalInk && !inside.isEmpty {
            let ink = inside.filter { colorDistanceSq($0, domBg) > 3136 }
            if Double(ink.count) >= Double(inside.count) * 0.03 {
                let domInk = dominantColor(in: ink)
                let rawUIColor = UIColor(
                    red: CGFloat(domInk.r) / 255.0,
                    green: CGFloat(domInk.g) / 255.0,
                    blue: CGFloat(domInk.b) / 255.0,
                    alpha: 1.0
                )
                resolvedTextColor = tuneAndEnsureContrast(text: rawUIColor, background: primaryBgColor, minRatio: 3.3)
            }
        }

        let finalTextColor: UIColor
        if let resolvedTextColor {
            finalTextColor = resolvedTextColor
        } else {
            let whiteContrast = contrastRatio(.white, primaryBgColor)
            let blackContrast = contrastRatio(.black, primaryBgColor)
            finalTextColor = whiteContrast >= blackContrast ? .white : .black
        }

        let bgLum = relativeLuminance(primaryBgColor)
        let textContrast = contrastRatio(finalTextColor, primaryBgColor)
        let needsStroke = !isUniform || textContrast < 4.2
        let strokeColor: UIColor = bgLum >= 0.5
            ? UIColor.white.withAlphaComponent(0.75)
            : UIColor.black.withAlphaComponent(0.78)

        var patchImage: UIImage?
        if generatePatch {
            patchImage = buildInpaintedPatch(
                rgba: rgba,
                width: sW,
                height: sH,
                inLeft: inLeft,
                inTop: inTop,
                inRight: inRight,
                inBottom: inBottom,
                domBg: domBg,
                isUniform: isUniform
            )
        }

        return SampledStyle(
            primaryBg: primaryBgColor,
            topBg: topBgColor,
            bottomBg: bottomBgColor,
            textColor: finalTextColor,
            needsStroke: needsStroke,
            strokeColor: strokeColor,
            inpaintedPatch: patchImage,
            isUniformBackground: isUniform
        )
    }

    // MARK: - 4-Edge Coons/IDW Inpainting Patch

    private static func buildInpaintedPatch(
        rgba: [UInt8],
        width: Int,
        height: Int,
        inLeft: Int,
        inTop: Int,
        inRight: Int,
        inBottom: Int,
        domBg: RGBPixel,
        isUniform: Bool
    ) -> UIImage? {
        let outW = max(2, inRight - inLeft + 1)
        let outH = max(2, inBottom - inTop + 1)
        var outRGBA = [UInt8](repeating: 0, count: outW * outH * 4)

        let topEdgeY = max(0, inTop - 1)
        let bottomEdgeY = min(height - 1, inBottom + 1)
        let leftEdgeX = max(0, inLeft - 1)
        let rightEdgeX = min(width - 1, inRight + 1)

        @inline(__always)
        func pixelAt(_ x: Int, _ y: Int) -> (Double, Double, Double) {
            let cx = max(0, min(width - 1, x))
            let cy = max(0, min(height - 1, y))
            let i = (cy * width + cx) * 4
            return (Double(rgba[i]), Double(rgba[i + 1]), Double(rgba[i + 2]))
        }

        @inline(__always)
        func smoothedEdgePixel(_ x: Int, _ y: Int, horizontal: Bool) -> (Double, Double, Double) {
            var sr = 0.0, sg = 0.0, sb = 0.0
            for d in -1 ... 1 {
                let p = horizontal ? pixelAt(x + d, y) : pixelAt(x, y + d)
                sr += p.0; sg += p.1; sb += p.2
            }
            return (sr / 3.0, sg / 3.0, sb / 3.0)
        }

        // Precompute top/bottom edge colors and horizontal weights once per X column
        var topEdgeColors = [(Double, Double, Double)]()
        var bottomEdgeColors = [(Double, Double, Double)]()
        var horizWeights = [(wLeft: Double, wRight: Double)]()
        topEdgeColors.reserveCapacity(outW)
        bottomEdgeColors.reserveCapacity(outW)
        horizWeights.reserveCapacity(outW)
        let denomX = Double(outW + 1)
        for px in 0 ..< outW {
            let srcX = inLeft + px
            topEdgeColors.append(smoothedEdgePixel(srcX, topEdgeY, horizontal: true))
            bottomEdgeColors.append(smoothedEdgePixel(srcX, bottomEdgeY, horizontal: true))
            let uNorm = Double(px + 1) / denomX
            horizWeights.append((1.0 / (uNorm + 0.08), 1.0 / ((1.0 - uNorm) + 0.08)))
        }

        let denomY = Double(outH + 1)
        for py in 0 ..< outH {
            let srcY = inTop + py
            let leftP = smoothedEdgePixel(leftEdgeX, srcY, horizontal: false)
            let rightP = smoothedEdgePixel(rightEdgeX, srcY, horizontal: false)
            let vNorm = Double(py + 1) / denomY
            let wTop = 1.0 / (vNorm + 0.08)
            let wBottom = 1.0 / ((1.0 - vNorm) + 0.08)

            for px in 0 ..< outW {
                let topP = topEdgeColors[px]
                let bottomP = bottomEdgeColors[px]
                let (wLeft, wRight) = horizWeights[px]
                let wSum = wLeft + wRight + wTop + wBottom

                var r = (leftP.0 * wLeft + rightP.0 * wRight + topP.0 * wTop + bottomP.0 * wBottom) / wSum
                var g = (leftP.1 * wLeft + rightP.1 * wRight + topP.1 * wTop + bottomP.1 * wBottom) / wSum
                var b = (leftP.2 * wLeft + rightP.2 * wRight + topP.2 * wTop + bottomP.2 * wBottom) / wSum

                if isUniform {
                    // Blend slightly toward dominant background to avoid tiny JPEG/UI edges leaking in
                    r = r * 0.55 + Double(domBg.r) * 0.45
                    g = g * 0.55 + Double(domBg.g) * 0.45
                    b = b * 0.55 + Double(domBg.b) * 0.45
                }

                let idx = (py * outW + px) * 4
                outRGBA[idx] = UInt8(max(0, min(255, Int(round(r)))))
                outRGBA[idx + 1] = UInt8(max(0, min(255, Int(round(g)))))
                outRGBA[idx + 2] = UInt8(max(0, min(255, Int(round(b)))))
                outRGBA[idx + 3] = 255
            }
        }

        let provider = CGDataProvider(data: Data(outRGBA) as CFData)
        guard let provider,
              let outCG = CGImage(
                  width: outW,
                  height: outH,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: outW * 4,
                  space: sharedRGBSpace,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: true,
                  intent: .defaultIntent
              )
        else { return nil }
        return UIImage(cgImage: outCG)
    }

    // MARK: - RST Dominant Color Vote

    private static func dominantColor(in pixels: [RGBPixel]) -> RGBPixel {
        guard !pixels.isEmpty else { return RGBPixel(r: 18, g: 22, b: 28) }
        var buckets: [Int: (count: Int, sr: Int, sg: Int, sb: Int)] = [:]
        buckets.reserveCapacity(min(pixels.count, 32))
        for p in pixels {
            let key = ((p.r >> 4) << 8) | ((p.g >> 4) << 4) | (p.b >> 4)
            if var cur = buckets[key] {
                cur.count += 1
                cur.sr += p.r
                cur.sg += p.g
                cur.sb += p.b
                buckets[key] = cur
            } else {
                buckets[key] = (1, p.r, p.g, p.b)
            }
        }
        guard let best = buckets.values.max(by: { $0.count < $1.count }), best.count > 0 else {
            return pixels[0]
        }
        let seed = RGBPixel(r: best.sr / best.count, g: best.sg / best.count, b: best.sb / best.count)
        var cr = 0, cg = 0, cb = 0, cc = 0
        for p in pixels where colorDistanceSq(p, seed) <= 1600 {
            cr += p.r; cg += p.g; cb += p.b; cc += 1
        }
        if cc == 0 { return seed }
        return RGBPixel(r: cr / cc, g: cg / cc, b: cb / cc)
    }

    @inline(__always)
    private static func colorDistanceSq(_ a: RGBPixel, _ b: RGBPixel) -> Int {
        let dr = a.r - b.r
        let dg = a.g - b.g
        let db = a.b - b.b
        return dr * dr + dg * dg + db * db
    }

    @inline(__always)
    private static func colorDistance(_ a: RGBPixel, _ b: RGBPixel) -> Double {
        sqrt(Double(colorDistanceSq(a, b)))
    }

    // MARK: - OverTranslate Text Color Tuning & Contrast

    private static func tuneAndEnsureContrast(text: UIColor, background: UIColor, minRatio: Double) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard text.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return contrastRatio(.white, background) >= contrastRatio(.black, background) ? .white : .black
        }

        let bgLum = relativeLuminance(background)
        let isNearNeutral = s < 0.18

        // Boost saturation slightly to undo glyph antialiasing wash-out
        let tunedSat = isNearNeutral ? min(0.20, s * 1.08) : min(1.0, max(s + 0.08, s * 1.15))
        var tunedBri = b
        if bgLum >= 0.55 {
            tunedBri = min(0.68, max(0.06, b - 0.05))
        } else {
            tunedBri = max(b, min(0.95, b + 0.08))
        }

        let candidate = UIColor(hue: h, saturation: tunedSat, brightness: tunedBri, alpha: 1.0)
        if contrastRatio(candidate, background) >= minRatio {
            return candidate
        }

        // Adjust brightness via binary search keeping hue & saturation intact
        let tryLighterFirst = relativeLuminance(candidate) >= bgLum
        for lighter in [tryLighterFirst, !tryLighterFirst] {
            let extreme = UIColor(hue: h, saturation: tunedSat, brightness: lighter ? 1.0 : 0.0, alpha: 1.0)
            if contrastRatio(extreme, background) < minRatio {
                continue
            }
            var lo: CGFloat = lighter ? tunedBri : 0.0
            var hi: CGFloat = lighter ? 1.0 : tunedBri
            var bestColor = extreme
            for _ in 0 ..< 10 {
                let mid = (lo + hi) * 0.5
                let test = UIColor(hue: h, saturation: tunedSat, brightness: mid, alpha: 1.0)
                if contrastRatio(test, background) >= minRatio {
                    bestColor = test
                    if lighter { hi = mid } else { lo = mid }
                } else {
                    if lighter { lo = mid } else { hi = mid }
                }
            }
            return bestColor
        }

        return contrastRatio(.white, background) >= contrastRatio(.black, background) ? .white : .black
    }

    static func contrastRatio(_ a: UIColor, _ b: UIColor) -> Double {
        let la = relativeLuminance(a)
        let lb = relativeLuminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    static func relativeLuminance(_ color: UIColor) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, bl: CGFloat = 0, a: CGFloat = 0
        if !color.getRed(&r, green: &g, blue: &bl, alpha: &a) {
            var white: CGFloat = 0
            color.getWhite(&white, alpha: &a)
            r = white; g = white; bl = white
        }
        func chan(_ v: CGFloat) -> Double {
            let s = Double(v)
            return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * chan(r) + 0.7152 * chan(g) + 0.0722 * chan(bl)
    }
}
