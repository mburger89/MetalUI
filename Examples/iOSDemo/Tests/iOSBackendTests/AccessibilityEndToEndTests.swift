#if os(iOS)
import Testing
import MetalUI
import MetalUIDemoContent
import MetalUIPlatform
import UIKit
@testable import MetalUIUIKit

// Task 6 (record 521): the whole path over a real `UIKitWindow` with a MetalUI `Window` and the default demo behind it. The system's
// signals are the real ones (no VoiceOver runs in these tests), the elements are read the way UIKit reads them.

private let phone = CGSize(width: 390, height: 844)

@MainActor private func draw(_ rig: UIKitTestSupport.AppRig, frames: Int = 6) {
    for _ in 0..<frames {
        rig.window.setNeedsRedraw()
        rig.window.drawFrameIfNeeded()
    }
}

/// A scroll of the wheel kind at a point, through the host view's input.
@MainActor private func scroll(_ rig: UIKitTestSupport.AppRig, by dy: Float) {
    let event = ScrollEvent(position: Point(x: Pixels(200), y: Pixels(600)), delta: Point(x: Pixels(0), y: Pixels(dy)))
    _ = rig.uikit.hostView.onInput?(.scrollWheel(event))
}

/// Every object under the host, depth first, with the container each reports; the walk stops at a repeat.
@MainActor private func walk(_ host: UIView) -> (all: [UIKitAccessibilityElement], parents: [ObjectIdentifier: AnyObject?], repeated: Bool) {
    var all: [UIKitAccessibilityElement] = []
    var parents: [ObjectIdentifier: AnyObject?] = [:]
    var repeated = false
    func visit(_ elements: [Any], parent: AnyObject) {
        for case let element as UIKitAccessibilityElement in elements {
            if parents[ObjectIdentifier(element)] != nil { repeated = true; continue }
            parents[ObjectIdentifier(element)] = element.accessibilityContainer
            all.append(element)
            if let children = element.accessibilityElements { visit(children, parent: element) }
        }
    }
    visit(host.accessibilityElements ?? [], parent: host)
    return (all, parents, repeated)
}

@Suite @MainActor struct AccessibilityEndToEndTests {
    /// **With no client nothing runs (`UV-A`, review focus 1).** A window with the default demo draws thirty frames with a scroller
    /// moving under the wheel: no activation, no tree published to the bridge, no map, no element, no post.
    /// Mutation: activate in the bridge's `init` (the first assertion).
    @Test func anIdleAppWithNoClientPublishesNothing() throws {
        let rig = try UIKitTestSupport.app(points: phone, scale: 2) { demoContent() }
        for step in 0..<30 {
            scroll(rig, by: step.isMultiple(of: 2) ? -40 : 40)
            draw(rig, frames: 1)
        }
        let bridge = rig.uikit.accessibilityBridge
        #expect(!bridge.isActive)
        #expect(bridge.publishCount == 0 && bridge.mapBuildCount == 0 && bridge.createdElementCount == 0)
    }

    /// **The default demo reads end to end (`UV-B`, `UV-C`).** After one read and a few frames: every element has a label or a value,
    /// no two elements are one object, each reports the container that lists it, the walk ends, the host's count and `at` agree with
    /// its `index`, and every button activates and answers `true`.
    @Test func theDemoIsReadableEndToEnd() throws {
        let rig = try UIKitTestSupport.app(points: phone, scale: 2) { demoContent() }
        let bridge = rig.uikit.accessibilityBridge
        bridge.convertToScreen = { rect, _ in rect }
        let host = rig.uikit.hostView
        #expect((host.accessibilityElements ?? []).isEmpty, "the first read is answered with no elements (`UV-A`)")
        #expect(bridge.isActive)
        draw(rig)
        let found = walk(host)
        #expect(!found.repeated, "no object twice")
        #expect(found.all.count > 10)
        let leaves = found.all.filter { $0.isAccessibilityElement }
        #expect(leaves.count > 8)
        for element in leaves {
            #expect(element.accessibilityLabel != nil || element.accessibilityValue != nil, "nameless: \(element.accessibilityLabel ?? "?")")
        }
        for element in found.all {
            let parent = found.parents[ObjectIdentifier(element)] ?? nil
            #expect(isSame(parent, host) || parent is UIKitAccessibilityElement, "\(element.accessibilityLabel ?? "?")'s container")
        }
        let count = host.accessibilityElementCount()
        for index in 0..<count {
            let element = try #require(host.accessibilityElement(at: index))
            #expect(host.index(ofAccessibilityElement: element) == index)
        }
        #expect(host.accessibilityElement(at: count) == nil)
        let buttons = leaves.filter { $0.accessibilityTraits.contains(.button) && !$0.accessibilityTraits.contains(.notEnabled) }
        #expect(buttons.map { $0.accessibilityLabel }.contains("Increment"))
        for button in buttons {
            #expect(button.accessibilityActivate(), "\(button.accessibilityLabel ?? "?") activates")
            draw(rig, frames: 2)
        }
    }

