import Foundation
import PikiProtocol
#if PIKI_SDK_BUILD
import UIKit
#else
import PikiUIKit
#endif

// MARK: - SFSafariViewControllerDelegate

@MainActor
public protocol SFSafariViewControllerDelegate: NSObjectProtocol {
    func safariViewControllerDidFinish(_ controller: SFSafariViewController)
    func safariViewController(_ controller: SFSafariViewController, didCompleteInitialLoad didLoadSuccessfully: Bool)
    func safariViewController(_ controller: SFSafariViewController, initialLoadDidRedirectTo URL: URL)
}

public extension SFSafariViewControllerDelegate {
    func safariViewControllerDidFinish(_ controller: SFSafariViewController) {}
    func safariViewController(_ controller: SFSafariViewController, didCompleteInitialLoad didLoadSuccessfully: Bool) {}
    func safariViewController(_ controller: SFSafariViewController, initialLoadDidRedirectTo URL: URL) {}
}

// MARK: - SFSafariViewController

@MainActor
open class SFSafariViewController: UIViewController {
    open class Configuration: NSObject, @unchecked Sendable {
        open var entersReaderIfAvailable: Bool = false
        open var barCollapsingEnabled: Bool = true

        public override init() {
            super.init()
        }
    }

    public enum DismissButtonStyle: Int, Sendable, Hashable {
        case done = 0
        case close = 1
        case cancel = 2
    }

    public let url: URL
    public let configuration: Configuration
    open weak var delegate: (any SFSafariViewControllerDelegate)?
    open var preferredBarTintColor: UIColor?
    open var preferredControlTintColor: UIColor?
    open var dismissButtonStyle: DismissButtonStyle = .done

    public init(url URL: URL, configuration: Configuration = Configuration()) {
        self.url = URL
        self.configuration = configuration
        super.init(nibName: nil, bundle: nil)
    }

    public required init?(coder: NSCoder) {
        self.url = URL(string: "about:blank")!
        self.configuration = Configuration()
        super.init(coder: coder)
    }
}
