//
//  ScreenRegionCropViewController.swift
//  OmniTranslateCore
//

import UIKit

final class ScreenRegionCropViewController: UIViewController {
    private let sourceWindow: UIWindow
    private var snapshot: UIImage?
    private let onDismiss: () -> Void

    var ownedOverlayWindow: UIWindow?

    private let dimLayer = CAShapeLayer()
    private let selectionBorder = UIView()
    private let cornerHandles: [UIView] = (0 ..< 4).map { _ in UIView() }
    private let topHintPill = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let hintLabel = UILabel()
    private let configButton = UIButton(type: .system)
    private let actionBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let translateButton = UIButton(type: .system)
    private let liveWatchButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var dragStart: CGPoint = .zero
    private var isDraggingSelection = false
    private var isBusy = false
    private var selectedRect: CGRect = .zero {
        didSet { updateSelectionMask() }
    }

    init(
        sourceWindow: UIWindow,
        snapshot: UIImage?,
        onDismiss: @escaping () -> Void
    ) {
        self.sourceWindow = sourceWindow
        self.snapshot = snapshot
        self.onDismiss = onDismiss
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

        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = UIColor.black.withAlphaComponent(0.32).cgColor
        view.layer.addSublayer(dimLayer)

        selectionBorder.isHidden = true
        selectionBorder.isUserInteractionEnabled = false
        selectionBorder.backgroundColor = .clear
        selectionBorder.layer.borderWidth = 1.8
        selectionBorder.layer.borderColor = UIColor.systemCyan.cgColor
        selectionBorder.layer.cornerRadius = 6
        for h in cornerHandles {
            h.backgroundColor = .white
            h.layer.cornerRadius = 4
            h.layer.borderWidth = 1.5
            h.layer.borderColor = UIColor.systemCyan.cgColor
            h.isUserInteractionEnabled = false
            selectionBorder.addSubview(h)
        }
        view.addSubview(selectionBorder)

        setupBars()

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleDrag(_:)))
        view.addGestureRecognizer(pan)
        updateSelectionMask()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        dimLayer.frame = view.bounds
        updateSelectionMask()
    }

    @objc private func handleOrientationDidChange() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
            guard let self, let win = self.ownedOverlayWindow else { return }
            if win.frame != self.sourceWindow.bounds {
                win.frame = self.sourceWindow.bounds
                self.selectedRect = .zero
                let wasHidden = win.isHidden
                win.isHidden = true
                self.snapshot = ScreenTextScanner.captureSnapshot(of: self.sourceWindow)
                win.isHidden = wasHidden
                self.view.setNeedsLayout()
                self.view.layoutIfNeeded()
                self.updateSelectionMask()
            }
        }
    }

    private func setupBars() {
        topHintPill.layer.cornerRadius = 15
        topHintPill.clipsToBounds = true
        topHintPill.layer.borderWidth = 0.6
        topHintPill.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        topHintPill.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topHintPill)

        hintLabel.text = "Drag across any area to translate"
        hintLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        hintLabel.textColor = .white

        let topDiv = UIView()
        topDiv.backgroundColor = UIColor.white.withAlphaComponent(0.22)
        topDiv.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            topDiv.widthAnchor.constraint(equalToConstant: 1),
            topDiv.heightAnchor.constraint(equalToConstant: 14),
        ])

        var cfgBtnStyle = UIButton.Configuration.plain()
        cfgBtnStyle.baseForegroundColor = .systemCyan
        cfgBtnStyle.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 2)
        cfgBtnStyle.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .systemFont(ofSize: 11.5, weight: .bold)
            out.foregroundColor = .systemCyan
            return out
        }
        configButton.configuration = cfgBtnStyle
        configButton.addTarget(self, action: #selector(didTapQuickConfig), for: .touchUpInside)
        refreshConfigBadge()

        let topStack = UIStackView(arrangedSubviews: [hintLabel, topDiv, configButton])
        topStack.axis = .horizontal
        topStack.spacing = 8
        topStack.alignment = .center
        topStack.translatesAutoresizingMaskIntoConstraints = false
        topHintPill.contentView.addSubview(topStack)

        actionBar.layer.cornerRadius = 18
        actionBar.clipsToBounds = true
        actionBar.layer.borderWidth = 0.6
        actionBar.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        actionBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(actionBar)

        spinner.color = .white
        spinner.hidesWhenStopped = true

        var trCfg = UIButton.Configuration.filled()
        trCfg.title = "Translate"
        trCfg.image = UIImage(systemName: "text.viewfinder")
        trCfg.imagePadding = 5
        trCfg.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 11.5, weight: .bold)
        trCfg.baseBackgroundColor = UIColor.systemCyan
        trCfg.baseForegroundColor = .black
        trCfg.cornerStyle = .capsule
        trCfg.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        trCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .systemFont(ofSize: 12.5, weight: .bold)
            return out
        }
        translateButton.configuration = trCfg
        translateButton.isEnabled = false
        translateButton.addTarget(self, action: #selector(didTapTranslateRegion), for: .touchUpInside)

        var lwCfg = UIButton.Configuration.filled()
        lwCfg.title = "Live Watch"
        lwCfg.image = UIImage(systemName: "play.circle.fill")
        lwCfg.imagePadding = 5
        lwCfg.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 11.5, weight: .semibold)
        lwCfg.baseBackgroundColor = UIColor.systemOrange.withAlphaComponent(0.92)
        lwCfg.baseForegroundColor = .black
        lwCfg.cornerStyle = .capsule
        lwCfg.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 11, bottom: 6, trailing: 11)
        lwCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .systemFont(ofSize: 12.5, weight: .bold)
            return out
        }
        liveWatchButton.configuration = lwCfg
        liveWatchButton.isEnabled = false
        liveWatchButton.addTarget(self, action: #selector(didTapLiveWatch), for: .touchUpInside)

        var cancelCfg = UIButton.Configuration.plain()
        cancelCfg.title = "Cancel"
        cancelCfg.baseForegroundColor = UIColor.white.withAlphaComponent(0.85)
        cancelCfg.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
        cancelCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .systemFont(ofSize: 12.5, weight: .semibold)
            return out
        }
        cancelButton.configuration = cancelCfg
        cancelButton.addTarget(self, action: #selector(didTapCancel), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [spinner, translateButton, liveWatchButton, cancelButton])
        stack.axis = .horizontal
        stack.spacing = 10
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        actionBar.contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            topHintPill.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            topHintPill.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            topHintPill.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 12),
            topHintPill.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -12),
            topStack.topAnchor.constraint(equalTo: topHintPill.contentView.topAnchor, constant: 6),
            topStack.bottomAnchor.constraint(equalTo: topHintPill.contentView.bottomAnchor, constant: -6),
            topStack.leadingAnchor.constraint(equalTo: topHintPill.contentView.leadingAnchor, constant: 12),
            topStack.trailingAnchor.constraint(equalTo: topHintPill.contentView.trailingAnchor, constant: -10),

            actionBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            actionBar.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.topAnchor.constraint(equalTo: actionBar.contentView.topAnchor, constant: 7),
            stack.bottomAnchor.constraint(equalTo: actionBar.contentView.bottomAnchor, constant: -7),
            stack.leadingAnchor.constraint(equalTo: actionBar.contentView.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: actionBar.contentView.trailingAnchor, constant: -12),
        ])
    }

    private func refreshConfigBadge() {
        OmniTranslateConfig.shared.reloadIfNeeded(maxAge: 0.2)
        let eff = OmniTranslateConfig.shared.effectiveSettings()
        let lang = eff.defaultTargetLanguage.isEmpty ? "Vietnamese" : eff.defaultTargetLanguage
        let modeTag = eff.recognitionMode == .visionAIDirect ? "Vision" : eff.ocrEngine.shortName
        configButton.configuration?.title = "→ \(lang) · \(modeTag) ▾"
    }

    @objc private func didTapQuickConfig() {
        guard !isBusy else { return }
        OmniTranslateConfig.shared.reload()
        let eff = OmniTranslateConfig.shared.effectiveSettings()
        let sheet = UIAlertController(
            title: "Crop Translation Options",
            message: "\(eff.recognitionMode.displayName) · → \(eff.defaultTargetLanguage)",
            preferredStyle: .actionSheet
        )
        let nextMode: OmniTranslateRecognitionMode = (eff.recognitionMode == .visionAIDirect) ? .appleOCR : .visionAIDirect
        sheet.addAction(UIAlertAction(
            title: "Switch Pipeline to \(nextMode.displayName)",
            style: .default
        ) { [weak self] _ in
            let bid = Bundle.main.bundleIdentifier ?? ""
            let hasOv = !bid.isEmpty && OmniTranslateConfig.shared.settings.appOverrides.contains {
                $0.bundleID.caseInsensitiveCompare(bid) == .orderedSame && $0.recognitionMode != nil
            }
            if hasOv {
                OmniTranslateConfig.shared.updateCurrentAppOverride { $0.recognitionMode = nextMode }
            } else {
                OmniTranslateConfig.shared.update { $0.recognitionMode = nextMode }
            }
            self?.refreshConfigBadge()
        })
        sheet.addAction(UIAlertAction(title: "Change Target Language (\(eff.defaultTargetLanguage))", style: .default) { [weak self] _ in
            self?.presentLanguagePicker()
        })
        sheet.addAction(UIAlertAction(title: "Open Full Settings...", style: .default) { [weak self] _ in
            guard let self else { return }
            RealtimeScreenTranslator.shared.openSettings(in: self.sourceWindow, presenterOverride: self) {
                self.refreshConfigBadge()
            }
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = configButton
            pop.sourceRect = configButton.bounds
        }
        present(sheet, animated: true)
    }

    private func presentLanguagePicker() {
        let eff = OmniTranslateConfig.shared.effectiveSettings()
        let sheet = UIAlertController(title: "Target Language", message: nil, preferredStyle: .actionSheet)
        for lang in OmniTranslateConfig.supportedLanguages {
            let mark = (eff.defaultTargetLanguage.caseInsensitiveCompare(lang) == .orderedSame) ? "✓ " : ""
            sheet.addAction(UIAlertAction(title: "\(mark)\(lang)", style: .default) { [weak self] _ in
                let bid = Bundle.main.bundleIdentifier ?? ""
                let hasOv = !bid.isEmpty && OmniTranslateConfig.shared.settings.appOverrides.contains {
                    $0.bundleID.caseInsensitiveCompare(bid) == .orderedSame && !($0.targetLanguage ?? "").isEmpty
                }
                if hasOv {
                    OmniTranslateConfig.shared.updateCurrentAppOverride { $0.targetLanguage = lang }
                } else {
                    OmniTranslateConfig.shared.update { $0.defaultTargetLanguage = lang }
                }
                self?.refreshConfigBadge()
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = configButton
            pop.sourceRect = configButton.bounds
        }
        present(sheet, animated: true)
    }

    private func updateSelectionMask() {
        let outer = UIBezierPath(rect: view.bounds)
        if selectedRect.width > 12, selectedRect.height > 12 {
            outer.append(UIBezierPath(roundedRect: selectedRect, cornerRadius: 6))
            selectionBorder.isHidden = false
            selectionBorder.frame = selectedRect
            let w = selectedRect.width
            let h = selectedRect.height
            let hs: CGFloat = 8
            if cornerHandles.count == 4 {
                cornerHandles[0].frame = CGRect(x: -hs / 2, y: -hs / 2, width: hs, height: hs)
                cornerHandles[1].frame = CGRect(x: w - hs / 2, y: -hs / 2, width: hs, height: hs)
                cornerHandles[2].frame = CGRect(x: -hs / 2, y: h - hs / 2, width: hs, height: hs)
                cornerHandles[3].frame = CGRect(x: w - hs / 2, y: h - hs / 2, width: hs, height: hs)
            }
            translateButton.isEnabled = !isBusy
            liveWatchButton.isEnabled = !isBusy
            hintLabel.text = "\(Int(selectedRect.width)) × \(Int(selectedRect.height))"
        } else {
            selectionBorder.isHidden = true
            translateButton.isEnabled = false
            liveWatchButton.isEnabled = false
            hintLabel.text = "Drag across any area to translate"
        }
        dimLayer.path = outer.cgPath
    }

    @objc private func handleDrag(_ gesture: UIPanGestureRecognizer) {
        guard !isBusy else { return }
        let pt = gesture.location(in: view)
        switch gesture.state {
        case .began:
            if topHintPill.frame.insetBy(dx: -6, dy: -6).contains(pt)
                || actionBar.frame.insetBy(dx: -6, dy: -6).contains(pt)
            {
                isDraggingSelection = false
                return
            }
            isDraggingSelection = true
            dragStart = pt
            selectedRect = CGRect(origin: pt, size: .zero)
        case .changed:
            guard isDraggingSelection else { return }
            selectedRect = CGRect(
                x: min(dragStart.x, pt.x),
                y: min(dragStart.y, pt.y),
                width: abs(pt.x - dragStart.x),
                height: abs(pt.y - dragStart.y)
            ).intersection(view.bounds)
        case .ended, .cancelled, .failed:
            guard isDraggingSelection else { return }
            isDraggingSelection = false
            selectedRect = CGRect(
                x: min(dragStart.x, pt.x),
                y: min(dragStart.y, pt.y),
                width: abs(pt.x - dragStart.x),
                height: abs(pt.y - dragStart.y)
            ).intersection(view.bounds)
        default:
            isDraggingSelection = false
        }
    }

    @objc private func didTapTranslateRegion() {
        guard !isBusy, selectedRect.width > 12, selectedRect.height > 12,
              let snap = snapshot ?? ScreenTextScanner.captureSnapshot(of: sourceWindow)
        else { return }

        isBusy = true
        spinner.startAnimating()
        translateButton.isEnabled = false
        liveWatchButton.isEnabled = false
        hintLabel.text = "Recognizing & translating region..."

        OmniTranslateConfig.shared.reloadIfNeeded(maxAge: 0.2)
        let eff = OmniTranslateConfig.shared.effectiveSettings()
        let targetLang = eff.defaultTargetLanguage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Vietnamese"
            : eff.defaultTargetLanguage

        if eff.recognitionMode == .visionAIDirect,
           let cg = snap.cgImage,
           view.bounds.width > 0, view.bounds.height > 0
        {
            let sx = CGFloat(cg.width) / view.bounds.width
            let sy = CGFloat(cg.height) / view.bounds.height
            let pxRect = CGRect(
                x: max(0, selectedRect.minX * sx),
                y: max(0, selectedRect.minY * sy),
                width: min(CGFloat(cg.width), selectedRect.width * sx),
                height: min(CGFloat(cg.height), selectedRect.height * sy)
            ).integral
            if let cropped = cg.cropping(to: pxRect),
               let jpeg = UIImage(cgImage: cropped, scale: snap.scale, orientation: snap.imageOrientation).jpegData(compressionQuality: 0.78)
            {
                hintLabel.text = "Reading & translating region via Vision AI..."
                OmniTranslateClient.visionTranslateScreen(
                    imageJPEGData: jpeg,
                    targetLanguage: targetLang,
                    glossary: "",
                    settings: eff
                ) { [weak self] res in
                    DispatchQueue.main.async {
                        guard let self else { return }
                        self.isBusy = false
                        self.spinner.stopAnimating()
                        switch res {
                        case let .success(detections) where !detections.isEmpty:
                            let requests = detections.map { det in
                                let subFrame = CGRect(
                                    x: self.selectedRect.minX + det.normalizedRect.minX * self.selectedRect.width,
                                    y: self.selectedRect.minY + det.normalizedRect.minY * self.selectedRect.height,
                                    width: max(40, det.normalizedRect.width * self.selectedRect.width),
                                    height: max(22, det.normalizedRect.height * self.selectedRect.height)
                                )
                                return InPlaceReplacementRequest(
                                    frameInWindow: subFrame,
                                    originalText: det.originalText,
                                    replacedText: det.translatedText,
                                    targetView: nil,
                                    selectedNSRange: nil
                                )
                            }
                            let win = self.sourceWindow
                            self.closeWindow()
                            InPlaceTextReplacementManager.shared.applyReplacements(requests: requests, in: win, snapshot: snap)
                        case .success:
                            self.updateSelectionMask()
                            self.hintLabel.text = "No text detected in selected area."
                        case let .failure(err):
                            self.updateSelectionMask()
                            self.hintLabel.text = err.localizedDescription
                        }
                    }
                }
                return
            }
        }

        ScreenTextScanner.recognizeText(
            in: snap,
            windowBounds: view.bounds,
            regionInWindow: selectedRect,
            preferredLanguages: eff.ocrPreferredLanguages,
            tightParagraphMerge: true,
            ocrEngine: eff.ocrEngine,
            sourceWindow: sourceWindow
        ) { [weak self] blocks in
            guard let self else { return }
            guard !blocks.isEmpty else {
                self.isBusy = false
                self.spinner.stopAnimating()
                self.updateSelectionMask()
                self.hintLabel.text = "No text detected in selected area."
                return
            }

            let limited = Array(blocks.prefix(16))
            let numbered = limited.enumerated().map { idx, b in
                "[\(idx + 1)] \(OmniTranslateClient.joinLinesForTranslation(b.text))"
            }.joined(separator: "\n")
            let sysPrompt = OmniTranslateClient.buildGameSystemPrompt(
                targetLanguage: targetLang,
                glossary: "",
                recentHistory: [],
                settings: eff,
                numberedBatch: true
            )

            OmniTranslateClient.chatCompletion(
                systemPrompt: sysPrompt,
                userPrompt: numbered,
                targetLanguageForFreeFallback: targetLang,
                settings: eff
            ) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isBusy = false
                    self.spinner.stopAnimating()

                    switch result {
                    case let .success(raw):
                        let parsed = OmniTranslateClient.parseNumberedLines(raw, expectedCount: limited.count)
                        var requests: [InPlaceReplacementRequest] = limited.enumerated().compactMap { idx, blk in
                            guard let tr = parsed[idx], !tr.isEmpty else { return nil }
                            return InPlaceReplacementRequest(
                                frameInWindow: blk.rectInWindow,
                                originalText: blk.text,
                                replacedText: tr,
                                targetView: blk.sourceView,
                                selectedNSRange: nil
                            )
                        }
                        if requests.isEmpty {
                            let fallback = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !fallback.isEmpty, let first = limited.first {
                                let union = limited.map(\.rectInWindow).reduce(first.rectInWindow) { $0.union($1) }
                                requests.append(
                                    InPlaceReplacementRequest(
                                        frameInWindow: union,
                                        originalText: limited.map(\.text).joined(separator: "\n"),
                                        replacedText: fallback,
                                        targetView: limited.count == 1 ? first.sourceView : nil,
                                        selectedNSRange: nil
                                    )
                                )
                            }
                        }
                        guard !requests.isEmpty else {
                            self.updateSelectionMask()
                            self.hintLabel.text = "Translation returned empty."
                            return
                        }
                        let win = self.sourceWindow
                        self.closeWindow()
                        InPlaceTextReplacementManager.shared.applyReplacements(requests: requests, in: win, snapshot: snap)

                    case let .failure(err):
                        self.updateSelectionMask()
                        self.hintLabel.text = err.localizedDescription
                    }
                }
            }
        }
    }

    @objc private func didTapLiveWatch() {
        guard selectedRect.width > 16, selectedRect.height > 16,
              view.bounds.width > 0, view.bounds.height > 0
        else { return }
        let norm = CGRect(
            x: selectedRect.minX / view.bounds.width,
            y: selectedRect.minY / view.bounds.height,
            width: selectedRect.width / view.bounds.width,
            height: selectedRect.height / view.bounds.height
        )
        let win = sourceWindow
        closeWindow()
        RealtimeScreenTranslator.shared.setWatchRegionNormalizedAndStart(norm, in: win)
    }

    @objc private func didTapCancel() {
        closeWindow()
    }

    private func closeWindow() {
        ownedOverlayWindow?.isHidden = true
        ownedOverlayWindow?.rootViewController = nil
        ownedOverlayWindow = nil
        sourceWindow.makeKey()
        onDismiss()
    }
}
