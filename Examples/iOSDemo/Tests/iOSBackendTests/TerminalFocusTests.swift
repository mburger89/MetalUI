#if os(iOS)
import Testing
import MetalUI
import MetalUIPlatform
import MetalUITerminal
import MetalUITerminalUI
import UIKit
@testable import MetalUIUIKit

// iOS stage 2 gaps (`UT-N`, record 518): a focused terminal claims the keyboard's focus the way a text field does, so XCUITest's
// `typeText` and VoiceOver find it. The whole path: a real `UIKitWindow`, a `TerminalView`, a tap, the bridge's elements.

private let phone = CGSize(width: 390, height: 844)

@MainActor private func draw(_ rig: UIKitTestSupport.AppRig, frames: Int = 6) {
    for _ in 0..<frames {
        rig.window.setNeedsRedraw()
        rig.window.drawFrameIfNeeded()
    }
}

@MainActor private func terminalElement(_ host: UIView) -> UIKitAccessibilityElement? {
    func find(_ objects: [Any]) -> UIKitAccessibilityElement? {
        for case let element as UIKitAccessibilityElement in objects {
            if element.accessibilityLabel == "Test terminal" { return element }
            if let found = find(element.accessibilityElements ?? []) { return found }
        }
        return nil
    }
    return find(host.accessibilityElements ?? [])
}

@Suite @MainActor struct TerminalFocusTests {
    /// **A focused terminal says it is editing (`UT-N`).** The terminal takes the focus when the window opens (as in the demo) and its
    /// text area element carries `UIAccessibilityTraitIsEditing`, as a focused text field does (`UT-M`), so XCUITest's `typeText` finds the
    /// keyboard's owner. The same element is not editing while another element has the focus (`theFocusedTextFieldCarriesTheEditingTrait`
    /// and the root test `aFocusedTerminalIsTheTreesFocusOnATextHostOnly`). Mutation: `Window.adoptFocusedChildNode` removed (the
    /// expectation fails: the tree's focus was nil and the element never editing).
    @Test func aFocusedTerminalCarriesTheEditingTrait() throws {
        let source = TerminalSnapshotSource(emulator: TerminalEmulator(cols: 40, rows: 20), queue: .main)
        let rig = try UIKitTestSupport.app(points: phone, scale: 2) {
            VStack(spacing: Pixels(0)) {
                TerminalView(snapshotSource: source, theme: .xterm, accessibilityLabel: "Test terminal",
                             onInput: { _ in }, onResize: { _ in }, onLink: { _ in nil })
                    .frame(height: Pixels(300))
            }
        }
        let host = rig.uikit.hostView
        _ = host.accessibilityElements   // the first read activates the bridge
        draw(rig)
        let after = try #require(terminalElement(host), "the terminal's text area is an element")
        #expect(after.accessibilityTraits.contains(UIKitAccessibilityElement.isEditingTrait), "the focused terminal is editing")
    }
}
#endif
