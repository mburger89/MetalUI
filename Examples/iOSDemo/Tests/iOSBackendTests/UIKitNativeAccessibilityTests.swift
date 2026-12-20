#if os(iOS)
import Testing
import UIKit
import MetalUI
import MetalUICore
import MetalUIPlatform
@testable import MetalUIUIKit

// Stage 5 lane L7 (`UR-I`, `NV-I` on UIKit): VoiceOver reads a hosted `UIView` in place. A real `UIKitWindow` and a real MetalUI `Window`
// drawing frames, read the way UIKit reads them (the activation seam `AccessibilityEndToEndTests` uses: the first read activates and
// answers empty). The hosted views come from `ProbeRep` (`UIKitNativeViewHostingTests.swift`).

/// A button that counts the label writes it receives.
@MainActor private final class CountingButton: UIButton {
    var labelWrites = 0
    /// A `UIButton` answers `false` until an accessibility client has loaded UIKit's support (the stage 4 trait note), so a test
    /// without VoiceOver states what the button says with it running.
    override var isAccessibilityElement: Bool {
        get { true }
        set {}
    }
    override var accessibilityLabel: String? {
        get { super.accessibilityLabel }
        set { labelWrites += 1; super.accessibilityLabel = newValue }
    }
}

/// A container view with a button filling it, the shape of a web view that offers elements below it. Not an element itself.
@MainActor private final class ContainerView: UIView {
    let inner = CountingButton(type: .system)
    var labelWrites = 0
    override var accessibilityLabel: String? {
        get { super.accessibilityLabel }
        set { labelWrites += 1; super.accessibilityLabel = newValue }
    }
    init() {
        super.init(frame: .zero)
        isAccessibilityElement = false
        inner.setTitle("Inner", for: .normal)
        inner.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(inner)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

@MainActor private func button(_ title: String) -> CountingButton {
    let made = CountingButton(type: .system)
    made.setTitle(title, for: .normal)
    return made
}

/// A page of `Above`, a hosted view and `Below`, read once so the window is active, drawn until quiet.
@MainActor private func rig(label: String? = nil, hosted: @escaping @MainActor () -> UIView) throws -> UIKitTestSupport.AppRig {
    let rig = try hostedRig {
        VStack(alignment: .leading, spacing: 0) {
            Button("Above") {}.frame(width: Pixels(120), height: Pixels(30))
            if let label {
                ProbeRep(make: hosted, fits: SizeD(width: 120, height: 60)).accessibilityLabel(label)
            } else {
                ProbeRep(make: hosted, fits: SizeD(width: 120, height: 60))
            }
            Button("Below") {}.frame(width: Pixels(120), height: Pixels(30))
        }
    }
    rig.uikit.accessibilityBridge.convertToScreen = { rect, _ in rect }
    return rig
}

/// Activates through the first read, then draws until the tree is published.
@MainActor private func activate(_ rig: UIKitTestSupport.AppRig) {
    _ = rig.uikit.hostView.accessibilityElements
    redraw(rig, 4)
}

/// Every leaf in reading order: an element object, or a hosted `UIView` as the view itself.
@MainActor private func leaves(_ host: UIKitHostView) -> [AnyObject] {
    var found: [AnyObject] = []
    func visit(_ objects: [Any]) {
        for object in objects {
            if let element = object as? UIKitAccessibilityElement {
                if element.isAccessibilityElement { found.append(element) } else { visit(element.accessibilityElements ?? []) }
            } else if let view = object as? UIView {
                found.append(view)
            }
        }
    }
    visit(host.accessibilityElements ?? [])
    return found
}

@MainActor private func labelOf(_ object: AnyObject) -> String? { (object as? NSObject)?.accessibilityLabel }

@Suite(.serialized) @MainActor struct UIKitNativeAccessibilityTests {
    /// **A hosted button is vended in place of its node (`UR-I`).** The host's elements are Above, the `UIButton` itself and Below,
    /// in that order. Mutation: `object(for:)` ignores natives (the plain element comes back).
    @Test func aHostedButtonIsVendedInPlaceOfItsNode() throws {
        let hosted = button("Go")
        let rig = try rig { hosted }
        activate(rig)
        let found = leaves(rig.uikit.hostView)
        #expect(found.count == 3)
        #expect(labelOf(found[0]) == "Above")
        #expect(isSame(found[1], hosted))
        #expect(labelOf(found[2]) == "Below")
    }

    /// **A container view is vended as the view itself, not flattened (`UR-I`).** A `UIView` with an element subview that is not an
    /// element itself: UIKit enters it. Mutation: vend the plain element for a view that is not itself an accessibility element.
    @Test func aWebLikeContainerIsVendedAsTheViewItself() throws {
        let hosted = ContainerView()
        let rig = try rig { hosted }
        activate(rig)
        let found = leaves(rig.uikit.hostView)
        #expect(found.count == 3)
        #expect(isSame(found[1], hosted))
        #expect(!(found[1] is UIKitAccessibilityElement))
        #expect(!found.contains { isSame($0, hosted.inner) }, "the inner button stays the view's own to offer")
    }

    /// **A hidden or detached hosted view is its node's plain element (`UR-I`, as macOS).** The wrapper hidden, then removed from
    /// its window: the view is no longer vended and the node reads as one element. Mutation: vend the view without asking whether it
    /// is shown (`!clip.isHidden`, `window != nil`).
    @Test func aHiddenOrDetachedHostedViewIsItsGroupElement() throws {
        let hosted = button("Go")
        let rig = try rig(label: "Chart") { hosted }
        activate(rig)
        #expect(leaves(rig.uikit.hostView).contains { isSame($0, hosted) })
        let clip = try #require(clips(rig).first)
        clip.isHidden = true
        var found = leaves(rig.uikit.hostView)
        #expect(!found.contains { isSame($0, hosted) }, "a hidden wrapper")
        #expect(found.count == 3)
        let plain = try #require(found[1] as? UIKitAccessibilityElement)
        #expect(plain.accessibilityLabel == "Chart")
        clip.isHidden = false
        #expect(leaves(rig.uikit.hostView).contains { isSame($0, hosted) })
        clip.removeFromSuperview()
        found = leaves(rig.uikit.hostView)
        #expect(!found.contains { isSame($0, hosted) }, "a wrapper out of its window")
        #expect(found[1] is UIKitAccessibilityElement)
    }

    /// **The label on the representable reaches an element view, once, and only when it differs (`UR-I`, probe R10.4).** A button
    /// whose label differs takes the node's; a button that already says it takes no write; a container view takes none.
    /// Mutation: write the label every time (the equal arm), or also onto a container.
    @Test func theLabelOnTheRepresentableReachesTheView() throws {
        let differing = button("Go")
        let first = try rig(label: "Save") { differing }
        differing.labelWrites = 0
        activate(first)
        _ = leaves(first.uikit.hostView)
        #expect(differing.accessibilityLabel == "Save")
        let writes = differing.labelWrites
        #expect(writes >= 1)
        _ = leaves(first.uikit.hostView)
        #expect(differing.labelWrites == writes, "an equal label is not written again")

        let same = button("Go")
        same.accessibilityLabel = "Same"
        let second = try rig(label: "Same") { same }
        same.labelWrites = 0
        activate(second)
        _ = leaves(second.uikit.hostView)
        #expect(same.labelWrites == 0)

        let container = ContainerView()
        let third = try rig(label: "Panel") { container }
        activate(third)
        _ = leaves(third.uikit.hostView)
        #expect(container.labelWrites == 0 && container.inner.labelWrites == 0, "a container keeps its children's words")
    }

    /// **The hit test answers the view's own element (`UR-I`).** At the middle of a hosted button: the button. At the middle of a
    /// container whose button fills it: the button inside, the nearest element. A hosted view with no element below: the view.
    /// Mutation: answer the node's plain element for a native node.
    @Test func theHitTestAnswersTheViewsElement() throws {
        func middle(_ rig: UIKitTestSupport.AppRig) throws -> CGPoint {
            let bridge = rig.uikit.accessibilityBridge
            let id = try #require(bridge.tree.nativeViews.keys.first)
            let geometry = try #require(bridge.tree.geometry[id])
            let frame = geometry.visibleFrame
            return CGPoint(x: CGFloat(frame.origin.x.value + frame.size.width.value / 2),
                           y: CGFloat(frame.origin.y.value + frame.size.height.value / 2))
        }
        let plainButton = button("Go")
        let a = try rig { plainButton }
        activate(a)
        #expect(isSame(a.uikit.accessibilityBridge.hitTest(try middle(a)) as AnyObject?, plainButton))

        let container = ContainerView()
        let b = try rig { container }
        activate(b)
        #expect(isSame(b.uikit.accessibilityBridge.hitTest(try middle(b)) as AnyObject?, container.inner))

        let bare = UIView()
        let c = try rig { bare }
        activate(c)
        #expect(isSame(c.uikit.accessibilityBridge.hitTest(try middle(c)) as AnyObject?, bare))
    }

    /// **Nothing native is read before activation (`UV-A`, `AB-B`).** The first read answers empty and activates; before it no
    /// tree, no label write, no view vended. After a draw the button is vended.
    /// Mutation: vend a hosted view from `rootElements()` with no tree behind it.
    @Test func nothingNativeIsVendedBeforeActivation() throws {
        let hosted = button("Go")
        let rig = try rig(label: "Save") { hosted }
        let bridge = rig.uikit.accessibilityBridge
        hosted.labelWrites = 0
        #expect(!bridge.isActive && bridge.publishCount == 0 && bridge.tree.nativeViews.isEmpty)
        #expect(bridge.rootElements().isEmpty)
        #expect(hosted.labelWrites == 0)
        let first = rig.uikit.hostView.accessibilityElements ?? []
        #expect(first.isEmpty, "the first read is answered with no elements")
        #expect(bridge.isActive)
        redraw(rig, 4)
        #expect(leaves(rig.uikit.hostView).contains { isSame($0, hosted) })
    }

    /// **XCUITest's path holds the hosted view (`UR-I`).** `automationElements` on the host view answers what `accessibilityElements`
    /// does, the view itself among them. Mutation: answer the plain elements from `automationElements`.
    @Test func automationElementsIncludeTheHostedView() throws {
        let hosted = button("Go")
        let rig = try rig { hosted }
        activate(rig)
        let automation = rig.uikit.hostView.automationElements ?? []
        #expect(automation.contains { isSame($0 as AnyObject, hosted) })
    }
}
#endif
