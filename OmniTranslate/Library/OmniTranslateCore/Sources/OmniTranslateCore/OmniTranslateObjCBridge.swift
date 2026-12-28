//
//  OmniTranslateObjCBridge.swift
//  OmniTranslateCore
//

import UIKit

@objc(OmniTranslateBridge)
public final class OmniTranslateBridge: NSObject {
    @objc(shared)
    public static let shared = OmniTranslateBridge()

    override private init() {
        super.init()
    }

    @objc(attachToWindow:)
    public func attach(to window: UIWindow) {
        OmniTranslateCoordinator.shared.attachIfNeeded(to: window)
    }

    @objc(attachToActiveWindows)
    public func attachToActiveWindows() {
        OmniTranslateCoordinator.shared.attachToActiveWindows()
    }

    @objc(handleShakeInWindow:)
    public func handleShake(in window: UIWindow) {
        OmniTranslateCoordinator.shared.handleShake(in: window)
    }

    @objc(registerSharedJSONPath:)
    public func registerSharedJSONPath(_ path: String) {
        OmniTranslateConfig.registerSharedJSONPath(path)
    }
}
