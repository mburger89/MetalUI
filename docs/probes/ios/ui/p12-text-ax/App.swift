// Probe IOS-P12 app: a UITextInput view inside a custom accessibility container, vended two ways (iOS stage 4, Task 8).
import SwiftUI
import UIKit

/// The UITextInput view. A UITextField subclass stands in for MetalUI's `UIKitTextInputView` (which adopts the protocol itself):
/// what is probed is how the system treats a `UITextInput` view that an `accessibilityElements` array hands out.
final class ProbeInput: UITextField {}

/// The container that owns the accessibility elements, as `UIKitHostView` does.
final class ProbeContainer: UIView {
    let mode: String
    let input = ProbeInput()
    private var stand: UIAccessibilityElement?
    private var before: UIAccessibilityElement?
    private var after: UIAccessibilityElement?

    init(mode: String) {
        self.mode = mode
        super.init(frame: .zero)
        backgroundColor = .white
        input.borderStyle = .none
        input.text = "hello"
        input.textColor = .clear   // MetalUI draws the text; the UITextInput view draws nothing
        addSubview(input)
        input.isAccessibilityElement = (mode == "a")
        if mode == "a" {
            input.accessibilityLabel = "Name"
            input.accessibilityHint = "Your name"
            input.accessibilityIdentifier = "name"
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        input.frame = CGRect(x: 20, y: 200, width: bounds.width - 40, height: 40)
    }

    private func element(_ label: String, _ rect: CGRect, traits: UIAccessibilityTraits) -> UIAccessibilityElement {
        let e = UIAccessibilityElement(accessibilityContainer: self)
        e.accessibilityLabel = label
        e.accessibilityFrameInContainerSpace = rect
        e.accessibilityTraits = traits
        return e
    }

    override var accessibilityElements: [Any]? {
        get {
            if before == nil {
                before = element("Before", CGRect(x: 20, y: 120, width: 200, height: 40), traits: .staticText)
                after = element("After", CGRect(x: 20, y: 300, width: 200, height: 40), traits: .button)
                if mode == "b" {
                    let s = element("Name", CGRect(x: 20, y: 200, width: bounds.width - 40, height: 40), traits: [])
                    s.accessibilityHint = "Your name"
                    s.accessibilityIdentifier = "name"
                    if #available(iOS 18.1, *) { s.accessibilityTextInputResponder = input }
                    stand = s
                }
            }
            let field: Any = mode == "a" ? input : stand!
            return [before!, field, after!]
        }
        set {}
    }
}

final class ProbeController: UIViewController {
    let mode = ProcessInfo.processInfo.environment["PROBE_MODE"] ?? "a"
    var container: ProbeContainer!
    override func loadView() { container = ProbeContainer(mode: mode); view = container }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        container.input.becomeFirstResponder()
        ProbeLog.write("P12 mode=\(mode) isFirstResponder=\(container.input.isFirstResponder) VO=\(UIAccessibility.isVoiceOverRunning)")
        let elements = container.accessibilityElements ?? []
        for e in elements {
            let o = e as AnyObject
            ProbeLog.write("P12 element \(type(of: o)) label=\((o as? NSObject)?.accessibilityLabel ?? "-") isAXElement=\((o as? NSObject)?.isAccessibilityElement ?? false) traits=\((o as? NSObject)?.accessibilityTraits.rawValue ?? 0)")
        }
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                ProbeLog.write("P12 text=\(self.container.input.text ?? "nil") sel=\(self.container.input.probeSelection.map { "\($0.0),\($0.1)" } ?? "-")")
            }
        }
    }
}

struct Rep: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> ProbeController { ProbeController() }
    func updateUIViewController(_ c: ProbeController, context: Context) {}
}

@main struct P12App: App {
    var body: some Scene { WindowGroup { Rep().ignoresSafeArea() } }
}
