//
//  OmniTranslateCoordinator.swift
//  OmniTranslateCore
//

import UIKit

final class OmniTranslateCoordinator: NSObject, UIGestureRecognizerDelegate {
    static let shared = OmniTranslateCoordinator()
    static let realtimeStateChangedNotification = Notification.Name("OmniTranslateRealtimeStateChanged")

    private static let ownerPointerKey: UnsafeRawPointer = UnsafeRawPointer(
        sel_getName(NSSelectorFromString("___OmniTranslateOwnerKey___"))
    )

    private let attachedWindows = NSHashTable<UIWindow>.weakObjects()
    private weak var sourceWindow: UIWindow?
    private var bubbleWindow: OmniTranslateBubbleWindow?
    private var bubbleVC: OmniTranslateBubbleViewController?
    private var bubbleDimTimer: Timer?
    private var isOverlayPresented = false
    private var isKeyboardVisible = false
    private var hiddenForCurrentSession = false
    private var lastShakeTriggerAt: Date = .distantPast
    private var lastBubbleTapAt: Date = .distantPast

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
        nc.addObserver(
            self,
            selector: #selector(handleRealtimeStateChanged),
            name: Self.realtimeStateChangedNotification,
            object: nil
        )
        nc.addObserver(
            self,
            selector: #selector(handleOrientationOrSceneChange),
            name: UIDevice.orientationDidChangeNotification,
            object: nil
        )
        nc.addObserver(
            self,
            selector: #selector(handleAppDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
        nc.addObserver(
            self,
            selector: #selector(handleAppWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
    }

    @objc private func handleAppWillEnterForeground() {
        guard isPrimaryOwner, isNormalAppProcess else { return }
        OmniTranslateConfig.shared.reload()
        handleSettingsUpdate()
    }

    @objc private func handleAppDidBecomeActive() {
        guard isPrimaryOwner, isNormalAppProcess else { return }
        OmniTranslateConfig.shared.reloadIfNeeded(maxAge: 0.25)
        handleSettingsUpdate()
    }

    private var isNormalAppProcess: Bool {
        guard Bundle.main.bundlePath.hasSuffix(".app") else { return false }
        let bid = Bundle.main.bundleIdentifier ?? ""
        return bid != "com.apple.springboard" && bid != "com.apple.Preferences"
    }

    func attachToActiveWindows() {
        guard isPrimaryOwner, isNormalAppProcess else { return }
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            for win in ws.windows where !win.isHidden && win.windowLevel == .normal {
                attachIfNeeded(to: win)
            }
        }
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
        OmniTranslateConfig.shared.reloadIfNeeded(maxAge: 0.25)
        if sourceWindow == nil || window.isKeyWindow {
            sourceWindow = window
        }
        syncFloatingBubble(in: window)
    }

    func handleShake(in window: UIWindow) {
        guard isPrimaryOwner, isNormalAppProcess else { return }
        guard OmniTranslateConfig.shared.isEnabledForCurrentApp else { return }
        let settings = OmniTranslateConfig.shared.effectiveSettings()
        guard settings.shakeEnabled, !isOverlayPresented else { return }
        let now = Date()
        guard now.timeIntervalSince(lastShakeTriggerAt) > 2.0 else { return }
        lastShakeTriggerAt = now
        presentPicker(in: window, forceFullOCR: true)
    }

