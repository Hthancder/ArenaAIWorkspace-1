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
        if sourceWindow == nil || window.isKeyWindow {
            sourceWindow = window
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
            if let keyWin = self.resolveActiveSourceWindow() {
                self.syncFloatingBubble(in: keyWin)
            } else if !settings.floatingBubbleEnabled {
                self.removeBubble()
            }
        }
    }

    @objc private func handleKeyboardWillShow() {
        isKeyboardVisible = true
        bubbleVC?.bubbleButton.isHidden = true
    }

    @objc private func handleKeyboardWillHide() {
        isKeyboardVisible = false
        if let btn = bubbleVC?.bubbleButton,
           OmniTranslateConfig.shared.isEnabledForCurrentApp,
           OmniTranslateConfig.shared.settings.floatingBubbleEnabled,
           !isOverlayPresented,
           !hiddenForCurrentSession
        {
            btn.isHidden = false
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

    // MARK: - Dedicated Pass-Through Floating Bubble Window

    private func syncFloatingBubble(in window: UIWindow) {
        guard OmniTranslateConfig.shared.isEnabledForCurrentApp,
              OmniTranslateConfig.shared.settings.floatingBubbleEnabled,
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
                vc.repositionBubbleIfNeeded()
            }
            existingWin.isHidden = false
            vc.bubbleButton.isHidden = isOverlayPresented || isKeyboardVisible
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
        bWin.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.statusBar.rawValue + 18)
        bWin.rootViewController = vc
        bWin.isHidden = false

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
        bubbleDimTimer = Timer.scheduledTimer(withTimeInterval: 3.2, repeats: false) { [weak self] _ in
            UIView.animate(withDuration: 0.28) {
                self?.bubbleVC?.bubbleButton.alpha = 0.42
            }
        }
    }

    private func handleBubbleTap() {
        let now = Date()
        guard now.timeIntervalSince(lastBubbleTapAt) > 0.25 else { return }
        lastBubbleTapAt = now

        guard let window = resolveActiveSourceWindow() else { return }
        bubbleVC?.bubbleButton.alpha = 0.96
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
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

    private func handleBubbleLongPress() {
        guard let window = resolveActiveSourceWindow() else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        bubbleVC?.bubbleButton.alpha = 0.96
        presentQuickMenu(in: window)
    }

    private func presentQuickMenu(in window: UIWindow) {
        guard let presenter = bubbleVC ?? topViewController(in: window) else { return }
        if presenter.presentedViewController != nil {
            presenter.dismiss(animated: false)
        }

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
        sheet.addAction(UIAlertAction(title: "Inspect OCR Sizes & Filter", style: .default) { _ in
            RealtimeScreenTranslator.shared.openOCRInspector(in: window)
        })
        sheet.addAction(UIAlertAction(title: "Manage Watch / Exclude Regions", style: .default) { _ in
            RealtimeScreenTranslator.shared.openRegionManager(in: window)
        })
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

        if let pop = sheet.popoverPresentationController, let btn = bubbleVC?.bubbleButton {
            pop.sourceView = btn
            pop.sourceRect = btn.bounds
        }
        presenter.present(sheet, animated: true)
    }

    // MARK: - Presenters

    func presentRegionCapture(in window: UIWindow) {
        guard !isOverlayPresented else { return }
        isOverlayPresented = true
        bubbleVC?.bubbleButton.isHidden = true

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
        guard !isOverlayPresented else { return }
        isOverlayPresented = true
        bubbleVC?.bubbleButton.isHidden = true

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let snapshot = ScreenTextScanner.captureSnapshot(of: window)

        if forceFullOCR, let snapshot {
            ScreenTextScanner.recognizeText(
                in: snapshot,
                windowBounds: window.bounds,
                regionInWindow: nil,
                preferredLanguages: OmniTranslateConfig.shared.effectiveSettings().ocrPreferredLanguages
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
                    preferredLanguages: OmniTranslateConfig.shared.effectiveSettings().ocrPreferredLanguages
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
        if let btn = bubbleVC?.bubbleButton,
           OmniTranslateConfig.shared.isEnabledForCurrentApp,
           OmniTranslateConfig.shared.settings.floatingBubbleEnabled,
           !hiddenForCurrentSession,
           !isKeyboardVisible
        {
            btn.isHidden = false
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
        if let vc = rootViewController as? OmniTranslateBubbleViewController {
            if vc.presentedViewController != nil {
                return super.hitTest(point, with: event)
            }
            let btn = vc.bubbleButton
            if !btn.isHidden && btn.alpha > 0.02 {
                let expanded = btn.frame.insetBy(dx: -8, dy: -8)
                if expanded.contains(point) {
                    return btn
                }
            }
            return nil
        }
        return nil
    }
}

private final class OmniTranslateBubbleViewController: UIViewController {
    private static let bubbleIsLeftKey = "OmniTranslateBubbleIsLeft"
    private static let bubbleYRatioKey = "OmniTranslateBubbleYRatio"

    let bubbleButton = UIButton(type: .custom)
    var onTap: (() -> Void)?
    var onLongPress: (() -> Void)?
    var onDragBegan: (() -> Void)?
    var onDragEnded: (() -> Void)?

    private var didMoveDuringPan = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        bubbleButton.tag = 0x4F544255
        bubbleButton.frame = initialBubbleFrame()
        bubbleButton.backgroundColor = UIColor(red: 0.04, green: 0.14, blue: 0.24, alpha: 0.90)
        bubbleButton.layer.cornerRadius = 21
        bubbleButton.layer.borderWidth = 1.2
        bubbleButton.layer.borderColor = UIColor.systemTeal.withAlphaComponent(0.82).cgColor
        bubbleButton.layer.shadowColor = UIColor.black.cgColor
        bubbleButton.layer.shadowOpacity = 0.28
        bubbleButton.layer.shadowRadius = 6
        bubbleButton.layer.shadowOffset = CGSize(width: 0, height: 2)

        let iconCfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .bold)
        bubbleButton.setImage(UIImage(systemName: "character.bubble.fill", withConfiguration: iconCfg), for: .normal)
        bubbleButton.tintColor = .systemTeal
        bubbleButton.alpha = 0.92
        bubbleButton.isUserInteractionEnabled = true

        bubbleButton.addTarget(self, action: #selector(handleTouchUp), for: .touchUpInside)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTapGesture))
        tap.cancelsTouchesInView = false
        bubbleButton.addGestureRecognizer(tap)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        bubbleButton.addGestureRecognizer(pan)

        let hold = UILongPressGestureRecognizer(target: self, action: #selector(handleHold(_:)))
        hold.minimumPressDuration = 0.42
        bubbleButton.addGestureRecognizer(hold)

        view.addSubview(bubbleButton)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        repositionBubbleIfNeeded()
    }

    func repositionBubbleIfNeeded() {
        guard view.bounds.width > 0, view.bounds.height > 0 else { return }
        if bubbleButton.frame.width < 10 {
            bubbleButton.frame = initialBubbleFrame()
            return
        }
        let safe = view.safeAreaInsets
        let isLeft = UserDefaults.standard.bool(forKey: Self.bubbleIsLeftKey)
        let size = bubbleButton.bounds.width
        let x = isLeft ? max(8, safe.left + 8) : (view.bounds.width - max(8, safe.right + 8) - size)
        let minY = max(60, safe.top + 16)
        let maxY = max(minY + 40, view.bounds.height - safe.bottom - size - 24)
        let clampedY = max(minY, min(maxY, bubbleButton.frame.origin.y))
        bubbleButton.frame.origin = CGPoint(x: x, y: clampedY)
    }

    private func initialBubbleFrame() -> CGRect {
        let size: CGFloat = 42
        let bounds = view.bounds
        let safe = view.safeAreaInsets
        let isLeft = UserDefaults.standard.bool(forKey: Self.bubbleIsLeftKey)
        let savedRatio = UserDefaults.standard.object(forKey: Self.bubbleYRatioKey) as? Double ?? 0.56
        let minY = max(60, safe.top + 16)
        let maxY = max(minY + 40, bounds.height - safe.bottom - size - 24)
        let y = minY + CGFloat(max(0.0, min(1.0, savedRatio))) * (maxY - minY)
        let x = isLeft ? max(8, safe.left + 8) : (bounds.width - max(8, safe.right + 8) - size)
        return CGRect(x: x, y: y, width: size, height: size)
    }

    @objc private func handleTouchUp() {
        guard !didMoveDuringPan else { return }
        onTap?()
    }

    @objc private func handleTapGesture() {
        onTap?()
    }

    @objc private func handleHold(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        onLongPress?()
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let bounds = view.bounds
        let safe = view.safeAreaInsets

        switch gesture.state {
        case .began:
            didMoveDuringPan = false
            onDragBegan?()
            bubbleButton.alpha = 0.96
        case .changed:
            let translation = gesture.translation(in: view)
            if abs(translation.x) > 2 || abs(translation.y) > 2 {
                didMoveDuringPan = true
            }
            gesture.setTranslation(.zero, in: view)
            var center = bubbleButton.center
            center.x = max(bubbleButton.bounds.width / 2 + 6, min(bounds.width - bubbleButton.bounds.width / 2 - 6, center.x + translation.x))
            center.y = max(safe.top + bubbleButton.bounds.height / 2 + 8, min(bounds.height - safe.bottom - bubbleButton.bounds.height / 2 - 8, center.y + translation.y))
            bubbleButton.center = center
        case .ended, .cancelled:
            let snapLeft = bubbleButton.center.x < bounds.midX
            let targetX = snapLeft ? max(8, safe.left + 8) : (bounds.width - max(8, safe.right + 8) - bubbleButton.bounds.width)
            let minY = max(60, safe.top + 16)
            let maxY = max(minY + 40, bounds.height - safe.bottom - bubbleButton.bounds.height - 24)
            let clampedY = max(minY, min(maxY, bubbleButton.frame.origin.y))
            let ratio = Double((clampedY - minY) / max(1, maxY - minY))

            UserDefaults.standard.set(snapLeft, forKey: Self.bubbleIsLeftKey)
            UserDefaults.standard.set(ratio, forKey: Self.bubbleYRatioKey)

            UIView.animate(withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.80, initialSpringVelocity: 0.4) {
                self.bubbleButton.frame.origin = CGPoint(x: targetX, y: clampedY)
            } completion: { _ in
                self.didMoveDuringPan = false
                self.onDragEnded?()
            }
        default:
            break
        }
    }
}
