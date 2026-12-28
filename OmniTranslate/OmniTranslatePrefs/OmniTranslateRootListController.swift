import SwiftUI
import UIKit

final class OmniTranslateHostingController: UIHostingController<OmniTranslatePrefsView> {
    init() {
        super.init(rootView: OmniTranslatePrefsView())
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

@objc(OmniTranslateRootListController)
final class OmniTranslateRootListController: PSListController {
    override func viewDidLoad() {
        super.viewDidLoad()

        OmniTranslateConfig.registerSharedJSONPath(Bundle.ot_jbrootSharedJSONPath())

        navigationItem.title = "OmniTranslate"
        navigationItem.largeTitleDisplayMode = .never

        let controller = OmniTranslateHostingController()
        addChild(controller)
        controller.view.frame = view.bounds
        controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        controller.view.translatesAutoresizingMaskIntoConstraints = true
        view.addSubview(controller.view)
        controller.didMove(toParent: self)
    }
}