    @objc private func handleSettingsUpdate() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isPrimaryOwner else { return }
            let settings = OmniTranslateConfig.shared.effectiveSettings()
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
            if !settings.floatingBubbleEnabled {
                self.removeBubble()
            }
            if let keyWin = self.resolveActiveSourceWindow() {
                self.syncFloatingBubble(in: keyWin)
            }
        }
    }

    @objc private func handleRealtimeStateChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.bubbleVC?.updateRealtimeAppearance(isActive: RealtimeScreenTranslator.shared.isActive)
        }
    }

    @objc private func handleOrientationOrSceneChange() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, let win = self.resolveActiveSourceWindow(),
                  let bWin = self.bubbleWindow, let vc = self.bubbleVC
            else { return }
            if bWin.bounds.size != win.bounds.size {
                bWin.frame = win.bounds
                vc.view.setNeedsLayout()
                vc.view.layoutIfNeeded()
                vc.repositionBubbleIfNeeded()
            }
        }
    }

    @objc private func handleKeyboardWillShow() {
        isKeyboardVisible = true
        bubbleVC?.bubbleControl.isHidden = true
    }

    @objc private func handleKeyboardWillHide() {
        isKeyboardVisible = false
        if let ctrl = bubbleVC?.bubbleControl,
           OmniTranslateConfig.shared.isEnabledForCurrentApp,
           OmniTranslateConfig.shared.effectiveSettings().floatingBubbleEnabled,
           !isOverlayPresented,
           !hiddenForCurrentSession
        {
            ctrl.isHidden = false
            scheduleBubbleDim()
        }
    }

    private func resolveActiveSourceWindow() -> UIWindow? {
        if let k = attachedWindows.allObjects.first(where: { $0.isKeyWindow && !$0.isHidden }) {
            return k
        }
        if let s = sourceWindow, !s.isHidden {
            return s
        }
        if let first = attachedWindows.allObjects.first(where: { !$0.isHidden }) {
            return first
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            for win in ws.windows where win.windowLevel == .normal && !win.isHidden {
                let clsName = NSStringFromClass(type(of: win))
                if !clsName.contains("OmniTranslate") && !clsName.contains("RealtimeGame") && !clsName.contains("TextEffects") {
                    return win
                }
            }
        }
        return nil
    }

    private func syncGestures(on window: UIWindow) {
        let enabled = OmniTranslateConfig.shared.isEnabledForCurrentApp
        let settings = OmniTranslateConfig.shared.effectiveSettings()
        let wantTwoFinger = enabled && settings.twoFingerLongPressEnabled
        let wantThreeFinger = enabled && settings.threeFingerTapEnabled
        let wantStatusTap = enabled && settings.statusBarDoubleTapEnabled

        let existingTwo = (window.gestureRecognizers ?? []).filter { $0.name == "OTTwoFingerHold" }
        let existingThree = (window.gestureRecognizers ?? []).filter { $0.name == "OTThreeFingerTap" }
        let existingStatus = (window.gestureRecognizers ?? []).filter { $0.name == "OTStatusBarTap" }

        if wantTwoFinger && existingTwo.isEmpty {
            let g = UILongPressGestureRecognizer(target: self, action: #selector(handleTwoFingerLongPress(_:)))
            g.numberOfTouchesRequired = 2
            g.minimumPressDuration = 0.65
            g.allowableMovement = 12
            g.cancelsTouchesInView = false
            g.delaysTouchesBegan = false
            g.delaysTouchesEnded = false
            g.name = "OTTwoFingerHold"
            g.delegate = self
            window.addGestureRecognizer(g)
        } else if !wantTwoFinger {
            existingTwo.forEach { window.removeGestureRecognizer($0) }
        }

        if wantThreeFinger && existingThree.isEmpty {
            let g = UITapGestureRecognizer(target: self, action: #selector(handleThreeFingerTap(_:)))
            g.numberOfTouchesRequired = 3
            g.numberOfTapsRequired = 2
            g.cancelsTouchesInView = false
            g.delaysTouchesBegan = false
            g.delaysTouchesEnded = false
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
            g.delaysTouchesEnded = false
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
        let s = OmniTranslateConfig.shared.effectiveSettings()
        if gestureRecognizer.name == "OTThreeFingerTap" {
            return s.threeFingerTapEnabled
        }
        guard !isKeyboardVisible else { return false }
        if gestureRecognizer.name == "OTStatusBarTap" {
            guard s.statusBarDoubleTapEnabled, let win = gestureRecognizer.view as? UIWindow else { return false }
            let barHeight = win.windowScene?.statusBarManager?.statusBarFrame.height ?? 0
            // Never trigger on full-screen landscape/notchless games where the status bar is hidden
            guard barHeight > 12 else { return false }
            let loc = gestureRecognizer.location(in: win)
            guard loc.y <= barHeight else { return false }
            let hit = win.hitTest(loc, with: nil)
            return !Self.isInteractiveView(hit)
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

    // MARK: - Dedicated Pass-Through Floating Bubble Window

    private func syncFloatingBubble(in window: UIWindow) {
        let settings = OmniTranslateConfig.shared.effectiveSettings()
        guard OmniTranslateConfig.shared.isEnabledForCurrentApp,
              settings.floatingBubbleEnabled,
              !hiddenForCurrentSession
        else {
            removeBubble()
            return
        }

        sourceWindow = window

        if let existingWin = bubbleWindow, let vc = bubbleVC {
            if existingWin.windowScene !== window.windowScene, let scene = window.windowScene {
                existingWin.windowScene = scene
            }
            if existingWin.bounds.size != window.bounds.size {
                existingWin.frame = window.bounds
                vc.view.setNeedsLayout()
                vc.view.layoutIfNeeded()
                vc.repositionBubbleIfNeeded()
            }
            existingWin.isHidden = false
            vc.bubbleControl.isHidden = isOverlayPresented || isKeyboardVisible
            vc.updateRealtimeAppearance(isActive: RealtimeScreenTranslator.shared.isActive)
            return
        }

        removeBubble()

        let vc = OmniTranslateBubbleViewController()
        vc.onTap = { [weak self] in
            self?.handleBubbleTap()
        }
        vc.onLongPress = { [weak self] in
            self?.handleBubbleLongPress()
        }
        vc.onDragBegan = { [weak self] in
            self?.bubbleDimTimer?.invalidate()
        }
        vc.onDragEnded = { [weak self] in
            self?.scheduleBubbleDim()
        }

        let bWin: OmniTranslateBubbleWindow
        if let scene = window.windowScene {
            bWin = OmniTranslateBubbleWindow(windowScene: scene)
        } else {
            bWin = OmniTranslateBubbleWindow(frame: window.bounds)
        }
        bWin.frame = window.bounds
        bWin.backgroundColor = .clear
        bWin.isOpaque = false
        bWin.isUserInteractionEnabled = true
        bWin.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.statusBar.rawValue + 18)
        bWin.rootViewController = vc
        bWin.isHidden = false
        bWin.layoutIfNeeded()
        vc.updateRealtimeAppearance(isActive: RealtimeScreenTranslator.shared.isActive)

        bubbleWindow = bWin
        bubbleVC = vc
        scheduleBubbleDim()
    }

    private func removeBubble() {
        bubbleDimTimer?.invalidate()
        bubbleDimTimer = nil
        bubbleWindow?.isHidden = true
        bubbleWindow?.rootViewController = nil
        bubbleWindow = nil
        bubbleVC = nil
    }

    private func scheduleBubbleDim() {
        bubbleDimTimer?.invalidate()
        bubbleDimTimer = Timer.scheduledTimer(withTimeInterval: 3.4, repeats: false) { [weak self] _ in
            UIView.animate(withDuration: 0.25) {
                let isLive = RealtimeScreenTranslator.shared.isActive
                self?.bubbleVC?.bubbleControl.alpha = isLive ? 0.78 : 0.50
            }
        }
    }

    private func handleBubbleTap() {
        let now = Date()
        guard now.timeIntervalSince(lastBubbleTapAt) > 0.28 else { return }
        lastBubbleTapAt = now

        OmniTranslateConfig.shared.reloadIfNeeded(maxAge: 0.2)
        guard let window = resolveActiveSourceWindow() else { return }
        bubbleVC?.bubbleControl.alpha = 0.98
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        scheduleBubbleDim()

        let tapAction = OmniTranslateConfig.shared.effectiveSettings().tapBubbleAction
        if RealtimeScreenTranslator.shared.isActive {
            if RealtimeScreenTranslator.shared.isUIHiddenTemporarily {
                RealtimeScreenTranslator.shared.setTemporaryUIHidden(false)
                bubbleVC?.updateRealtimeAppearance(isActive: true)
            } else if tapAction == .menu {
                presentQuickMenu(in: window)
            } else {
                RealtimeScreenTranslator.shared.stop()
                bubbleVC?.updateRealtimeAppearance(isActive: false)
            }
            return
        }

        switch tapAction {
        case .realtime:
            RealtimeScreenTranslator.shared.start(in: window)
            bubbleVC?.updateRealtimeAppearance(isActive: true)
        case .ocr:
            presentPicker(in: window, forceFullOCR: true)
        case .region:
            presentRegionCapture(in: window)
        case .menu:
            presentQuickMenu(in: window)
        }
    }

    private func handleBubbleLongPress() {
        OmniTranslateConfig.shared.reloadIfNeeded(maxAge: 0.2)
        guard let window = resolveActiveSourceWindow() else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        bubbleVC?.bubbleControl.alpha = 0.98
        presentQuickMenu(in: window)
    }

    private func presentQuickMenu(in window: UIWindow) {
        OmniTranslateConfig.shared.reloadIfNeeded(maxAge: 0.2)
        guard let presenter = bubbleVC ?? topViewController(in: window) else { return }
        if presenter.presentedViewController != nil {
            presenter.dismiss(animated: false) { [weak self] in
                self?.presentQuickMenu(in: window)
            }
            return
        }

        let eff = OmniTranslateConfig.shared.effectiveSettings()
        let bid = Bundle.main.bundleIdentifier ?? ""
        let hasAppOverride = OmniTranslateConfig.shared.settings.appOverrides.contains {
            $0.bundleID.caseInsensitiveCompare(bid) == .orderedSame && $0.overrideCount > 0
        }
        let profTag = eff.activeProfile?.name ?? "Default"
        let modelTag = (eff.engineKind == .auto || eff.engineKind == .customAIProfile)
            ? "\(profTag): \(eff.model.isEmpty ? "Unset" : eff.model)"
            : eff.engineKind.shortName
        let ocrTag = (eff.ocrEngine.isSupportedOnCurrentIOS ? eff.ocrEngine : .appleAccurate).shortName
        let hiddenTag = RealtimeScreenTranslator.shared.isUIHiddenTemporarily ? " · UI Hidden" : ""
        let statusLine = "\(modelTag) · OCR: \(ocrTag) · → \(eff.defaultTargetLanguage) · \(hasAppOverride ? "App Override" : "Global")\(hiddenTag)"

        let sheet = UIAlertController(title: "OmniTranslate", message: statusLine, preferredStyle: .actionSheet)
        if RealtimeScreenTranslator.shared.isActive {
            let isHiddenUI = RealtimeScreenTranslator.shared.isUIHiddenTemporarily
            sheet.addAction(UIAlertAction(
                title: isHiddenUI ? "Show Realtime UI" : "Hide Realtime UI Temporarily",
                style: .default
            ) { _ in
                RealtimeScreenTranslator.shared.setTemporaryUIHidden(!isHiddenUI)
            })
            sheet.addAction(UIAlertAction(title: "Stop Auto Translate", style: .destructive) { [weak self] _ in
                RealtimeScreenTranslator.shared.stop()
                self?.bubbleVC?.updateRealtimeAppearance(isActive: false)
            })
        } else {
            sheet.addAction(UIAlertAction(title: "Start Auto Translate", style: .default) { [weak self] _ in
                RealtimeScreenTranslator.shared.start(in: window)
                self?.bubbleVC?.updateRealtimeAppearance(isActive: true)
            })
        }
        sheet.addAction(UIAlertAction(title: "Capture & Translate Region", style: .default) { [weak self] _ in
            self?.presentRegionCapture(in: window)
        })
        sheet.addAction(UIAlertAction(title: "Full-Screen OCR Menu", style: .default) { [weak self] _ in
            self?.presentPicker(in: window, forceFullOCR: true)
        })
        if InPlaceTextReplacementManager.shared.isShowingOverlay {
            sheet.addAction(UIAlertAction(title: "Revert Screen Text Overlay", style: .destructive) { _ in
                InPlaceTextReplacementManager.shared.clearAll()
            })
        }
        sheet.addAction(UIAlertAction(title: "Settings & AI Providers...", style: .default) { _ in
            RealtimeScreenTranslator.shared.openSettings(in: window)
        })
        let packCount = OfflineTranslationManager.shared.downloadedPacks.count
        sheet.addAction(UIAlertAction(title: "Offline Language Packs (\(packCount))...", style: .default) { _ in
            RealtimeScreenTranslator.shared.openOfflinePacks(in: window)
        })
        sheet.addAction(UIAlertAction(title: "Screen Tools (Regions / OCR Filter)...", style: .default) { [weak self] _ in
            self?.presentScreenToolsMenu(in: window, presenter: presenter)
        })
        sheet.addAction(UIAlertAction(title: "Hide / Disable Bubble...", style: .default) { [weak self] _ in
            self?.presentBubbleHideMenu(presenter: presenter)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))

        if let pop = sheet.popoverPresentationController, let ctrl = bubbleVC?.bubbleControl {
            pop.sourceView = ctrl
            pop.sourceRect = ctrl.bounds
        }
        presenter.present(sheet, animated: true)
    }

    private func presentScreenToolsMenu(in window: UIWindow, presenter: UIViewController) {
        let sub = UIAlertController(title: "Screen & OCR Tools", message: nil, preferredStyle: .actionSheet)
        sub.addAction(UIAlertAction(title: "Manage Watch / Exclude Regions", style: .default) { _ in
            RealtimeScreenTranslator.shared.openRegionManager(in: window)
        })
        sub.addAction(UIAlertAction(title: "Inspect OCR Sizes & Filter", style: .default) { _ in
            RealtimeScreenTranslator.shared.openOCRInspector(in: window)
        })
        sub.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sub.popoverPresentationController, let ctrl = bubbleVC?.bubbleControl {
            pop.sourceView = ctrl
            pop.sourceRect = ctrl.bounds
        }
        presenter.present(sub, animated: true)
    }

    private func presentBubbleHideMenu(presenter: UIViewController) {
        let sub = UIAlertController(title: "Bubble Visibility", message: nil, preferredStyle: .actionSheet)
        sub.addAction(UIAlertAction(title: "Hide Until App Relaunch", style: .default) { [weak self] _ in
            self?.hiddenForCurrentSession = true
            self?.removeBubble()
        })
        sub.addAction(UIAlertAction(title: "Disable Permanently in This App", style: .destructive) { [weak self] _ in
            _ = OmniTranslateConfig.shared.toggleCurrentAppDisabled()
            self?.removeBubble()
        })
        sub.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sub.popoverPresentationController, let ctrl = bubbleVC?.bubbleControl {
            pop.sourceView = ctrl
            pop.sourceRect = ctrl.bounds
        }
        presenter.present(sub, animated: true)
    }

    // MARK: - Presenters

    func presentRegionCapture(in window: UIWindow) {
        OmniTranslateConfig.shared.reloadIfNeeded(maxAge: 0.2)
        guard !isOverlayPresented else { return }
        isOverlayPresented = true
        bubbleVC?.bubbleControl.isHidden = true

        let snapshot = ScreenTextScanner.captureSnapshot(of: window)
        let cropVC = ScreenRegionCropViewController(sourceWindow: window, snapshot: snapshot) { [weak self] in
            guard let self else { return }
            self.isOverlayPresented = false
            self.restoreBubbleAfterOverlay()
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
        OmniTranslateConfig.shared.reloadIfNeeded(maxAge: 0.2)
        guard !isOverlayPresented else { return }
        isOverlayPresented = true
        bubbleVC?.bubbleControl.isHidden = true

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let snapshot = ScreenTextScanner.captureSnapshot(of: window)

        if forceFullOCR, let snapshot {
            ScreenTextScanner.recognizeText(
                in: snapshot,
                windowBounds: window.bounds,
                regionInWindow: nil,
                preferredLanguages: OmniTranslateConfig.shared.effectiveSettings().ocrPreferredLanguages,
                ocrEngine: OmniTranslateConfig.shared.effectiveSettings().ocrEngine,
                sourceWindow: window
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
                    preferredLanguages: OmniTranslateConfig.shared.effectiveSettings().ocrPreferredLanguages,
                    ocrEngine: OmniTranslateConfig.shared.effectiveSettings().ocrEngine,
                    sourceWindow: window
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
            self.restoreBubbleAfterOverlay()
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

    private func restoreBubbleAfterOverlay() {
        if let ctrl = bubbleVC?.bubbleControl,
           OmniTranslateConfig.shared.isEnabledForCurrentApp,
           OmniTranslateConfig.shared.effectiveSettings().floatingBubbleEnabled,
           !hiddenForCurrentSession,
           !isKeyboardVisible
        {
            ctrl.isHidden = false
            scheduleBubbleDim()
        }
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

private final class OmniTranslateBubbleWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        if let vc = rootViewController as? OmniTranslateBubbleViewController {
            if let presented = vc.presentedViewController, !presented.isBeingDismissed {
                return hit
            }
            if hit === self || hit === vc.view || hit.isHidden || hit.alpha < 0.02 {
                return nil
            }
        }
        return hit
    }
}

private final class OmniTranslateBubbleControl: UIControl {
    let iconView = UIImageView()
    let liveDot = UIView()
    private let bgLayer = CAGradientLayer()

    var onTap: (() -> Void)?
    var onLongPress: (() -> Void)?
    var onDragBegan: (() -> Void)?
    var onDragMoved: ((CGPoint) -> Void)?
    var onDragEnded: (() -> Void)?

    private var touchStartInSuperview: CGPoint = .zero
    private var startCenter: CGPoint = .zero
    private var isDragging = false
    var isActivelyDragging: Bool { isDragging }
    private var didTriggerLongPress = false
    private var holdTimer: Timer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = true
        isMultipleTouchEnabled = false
        backgroundColor = .clear
        layer.cornerRadius = 22
        layer.borderWidth = 1.3
        layer.borderColor = UIColor.systemCyan.withAlphaComponent(0.75).cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.36
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 3)

        bgLayer.colors = [
            UIColor(red: 0.06, green: 0.13, blue: 0.22, alpha: 0.94).cgColor,
            UIColor(red: 0.05, green: 0.22, blue: 0.32, alpha: 0.94).cgColor,
        ]
        bgLayer.startPoint = CGPoint(x: 0.0, y: 0.0)
        bgLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        bgLayer.cornerRadius = 22
        bgLayer.frame = bounds
        layer.insertSublayer(bgLayer, at: 0)

        let iconCfg = UIImage.SymbolConfiguration(pointSize: 17, weight: .bold)
        iconView.image = UIImage(systemName: "character.bubble.fill", withConfiguration: iconCfg)
        iconView.tintColor = .systemCyan
        iconView.contentMode = .scaleAspectFit
        iconView.isUserInteractionEnabled = false
        iconView.frame = bounds.insetBy(dx: 10, dy: 10)
        iconView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(iconView)

        liveDot.frame = CGRect(x: bounds.width - 11, y: 3, width: 9, height: 9)
        liveDot.autoresizingMask = [.flexibleLeftMargin, .flexibleBottomMargin]
        liveDot.layer.cornerRadius = 4.5
        liveDot.backgroundColor = .systemGreen
        liveDot.layer.borderColor = UIColor.white.cgColor
        liveDot.layer.borderWidth = 1.2
        liveDot.isHidden = true
        liveDot.isUserInteractionEnabled = false
        addSubview(liveDot)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        holdTimer?.invalidate()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bgLayer.frame = bounds
        let r = bounds.height * 0.5
        bgLayer.cornerRadius = r
        layer.cornerRadius = r
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: r).cgPath
        CATransaction.commit()
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -2, dy: -2).contains(point)
    }

    func setRealtimeActive(_ active: Bool, isHiddenTemporarily: Bool = false) {
        liveDot.isHidden = !active
        liveDot.layer.removeAnimation(forKey: "otPulse")
        if active && !isHiddenTemporarily {
            liveDot.backgroundColor = .systemGreen
            let pulse = CABasicAnimation(keyPath: "transform.scale")
            pulse.fromValue = 0.88
            pulse.toValue = 1.22
            pulse.duration = 0.9
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            liveDot.layer.add(pulse, forKey: "otPulse")
            bgLayer.colors = [
                UIColor(red: 0.05, green: 0.18, blue: 0.16, alpha: 0.96).cgColor,
                UIColor(red: 0.06, green: 0.28, blue: 0.24, alpha: 0.96).cgColor,
            ]
            iconView.tintColor = .systemGreen
            layer.borderColor = UIColor.systemGreen.withAlphaComponent(0.85).cgColor
            alpha = 0.96
        } else if active && isHiddenTemporarily {
            liveDot.backgroundColor = .systemOrange
            bgLayer.colors = [
                UIColor(red: 0.08, green: 0.11, blue: 0.18, alpha: 0.88).cgColor,
                UIColor(red: 0.10, green: 0.14, blue: 0.22, alpha: 0.88).cgColor,
            ]
            iconView.tintColor = UIColor.white.withAlphaComponent(0.75)
            layer.borderColor = UIColor.systemOrange.withAlphaComponent(0.65).cgColor
            alpha = 0.72
        } else {
            liveDot.backgroundColor = .systemGreen
            bgLayer.colors = [
                UIColor(red: 0.06, green: 0.13, blue: 0.22, alpha: 0.94).cgColor,
                UIColor(red: 0.05, green: 0.22, blue: 0.32, alpha: 0.94).cgColor,
            ]
            iconView.tintColor = .systemCyan
            layer.borderColor = UIColor.systemCyan.withAlphaComponent(0.85).cgColor
            alpha = 0.90
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        guard let touch = touches.first, let container = superview else { return }
        touchStartInSuperview = touch.location(in: container)
        startCenter = center
        isDragging = false
        didTriggerLongPress = false

        UIView.animate(withDuration: 0.1) {
            self.transform = CGAffineTransform(scaleX: 0.93, y: 0.93)
            self.alpha = 0.98
        }

        holdTimer?.invalidate()
        holdTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            guard let self, !self.isDragging else { return }
            self.didTriggerLongPress = true
            UIView.animate(withDuration: 0.12) { self.transform = .identity }
            self.onLongPress?()
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesMoved(touches, with: event)
        guard let touch = touches.first, let container = superview, !didTriggerLongPress else { return }
        let current = touch.location(in: container)
        let dx = current.x - touchStartInSuperview.x
        let dy = current.y - touchStartInSuperview.y
        if !isDragging && hypot(dx, dy) >= 10 {
            isDragging = true
            holdTimer?.invalidate()
            holdTimer = nil
            onDragBegan?()
        }
        if isDragging {
            onDragMoved?(CGPoint(x: startCenter.x + dx, y: startCenter.y + dy))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        holdTimer?.invalidate()
        holdTimer = nil
        UIView.animate(withDuration: 0.12) { self.transform = .identity }

        if isDragging {
            isDragging = false
            onDragEnded?()
        } else if !didTriggerLongPress {
            onTap?()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        holdTimer?.invalidate()
        holdTimer = nil
        UIView.animate(withDuration: 0.12) { self.transform = .identity }
        if isDragging {
            isDragging = false
            onDragEnded?()
        }
    }
}

private final class OmniTranslateBubbleViewController: UIViewController {
    private static let bubbleIsLeftKey = "OmniTranslateBubbleIsLeft"
    private static let bubbleYRatioKey = "OmniTranslateBubbleYRatio"

    let bubbleControl = OmniTranslateBubbleControl(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
    var onTap: (() -> Void)?
    var onLongPress: (() -> Void)?
    var onDragBegan: (() -> Void)?
    var onDragEnded: (() -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        bubbleControl.tag = 0x4F544255
        bubbleControl.frame = initialBubbleFrame()

        bubbleControl.onTap = { [weak self] in
            self?.onTap?()
        }
        bubbleControl.onLongPress = { [weak self] in
            self?.onLongPress?()
        }
        bubbleControl.onDragBegan = { [weak self] in
            self?.onDragBegan?()
        }
        bubbleControl.onDragMoved = { [weak self] proposedCenter in
            self?.moveBubble(to: proposedCenter)
        }
        bubbleControl.onDragEnded = { [weak self] in
            self?.snapBubbleToEdge()
        }

        view.addSubview(bubbleControl)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        repositionBubbleIfNeeded()
    }

    func updateRealtimeAppearance(isActive: Bool) {
        bubbleControl.setRealtimeActive(
            isActive,
            isHiddenTemporarily: isActive && RealtimeScreenTranslator.shared.isUIHiddenTemporarily
        )
    }

    func repositionBubbleIfNeeded() {
        guard view.bounds.width > 0, view.bounds.height > 0, !bubbleControl.isActivelyDragging else { return }
        if bubbleControl.frame.width < 10 {
            bubbleControl.frame = initialBubbleFrame()
            return
        }
        let safe = view.safeAreaInsets
        let isLeft = UserDefaults.standard.bool(forKey: Self.bubbleIsLeftKey)
        let savedRatio = UserDefaults.standard.object(forKey: Self.bubbleYRatioKey) as? Double ?? 0.54
        let size = bubbleControl.bounds.width
        let x = isLeft ? max(8, safe.left + 8) : (view.bounds.width - max(8, safe.right + 8) - size)
        let minY = max(56, safe.top + 14)
        let maxY = max(minY + 40, view.bounds.height - safe.bottom - size - 24)
        let y = minY + CGFloat(max(0.0, min(1.0, savedRatio))) * (maxY - minY)
        bubbleControl.frame.origin = CGPoint(x: x, y: max(minY, min(maxY, y)))
    }

    private func initialBubbleFrame() -> CGRect {
        let size: CGFloat = 44
        let bounds = view.bounds
        let safe = view.safeAreaInsets
        let width = bounds.width > 20 ? bounds.width : UIScreen.main.bounds.width
        let height = bounds.height > 20 ? bounds.height : UIScreen.main.bounds.height
        let isLeft = UserDefaults.standard.bool(forKey: Self.bubbleIsLeftKey)
        let savedRatio = UserDefaults.standard.object(forKey: Self.bubbleYRatioKey) as? Double ?? 0.54
        let minY = max(56, safe.top + 14)
        let maxY = max(minY + 40, height - safe.bottom - size - 24)
        let y = minY + CGFloat(max(0.0, min(1.0, savedRatio))) * (maxY - minY)
        let x = isLeft ? max(8, safe.left + 8) : (width - max(8, safe.right + 8) - size)
        return CGRect(x: x, y: y, width: size, height: size)
    }

    private func moveBubble(to proposedCenter: CGPoint) {
        let bounds = view.bounds
        let safe = view.safeAreaInsets
        let halfW = bubbleControl.bounds.width / 2
        let halfH = bubbleControl.bounds.height / 2
        let cx = max(halfW + 6, min(bounds.width - halfW - 6, proposedCenter.x))
        let cy = max(safe.top + halfH + 8, min(bounds.height - safe.bottom - halfH - 8, proposedCenter.y))
        bubbleControl.center = CGPoint(x: cx, y: cy)
    }

    private func snapBubbleToEdge() {
        let bounds = view.bounds
        let safe = view.safeAreaInsets
        let snapLeft = bubbleControl.center.x < bounds.midX
        let targetX = snapLeft ? max(8, safe.left + 8) : (bounds.width - max(8, safe.right + 8) - bubbleControl.bounds.width)
        let minY = max(56, safe.top + 14)
        let maxY = max(minY + 40, bounds.height - safe.bottom - bubbleControl.bounds.height - 24)
        let clampedY = max(minY, min(maxY, bubbleControl.frame.origin.y))
        let ratio = Double((clampedY - minY) / max(1, maxY - minY))

        UserDefaults.standard.set(snapLeft, forKey: Self.bubbleIsLeftKey)
        UserDefaults.standard.set(ratio, forKey: Self.bubbleYRatioKey)

        UIView.animate(withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.80, initialSpringVelocity: 0.4) {
            self.bubbleControl.frame.origin = CGPoint(x: targetX, y: clampedY)
        } completion: { _ in
            self.onDragEnded?()
        }
    }
}
