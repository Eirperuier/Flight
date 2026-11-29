#if canImport(UIKit)
import ObjectiveC
import UIKit

/// A presentation that can leave the focus where it is (`keepsFocus`): whatever is being typed into keeps
/// its keyboard up as the presented page comes and goes. UIKit otherwise puts the focus away as it
/// presents and gives it back only once the page has gone. Fills its container; leaves what's under it.
open class FlightFocusPresentationController: UIPresentationController {
    /// Whatever has the focus keeps it as this comes and goes (`FlightFocus`).
    public nonisolated(unsafe) var keepsFocus = false

    public override init(presentedViewController: UIViewController, presenting presentingViewController: UIViewController?) {
        _ = FlightFocus.installed
        super.init(presentedViewController: presentedViewController, presenting: presentingViewController)
    }

    open override func containerViewWillLayoutSubviews() {
        super.containerViewWillLayoutSubviews()
        presentedView?.frame = frameOfPresentedViewInContainerView
    }
}

/// Presents a page over everything in a ``FlightFocusPresentationController``, as `.overFullScreen` does,
/// keeping the focus where it is when `keepsFocus`. Set as the page's `transitioningDelegate` with
/// `modalPresentationStyle = .custom`, and kept: UIKit holds it weakly.
public final class FlightFocusPresenting: NSObject, UIViewControllerTransitioningDelegate {
    public let keepsFocus: Bool

    public init(keepsFocus: Bool) {
        self.keepsFocus = keepsFocus
    }

    public func presentationController(forPresented presented: UIViewController, presenting: UIViewController?, source: UIViewController) -> UIPresentationController? {
        let presentation = FlightFocusPresentationController(presentedViewController: presented, presenting: presenting)
        presentation.keepsFocus = keepsFocus
        return presentation
    }
}

/// UIKit asks a presentation whether to put the focus away as it presents and give it back once it has
/// gone (`_shouldPreserveFirstResponder`, `_shouldRestoreFirstResponder`): one that keeps the focus says
/// no. Private names kept encoded, found once, each one's type checked before it's answered for; gone or
/// changed, UIKit's own answer stands.
@MainActor
enum FlightFocus {
    private typealias Ask = @convention(c) (AnyObject, Selector) -> Bool
    private static let names = ["X3Nob3VsZFByZXNlcnZlRmlyc3RSZXNwb25kZXI=", "X3Nob3VsZFJlc3RvcmVGaXJzdFJlc3BvbmRlcg=="]

    static let installed: Bool = {
        var any = false
        for encoded in names {
            guard let name = Data(base64Encoded: encoded).flatMap({ String(data: $0, encoding: .utf8) }) else { continue }
            let selector = NSSelectorFromString(name)
            guard let inherited = class_getInstanceMethod(UIPresentationController.self, selector),
                  let types = method_getTypeEncoding(inherited), String(cString: types) == "B16@0:8" else { continue }
            let original = unsafeBitCast(method_getImplementation(inherited), to: Ask.self)
            let answer: @convention(block) (AnyObject) -> Bool = { presentation in
                // Asked on the main thread, where it's set before presenting.
                let keeps = (presentation as? FlightFocusPresentationController)?.keepsFocus == true
                return keeps ? false : original(presentation, selector)
            }
            any = class_addMethod(FlightFocusPresentationController.self, selector, imp_implementationWithBlock(answer), types) || any
        }
        return any
    }()
}
#endif
