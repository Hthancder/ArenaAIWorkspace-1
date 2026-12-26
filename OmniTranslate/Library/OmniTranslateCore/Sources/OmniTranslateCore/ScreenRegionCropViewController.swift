//
//  ScreenRegionCropViewController.swift
//  OmniTranslateCore
//

import UIKit

final class ScreenRegionCropViewController: UIViewController {
    private let sourceWindow: UIWindow
    private let snapshot: UIImage?
    private let onDismiss: () -> Void

    var ownedOverlayWindow: UIWindow?

    private let dimLayer = CAShapeLayer()
    private let selectionBorder = UIView()
    private let topHintPill = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let hintLabel = UILabel()
    private let actionBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let translateButton = UIButton(type: .system)
    private let liveWatchButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var dragStart: CGPoint = .zero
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

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = UIColor.black.withAlphaComponent(0.32).cgColor
        view.layer.addSublayer(dimLayer)

        selectionBorder.isHidden = true
        selectionBorder.isUserInteractionEnabled = false
        selectionBorder.backgroundColor = .clear
        selectionBorder.layer.borderWidth = 2
        selectionBorder.layer.borderColor = UIColor.systemCyan.cgColor
        selectionBorder.layer.cornerRadius = 6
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

    private func setupBars() {
        topHintPill.layer.cornerRadius = 15
        topHintPill.clipsToBounds = true
        topHintPill.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topHintPill)

        hintLabel.text = "Drag across any area to translate"
        hintLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        hintLabel.textColor = .white
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        topHintPill.contentView.addSubview(hintLabel)

        actionBar.layer.cornerRadius = 18
        actionBar.clipsToBounds = true
        actionBar.layer.borderWidth = 0.6
        actionBar.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        actionBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(actionBar)

        spinner.color = .white
        spinner.hidesWhenStopped = true

        translateButton.setImage(UIImage(systemName: "text.viewfinder"), for: .normal)
        translateButton.setTitle(" Translate", for: .normal)
        translateButton.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .bold)
        translateButton.tintColor = .systemCyan
        translateButton.isEnabled = false
        translateButton.addTarget(self, action: #selector(didTapTranslateRegion), for: .touchUpInside)

        liveWatchButton.setImage(UIImage(systemName: "play.circle.fill"), for: .normal)
        liveWatchButton.setTitle(" Live Watch", for: .normal)
        liveWatchButton.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .semibold)
        liveWatchButton.tintColor = .systemOrange
        liveWatchButton.isEnabled = false
        liveWatchButton.addTarget(self, action: #selector(didTapLiveWatch), for: .touchUpInside)

        cancelButton.setTitle("Cancel", for: .normal)
        cancelButton.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .semibold)
        cancelButton.tintColor = UIColor.white.withAlphaComponent(0.85)
        cancelButton.addTarget(self, action: #selector(didTapCancel), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [spinner, translateButton, liveWatchButton, cancelButton])
        stack.axis = .horizontal
        stack.spacing = 12
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        actionBar.contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            topHintPill.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            topHintPill.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hintLabel.topAnchor.constraint(equalTo: topHintPill.contentView.topAnchor, constant: 7),
            hintLabel.bottomAnchor.constraint(equalTo: topHintPill.contentView.bottomAnchor, constant: -7),
            hintLabel.leadingAnchor.constraint(equalTo: topHintPill.contentView.leadingAnchor, constant: 14),
            hintLabel.trailingAnchor.constraint(equalTo: topHintPill.contentView.trailingAnchor, constant: -14),

            actionBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            actionBar.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.topAnchor.constraint(equalTo: actionBar.contentView.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: actionBar.contentView.bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: actionBar.contentView.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: actionBar.contentView.trailingAnchor, constant: -14),
        ])
    }

    private func updateSelectionMask() {
        let outer = UIBezierPath(rect: view.bounds)
        if selectedRect.width > 12, selectedRect.height > 12 {
            outer.append(UIBezierPath(roundedRect: selectedRect, cornerRadius: 6))
            selectionBorder.isHidden = false
            selectionBorder.frame = selectedRect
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
            dragStart = pt
            selectedRect = CGRect(origin: pt, size: .zero)
        case .changed, .ended:
            selectedRect = CGRect(
                x: min(dragStart.x, pt.x),
                y: min(dragStart.y, pt.y),
                width: abs(pt.x - dragStart.x),
                height: abs(pt.y - dragStart.y)
            ).intersection(view.bounds)
        default:
            break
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
                "[\(idx + 1)] \(b.text.replacingOccurrences(of: "\n", with: " "))"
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
                        let requests: [InPlaceReplacementRequest] = limited.enumerated().compactMap { idx, blk in
                            guard let tr = parsed[idx], !tr.isEmpty else { return nil }
                            return InPlaceReplacementRequest(
                                frameInWindow: blk.rectInWindow,
                                originalText: blk.text,
                                replacedText: tr,
                                targetView: blk.sourceView,
                                selectedNSRange: nil
                            )
                        }
                        let win = self.sourceWindow
                        self.closeWindow()
                        if !requests.isEmpty {
                            InPlaceTextReplacementManager.shared.applyReplacements(requests: requests, in: win, snapshot: snap)
                        }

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
        onDismiss()
    }
}
