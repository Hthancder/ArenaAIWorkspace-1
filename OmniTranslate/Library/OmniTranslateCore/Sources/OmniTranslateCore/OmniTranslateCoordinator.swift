//
//  OmniTranslateCoordinator.swift
//  OmniTranslateCore
//

import UIKit

final class OmniTranslateCoordinator: NSObject, UIGestureRecognizerDelegate {
    static let shared = OmniTranslateCoordinator()

    private static let bubbleIsLeftKey = "OmniTranslateBubbleIsLeft"
    private static let bubbleYRatioKey = "OmniTranslateBubbleYRatio"
    private static let bubbleViewTag = 0x4F544255
    private static let ownerPointerKey: UnsafeRawPointer = UnsafeRawPointer(
        sel_getName(NSSelectorFromString("___OmniTranslateOwnerKey___"))
    )

    private let attachedWindows = NSHashTable<UIWindow>.weakObjects()
    private weak var bubbleWindow: UIWindow?
    private var bubbleButton: UIButton?
    private var bubbleDimTimer: Timer?
    private var isOverlayPresented = false
    private var isKeyboardVisible = false
    private var hiddenForCurrentSession = false
    private var lastShakeTriggerAt: Date = .distantPast

    private var isPrimaryOwner: Bool {
        guard let existing = objc_getAssociatedObject(UIApplication.shared, Self.ownerPointerKey) as AnyObject? else {
            objc_setAssociatedObject(UIApplication.shared, Self.ownerPointerKey, self, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            return true
        }
        return existing === self
    }

    override private init() {
        super.init()
        guard isPrimaryOwner else { return }
        let nc = NotificationCenter.default
        nc.addObserver(
            self,
            selector: #selector(handleSettingsUpdate),
            name: OmniTranslateConfig.settingsDidUpdateNotification,
            object: nil
        )
        nc.addObserver(
            self,
            selector: #selector(handleKeyboardWillShow),
            name: UIResponder.keyboardWillShowNotification,
            object: nil
        )
        nc.addObserver(
            self,
            selector: #selector(handleKeyboardWillHide),
            name: UIResponder.keyboardWillHideNotification,
            object: nil
        )
    }

    private var isNormalAppProcess: Bool {
        guard Bundle.main.bundlePath.hasSuffix(".app") else { return false }
        let bid = Bundle.main.bundleIdentifier ?? ""
        return bid != "com.apple.springboard" && bid != "com.apple.Preferences"
    }

    func attachIfNeeded(to window: UIWindow) {
        guard isPrimaryOwner, isNormalAppProcess else { return }
        guard window.windowLevel == .normal else { return }
        let clsName = NSStringFromClass(type(of: window))
        guard !clsName.contains("TextEffects"),
              !clsName.contains("WriteNow"),
              !clsName.contains("OmniTranslate"),
              !clsName.contains("RealtimeGame"),
              !clsName.contains("InteractiveHighlight")
        else { return }

        if !attachedWindows.contains(window) {
            attachedWindows.add(window)
            syncGestures(on: window)
        }
        syncFloatingBubble(in: window)
    }

    func handleShake(in window: UIWindow) {
        guard isPrimaryOwner, isNormalAppProcess else { return }
        guard OmniTranslateConfig.shared.isEnabledForCurrentApp else { return }
        let settings = OmniTranslateConfig.shared.settings
        guard settings.shakeEnabled, !isOverlayPresented else { return }
        let now = Date()
        guard now.timeIntervalSince(lastShakeTriggerAt) > 2.0 else { return }
        lastShakeTriggerAt = now
        presentPicker(in: window, forceFullOCR: true)
    }

    @objc private func handleSettingsUpdate() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isPrimaryOwner else { return }
            let settings = OmniTranslateConfig.shared.settings
            if settings.floatingBubbleEnabled && OmniTranslateConfig.shared.isEnabledForCurrentApp {
                self.hiddenForCurrentSession = false
            }
            for win in self.attachedWindows.allObjects {
                self.syncGestures(on: win)
            }
            if !OmniTranslateConfig.shared.isEnabledForCurrentApp {
                self.removeBubble()
                RealtimeScreenTranslator.shared.stop()
                InPlaceTextReplacementManager.shared.clearAll()
                return
            }
            if let keyWin = self.attachedWindows.allObjects.first(where: { $0.isKeyWindow }) ?? self.attachedWindows.allObjects.first {
                self.syncFloatingBubble(in: keyWin)
            } else if !settings.floatingBubbleEnabled {
                self.removeBubble()
            }
        }
    }

    @objc private func handleKeyboardWillShow() {
        isKeyboardVisible = true
        bubbleButton?.isHidden = true
    }

    @objc private func handleKeyboardWillHide() {
        isKeyboardVisible = false
        if let btn = bubbleButton,
           OmniTranslateConfig.shared.isEnabledForCurrentApp,
           OmniTranslateConfig.shared.settings.floatingBubbleEnabled,
           !isOverlayPresented,
           !hiddenForCurrentSession
        {
            btn.isHidden = false
            scheduleBubbleDim()
        }
    }

    private func syncGestures(on window: UIWindow) {
        let enabled = OmniTranslateConfig.shared.isEnabledForCurrentApp
        let settings = OmniTranslateConfig.shared.settings
        let wantTwoFinger = enabled && settings.twoFingerLongPressEnabled
        let wantThreeFinger = enabled && settings.threeFingerTapEnabled
        let wantStatusTap = enabled && settings.statusBarDoubleTapEnabled

        let existingTwo = (window.gestureRecognizers ?? []).filter { $0.name == "OTTwoFingerHold" }
        let existingThree = (window.gestureRecognizers ?? []).filter { $0.name == "OTThreeFingerTap" }
        let existingStatus = (window.gestureRecognizers ?? []).filter { $0.name == "OTStatusBarTap" }

        if wantTwoFinger && existingTwo.isEmpty {
            let g = UILongPressGestureRecognizer(target: self, action: #selector(handleTwoFingerLongPress(_:)))
            g.numberOfTouchesRequired = 2
            g.minimumPressDuration = 0.55
            g.allowableMovement = 14
            g.cancelsTouchesInView = false
            g.delaysTouchesBegan = false
            g.name = "OTTwoFingerHold"
            g.delegate = self
            window.addGestureRecognizer(g)
        } else if !wantTwoFinger {
            existingTwo.forEach { window.removeGestureRecognizer($0) }
        }

        if wantThreeFinger && existingThree.isEmpty {
            let g = UITapGestureRecognizer(target: self, action: #selector(handleThreeFingerTap(_:)))
            g.numberOfTouchesRequired = 3
            g.numberOfTapsRequired = 1
            g.cancelsTouchesInView = false
            g.delaysTouchesBegan = false
            g.name = "OTThreeFingerTap"
            g.delegate = self
            window.addGestureRecognizer(g)
        } else if !wantThreeFinger {
            existingThree.forEach { window.removeGestureRecognizer($0) }
        }

        if wantStatusTap && existingStatus.isEmpty {
            let g = UITapGestureRecognizer(target: self, action: #selector(handleStatusBarDoubleTap(_:)))
            g.numberOfTapsRequired = 2
            g.cancelsTouchesInView = false
            g.delaysTouchesBegan = false
            g.name = "OTStatusBarTap"
            g.delegate = self
            window.addGestureRecognizer(g)
        } else if !wantStatusTap {
            existingStatus.forEach { window.removeGestureRecognizer($0) }
        }
    }

    private static func isInteractiveView(_ view: UIView?) -> Bool {
        var cur = view
        while let v = cur {
            if v is UIControl || v is UITextField || v is UITextView || v is UINavigationBar || v is UITabBar || v is UIToolbar {
                return true
            }
            cur = v.superview
        }
        return false
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard OmniTranslateConfig.shared.isEnabledForCurrentApp, !isOverlayPresented else {
            return false
        }
        let s = OmniTranslateConfig.shared.settings
        if gestureRecognizer.name == "OTThreeFingerTap" {
            return s.threeFingerTapEnabled
        }
        guard !isKeyboardVisible else { return false }
        if gestureRecognizer.name == "OTStatusBarTap" {
            guard s.statusBarDoubleTapEnabled, let win = gestureRecognizer.view as? UIWindow else { return false }
            let loc = gestureRecognizer.location(in: win)
            let barHeight = win.windowScene?.statusBarManager?.statusBarFrame.height ?? win.safeAreaInsets.top
            return loc.y <= max(36, barHeight + 10)
        }
        if let win = gestureRecognizer.view as? UIWindow {
            let loc = gestureRecognizer.location(in: win)
            let hit = win.hitTest(loc, with: nil)
            if Self.isInteractiveView(hit) {
                return false
            }
        }
        return s.twoFingerLongPressEnabled
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    @objc private func handleTwoFingerLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let win = gesture.view as? UIWindow else { return }
        presentPicker(in: win, forceFullOCR: false)
    }

    @objc private func handleThreeFingerTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, let win = gesture.view as? UIWindow else { return }
        presentPicker(in: win, forceFullOCR: true)
    }

    @objc private func handleStatusBarDoubleTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, let win = gesture.view as? UIWindow else { return }
        presentPicker(in: win, forceFullOCR: true)
    }

    // MARK: - Floating Bubble

    private func syncFloatingBubble(in window: UIWindow) {
        guard OmniTranslateConfig.shared.isEnabledForCurrentApp,
              OmniTranslateConfig.shared.settings.floatingBubbleEnabled,
              !hiddenForCurrentSession
        else {
            removeBubble()
            return
        }

        if let existing = bubbleButton, existing.superview === window {
            existing.isHidden = isOverlayPresented || isKeyboardVisible
            window.bringSubviewToFront(existing)
            return
        }

        removeBubble()

        let btn = UIButton(type: .custom)
        btn.tag = Self.bubbleViewTag
        btn.frame = initialBubbleFrame(in: window)
        btn.backgroundColor = UIColor(red: 0.04, green: 0.14, blue: 0.24, alpha: 0.88)
        btn.layer.cornerRadius = 19
        btn.layer.borderWidth = 1.1
        btn.layer.borderColor = UIColor.systemTeal.withAlphaComponent(0.75).cgColor
        btn.layer.shadowColor = UIColor.black.cgColor
        btn.layer.shadowOpacity = 0.28
        btn.layer.shadowRadius = 7
        btn.layer.shadowOffset = CGSize(width: 0, height: 3)

        let iconCfg = UIImage.SymbolConfiguration(pointSize: 15, weight: .bold)
        btn.setImage(UIImage(systemName: "character.bubble.fill", withConfiguration: iconCfg), for: .normal)
        btn.tintColor = .systemTeal
        btn.alpha = 0.9

        btn.addTarget(self, action: #selector(didTapFloatingBubble), for: .touchUpInside)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleBubblePan(_:)))
        btn.addGestureRecognizer(pan)

        let hold = UILongPressGestureRecognizer(target: self, action: #selector(handleBubbleLongPress(_:)))
        hold.minimumPressDuration = 0.45
        btn.addGestureRecognizer(hold)

        window.addSubview(btn)
        bubbleWindow = window
        bubbleButton = btn
        scheduleBubbleDim()
    }

    private func removeBubble() {
        bubbleDimTimer?.invalidate()
        bubbleDimTimer = nil
        if let btn = bubbleButton {
            btn.removeFromSuperview()
        }
        bubbleButton = nil
        bubbleWindow = nil
    }

    private func initialBubbleFrame(in window: UIWindow) -> CGRect {
        let size: CGFloat = 38
        let bounds = window.bounds
        let safe = window.safeAreaInsets
        let isLeft = UserDefaults.standard.bool(forKey: Self.bubbleIsLeftKey)
        let savedRatio = UserDefaults.standard.object(forKey: Self.bubbleYRatioKey) as? Double ?? 0.56
        let minY = max(60, safe.top + 16)
        let maxY = max(minY + 40, bounds.height - safe.bottom - size - 24)
        let y = minY + CGFloat(max(0.0, min(1.0, savedRatio))) * (maxY - minY)
        let x = isLeft ? max(8, safe.left + 8) : (bounds.width - max(8, safe.right + 8) - size)
        return CGRect(x: x, y: y, width: size, height: size)
    }

    private func scheduleBubbleDim() {
        bubbleDimTimer?.invalidate()
        bubbleDimTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
            UIView.animate(withDuration: 0.3) {
                self?.bubbleButton?.alpha = 0.36
            }
        }
    }

    @objc private func didTapFloatingBubble() {
        guard let window = bubbleWindow ?? attachedWindows.allObjects.first(where: { $0.isKeyWindow }) else { return }
        bubbleButton?.alpha = 0.95
        scheduleBubbleDim()

        if RealtimeScreenTranslator.shared.isActive {
            RealtimeScreenTranslator.shared.stop()
            return
        }

        switch OmniTranslateConfig.shared.settings.tapBubbleAction {
        case .realtime:
            RealtimeScreenTranslator.shared.start(in: window)
        case .ocr:
            presentPicker(in: window, forceFullOCR: true)
        case .region:
            presentRegionCapture(in: window)
        case .menu:
            presentQuickMenu(in: window)
        }
    }

    @objc private func handleBubbleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began,
              let window = bubbleWindow ?? attachedWindows.allObjects.first(where: { $0.isKeyWindow })
        else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        presentQuickMenu(in: window)
    }

    private func presentQuickMenu(in window: UIWindow) {
        let sheet = UIAlertController(title: "OmniTranslate", message: nil, preferredStyle: .actionSheet)
        if RealtimeScreenTranslator.shared.isActive {
            sheet.addAction(UIAlertAction(title: "Stop Realtime Game Translate", style: .destructive) { _ in
                RealtimeScreenTranslator.shared.stop()
            })
        } else {
            sheet.addAction(UIAlertAction(title: "Realtime Game / Screen Translate", style: .default) { _ in
                RealtimeScreenTranslator.shared.start(in: window)
            })
        }
        if InPlaceTextReplacementManager.shared.isShowingOverlay {
            sheet.addAction(UIAlertAction(title: "Revert Screen Text Overlay", style: .destructive) { _ in
                InPlaceTextReplacementManager.shared.clearAll()
            })
        }
        sheet.addAction(UIAlertAction(title: "Full-Screen OCR & In-Place", style: .default) { [weak self] _ in
            self?.presentPicker(in: window, forceFullOCR: true)
        })
        sheet.addAction(UIAlertAction(title: "Capture & Translate Region", style: .default) { [weak self] _ in
            self?.presentRegionCapture(in: window)
        })
        sheet.addAction(UIAlertAction(title: "Disable in This App", style: .default) { [weak self] _ in
            _ = OmniTranslateConfig.shared.toggleCurrentAppDisabled()
            self?.removeBubble()
        })
        sheet.addAction(UIAlertAction(title: "Hide Bubble Until App Relaunch", style: .default) { [weak self] _ in
            self?.hiddenForCurrentSession = true
            self?.removeBubble()
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))

        if let pop = sheet.popoverPresentationController, let btn = bubbleButton {
            pop.sourceView = btn
            pop.sourceRect = btn.bounds
        }
        topViewController(in: window)?.present(sheet, animated: true)
    }

    @objc private func handleBubblePan(_ gesture: UIPanGestureRecognizer) {
        guard let btn = bubbleButton, let window = bubbleWindow else { return }
        let bounds = window.bounds
        let safe = window.safeAreaInsets

        switch gesture.state {
        case .began:
            bubbleDimTimer?.invalidate()
            btn.alpha = 0.95
        case .changed:
            let translation = gesture.translation(in: window)
            gesture.setTranslation(.zero, in: window)
            var center = btn.center
            center.x = max(btn.bounds.width / 2 + 6, min(bounds.width - btn.bounds.width / 2 - 6, center.x + translation.x))
            center.y = max(safe.top + btn.bounds.height / 2 + 8, min(bounds.height - safe.bottom - btn.bounds.height / 2 - 8, center.y + translation.y))
            btn.center = center
        case .ended, .cancelled:
            let snapLeft = btn.center.x < bounds.midX
            let targetX = snapLeft ? max(8, safe.left + 8) : (bounds.width - max(8, safe.right + 8) - btn.bounds.width)
            let minY = max(60, safe.top + 16)
            let maxY = max(minY + 40, bounds.height - safe.bottom - btn.bounds.height - 24)
            let clampedY = max(minY, min(maxY, btn.frame.origin.y))
            let ratio = Double((clampedY - minY) / max(1, maxY - minY))

            UserDefaults.standard.set(snapLeft, forKey: Self.bubbleIsLeftKey)
            UserDefaults.standard.set(ratio, forKey: Self.bubbleYRatioKey)

            UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0.4) {
                btn.frame.origin = CGPoint(x: targetX, y: clampedY)
            } completion: { _ in
                self.scheduleBubbleDim()
            }
        default:
            break
        }
    }

    // MARK: - Presenters

    func presentRegionCapture(in window: UIWindow) {
        guard !isOverlayPresented else { return }
        isOverlayPresented = true
        bubbleButton?.isHidden = true

        let snapshot = ScreenTextScanner.captureSnapshot(of: window)
        let cropVC = ScreenRegionCropViewController(sourceWindow: window, snapshot: snapshot) { [weak self] in
            guard let self else { return }
            self.isOverlayPresented = false
            if let btn = self.bubbleButton,
               OmniTranslateConfig.shared.isEnabledForCurrentApp,
               OmniTranslateConfig.shared.settings.floatingBubbleEnabled,
               !self.hiddenForCurrentSession,
               !self.isKeyboardVisible
            {
                btn.isHidden = false
                self.scheduleBubbleDim()
            }
        }

        let overlayWin: UIWindow
        if let scene = window.windowScene {
            overlayWin = OmniTranslateOverlayWindow(windowScene: scene)
        } else {
            overlayWin = OmniTranslateOverlayWindow(frame: window.bounds)
        }
        overlayWin.frame = window.bounds
        overlayWin.backgroundColor = .clear
        overlayWin.isOpaque = false
        overlayWin.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.statusBar.rawValue + 20)
        overlayWin.rootViewController = cropVC
        cropVC.ownedOverlayWindow = overlayWin
        overlayWin.makeKeyAndVisible()
    }

    func presentPicker(in window: UIWindow, forceFullOCR: Bool) {
        guard !isOverlayPresented else { return }
        isOverlayPresented = true
        bubbleButton?.isHidden = true

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let snapshot = ScreenTextScanner.captureSnapshot(of: window)

        if forceFullOCR, let snapshot {
            ScreenTextScanner.recognizeText(
                in: snapshot,
                windowBounds: window.bounds,
                regionInWindow: nil,
                preferredLanguages: OmniTranslateConfig.shared.settings.ocrPreferredLanguages
            ) { [weak self] ocrBlocks in
                if !ocrBlocks.isEmpty {
                    self?.showOverlay(in: window, snapshot: snapshot, blocks: ocrBlocks)
                } else {
                    ScreenTextScanner.scanVisibleText(in: window) { blocks in
                        self?.showOverlay(in: window, snapshot: snapshot, blocks: blocks)
                    }
                }
            }
            return
        }

        ScreenTextScanner.scanVisibleText(in: window) { [weak self] blocks in
            guard let self else { return }
            if blocks.count >= 2 || snapshot == nil {
                self.showOverlay(in: window, snapshot: snapshot, blocks: blocks)
                return
            }
            if let snapshot {
                ScreenTextScanner.recognizeText(
                    in: snapshot,
                    windowBounds: window.bounds,
                    regionInWindow: nil,
                    preferredLanguages: OmniTranslateConfig.shared.settings.ocrPreferredLanguages
                ) { ocrBlocks in
                    self.showOverlay(in: window, snapshot: snapshot, blocks: ocrBlocks.isEmpty ? blocks : ocrBlocks)
                }
            }
        }
    }

    private func showOverlay(in window: UIWindow, snapshot: UIImage?, blocks: [DetectedScreenTextBlock]) {
        let overlay = ScreenTextOverlayViewController(
            sourceWindow: window,
            snapshot: snapshot,
            initialBlocks: blocks
        )
        overlay.onOverlayDismissed = { [weak self] in
            guard let self else { return }
            self.isOverlayPresented = false
            if let btn = self.bubbleButton,
               OmniTranslateConfig.shared.isEnabledForCurrentApp,
               OmniTranslateConfig.shared.settings.floatingBubbleEnabled,
               !self.hiddenForCurrentSession,
               !self.isKeyboardVisible
            {
                btn.isHidden = false
                self.scheduleBubbleDim()
            }
        }

        let overlayWin: UIWindow
        if let scene = window.windowScene {
            overlayWin = OmniTranslateOverlayWindow(windowScene: scene)
        } else {
            overlayWin = OmniTranslateOverlayWindow(frame: window.bounds)
        }
        overlayWin.frame = window.bounds
        overlayWin.backgroundColor = .clear
        overlayWin.isOpaque = false
        overlayWin.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.statusBar.rawValue + 20)
        overlayWin.rootViewController = overlay
        overlay.ownedOverlayWindow = overlayWin
        overlayWin.makeKeyAndVisible()
    }

    private func topViewController(in window: UIWindow) -> UIViewController? {
        var top = window.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

private final class OmniTranslateOverlayWindow: UIWindow {}
