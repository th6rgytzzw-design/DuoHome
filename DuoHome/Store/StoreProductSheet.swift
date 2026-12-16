import StoreKit
import UIKit

/// Apple's own App Store sheet, inside DuoHome: a Store game's Get. Buying or downloading
/// happens there, in Apple's screen, so it needs touch; B on the controller closes it.
@MainActor
final class StoreProductSheet: NSObject, ObservableObject, SKStoreProductViewControllerDelegate {
    static let shared = StoreProductSheet()

    @Published private(set) var isOpen = false
    private weak var controller: SKStoreProductViewController?

    /// The sheet is on screen. Read from the sheet itself, so a sheet closed some other way (a
    /// swipe down) never leaves the controller ignored.
    var isShowing: Bool {
        guard isOpen else { return false }
        guard let controller, controller.presentingViewController != nil else {
            isOpen = false
            return false
        }
        return true
    }

    /// Shows the game's App Store sheet. Returns false if there was nothing to show it from.
    @discardableResult
    func present(trackID: Int) -> Bool {
        guard !isShowing, let top = Self.topViewController() else { return false }
        let sheet = SKStoreProductViewController()
        sheet.delegate = self
        controller = sheet
        isOpen = true
        top.present(sheet, animated: true)
        sheet.loadProduct(withParameters: [SKStoreProductParameterITunesItemIdentifier: NSNumber(value: trackID)]) { _, _ in }
        return true
    }

    func dismiss() {
        guard let controller else {
            isOpen = false
            return
        }
        controller.dismiss(animated: true) { [weak self] in
            Task { @MainActor in self?.isOpen = false }
        }
    }

    nonisolated func productViewControllerDidFinish(_ viewController: SKStoreProductViewController) {
        Task { @MainActor in
            viewController.dismiss(animated: true)
            self.isOpen = false
        }
    }

    private static func topViewController() -> UIViewController? {
        // The iPhone's own window, never a TV's (Phase 17b): Apple's sheet needs touch.
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.session.role == .windowApplication }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let window = scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}