    /// **A focused element below the fold is revealed through `accessibilityElementDidBecomeFocused()` (`UV-D`).** The last button of
    /// a page of forty lies wholly below the window; when it takes the cursor the core scrolls and its frame is inside the window.
    /// (Not the demo's lazy list: its last realised row straddles the window's edge on the phone and a node that is partly inside is
    /// not scrolled to, so whether a row was wholly below depended on the device's row heights.)
    /// Mutation: drop `bridge.reveal` from `accessibilityElementDidBecomeFocused` (the frame stays below).
    @Test func aFocusedElementBelowTheFoldIsRevealed() throws {
        let rig = try UIKitTestSupport.app(points: phone, scale: 2) {
            ProposalScrollView {
                Column(gap: Pixels(8)) {
                    ForEach(Array(0..<40), id: \.self) { Button("Item \($0)") { } }
                }.padding(Pixels(20))
            }
        }
        let bridge = rig.uikit.accessibilityBridge
        bridge.convertToScreen = { rect, _ in rect }
        _ = rig.uikit.hostView.accessibilityElements
        draw(rig)
        let leaves = walk(rig.uikit.hostView).all.filter { $0.isAccessibilityElement }
        let below = try #require(leaves.last { $0.accessibilityFrame.minY >= phone.height })
        #expect(below.accessibilityFrame.maxY > phone.height)
        below.accessibilityElementDidBecomeFocused()
        draw(rig, frames: 3)
        let frame = below.accessibilityFrame
        #expect(frame.minY >= 0 && frame.maxY <= phone.height, "inside the window: \(frame)")
    }

    /// **With no accessibility client, Tab on a hardware keyboard still moves MetalUI's own focus (spec 12, risk 4).** Tab, Tab, then
    /// Space presses the second button; the bridge never activates and nothing is published. Mutation: make the first Tab a no-op
    /// (nothing is pressed).
    @Test func tabWithNoClientStillMovesMetalUIsFocus() throws {
        final class Counts { var first = 0, second = 0 }
        let counts = Counts()
        let rig = try UIKitTestSupport.app(points: phone, scale: 2) {
            Column(gap: Pixels(8)) {
                Button("First") { counts.first += 1 }
                Button("Second") { counts.second += 1 }
            }.padding(Pixels(20))
        }
        draw(rig)
        func press(_ characters: String, shift: Bool = false) {
            let event = KeyEvent(charactersIgnoringModifiers: characters, characters: characters, modifiers: shift ? [.shift] : [],
                                 timestamp: CACurrentMediaTime())
            _ = rig.uikit.hostView.onInput?(.keyDown(event))
            _ = rig.uikit.hostView.onInput?(.keyUp(event))
            draw(rig, frames: 2)
        }
        press("\t"); press("\t"); press(" ")
        #expect(counts.first == 0 && counts.second == 1, "Tab, Tab, Space pressed the second button: \(counts.first), \(counts.second)")
        press("\u{19}"); press(" ")
        #expect(counts.first == 1, "Shift-Tab went back")
        let bridge = rig.uikit.accessibilityBridge
        #expect(!bridge.isActive && bridge.publishCount == 0 && bridge.createdElementCount == 0)
    }
}
#endif
