// UIKit probe IOS-P12: how a UITextInput view is vended to accessibility, two ways (iOS stage 4, Task 8, 2026-12-17).
// Evidence for ruling UV-F (docs/superpowers/2026-12-17-ios-voiceover-decisions.md): (a) the UITextInput view is the element
// in the container's `accessibilityElements`, (b) our own UIAccessibilityElement is, and it names the view through
// `accessibilityTextInputResponder` (iOS 18.1 and later; the view itself is no element).
//
// HOW TO RUN: docs/probes/ios/run-ui-probe.sh docs/probes/ios/ui/p12-text-ax <simulator UDID>
//   The app builds one container with three accessibility elements (a label "Before", the Name field, a button "After") and
//   makes the Name field first responder. PROBE_MODE=a|b (the test runs both) picks the arm. The test reads the XCUITest tree,
//   the element's type, value and keyboard focus, calls `typeText("abc")`, and runs `performAccessibilityAudit`. Run twice,
//   identical (the output below is the second run with the hex addresses removed).
//
// WHAT COULD NOT BE MEASURED: VoiceOver does not run in the Simulator's own process in a way a test can drive (its focus and
//   rotor are not observable from XCUITest), so character, word and line movement and the edit rotor were NOT compared. The
//   comparison below is what the system, XCUITest and UIAccessibility report about each arm.
//
// FINDINGS (iPhone Air, iOS 27.2, Xcode 27.3):
// - Both arms put one element named "Name" with the identifier, label and hint in the tree between "Before" and "After", in
//   order, with the keyboard up; `typeText("abc")` typed into the field in both ("hello" became "helloabc"); the audit
//   (sufficientElementDescription, hitRegion, trait, elementDetection) reported nothing in both.
// - (a) XCUITest reports the element as a TextField (the type of the UITextField the probe's view is), with value and
//   "Keyboard Focused"; the traits read 0x240000 (text entry and is-editing, the system's own for a focused field).
// - (b) XCUITest reports the element as a TextView whatever the responder is (it is a UITextField here), value and
//   "Keyboard Focused" read through the responder; the traits read 0x802000240000 (the same plus a bit of the system's that no
//   header names), which the system added when `accessibilityTextInputResponder` was set. A single-line field is therefore
//   reported as a text view: the element type is wrong for it.
// - (b) needs iOS 18.1: on 18.0 the property does not exist, so the field would be an element with no text navigation at all.
// - Neither arm failed anything observable. VERDICT: (a), the view as the element: it is what UIKit's own fields are, reports
//   its own type, needs no availability guard and leaves nothing to a version. VoiceOver's text movement is the one thing not
//   measured; it is a human check (IOSVO11).
//
// OUTPUT (second run, addresses removed):
// P12 mode=a ... element ProbeInput label=Name isAXElement=true traits=2359296
// P12 a exists=true type=49 textFields=1 textViews=0 secure=0
// P12 a label=Name value=hello hasKeyboardFocus=1 hasFocus=false
// P12 a tree: TextField, , {{20.0, 200.0}, {380.0, 40.0}}, identifier: 'name', label: 'Name', value: hello, Keyboard Focused
// P12 a typed ok value=helloabc
// P12 a audit: no issues
// P12 mode=b ... element UIAccessibilityElement label=Name isAXElement=true traits=140874929668096
// P12 b exists=true type=52 textFields=0 textViews=1 secure=0
// P12 b label=Name value=hello hasKeyboardFocus=1 hasFocus=false
// P12 b tree: TextView, , {{20.0, 200.0}, {380.0, 40.0}}, identifier: 'name', label: 'Name', value: hello, Keyboard Focused
// P12 b typed ok value=helloabc
// P12 b audit: no issues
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
