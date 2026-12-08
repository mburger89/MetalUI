import MetalUITestSupport
import Testing
import Foundation
import Metal
import AppKit
import MetalUICore
@testable import MetalUI
import MetalUIRender
@testable import MetalUIPlatform
@testable import MetalUIAppKit

// Native `NSView` hosting, stage 5: accessibility (`NV-I`, record 494; design §4.7). A real `AppKitPlatform` window with its own
// `NSWindow` (never ordered on screen), a real `Window` drawing real frames, and the real `AppKitAccessibilityBridge` that a
// test activates by hand (a screen reader is not running). The hosted views are `NSView` subclasses, never a `WKWebView`; what
// VoiceOver reads of a real page is human check `NVH`.

@MainActor private final class QuietSignal: AccessibilityClientSignal {
    func observe(_ handler: @escaping @MainActor (Bool) -> Void) { handler(false) }
}

/// A hosted view that is an accessibility element (role group, label "pane") and can be first responder.
@MainActor private final class AXProbe: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "pane" }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }
}

/// A hosted view that is not an accessibility element (a plain `NSView`).
@MainActor private final class PlainProbe: NSView {
    override var isFlipped: Bool { true }
}

private struct ProbeRep<V: NSView>: NSViewRepresentable, @MainActor Equatable {
    let view: V
    nonisolated static func == (a: ProbeRep, b: ProbeRep) -> Bool { a.view === b.view }
    func makeNSView(context: Context) -> V { view }
    func updateNSView(_ nsView: V, context: Context) {}
}

@MainActor private func px(_ v: Float) -> Pixels { Pixels(v) }

@MainActor private struct Rig {
    let window: Window
    let appKit: AppKitWindow
    let nsWindow: NSWindow
    var bridge: AppKitAccessibilityBridge { appKit.accessibilityBridge }
    var host: MetalHostView { appKit.hostView }

    func draw(_ times: Int = 1) {
        for _ in 0..<times { window.setNeedsRedraw(); window.drawFrameIfNeeded() }
    }
    /// A client's first read: activates the bridge, then the frames publish.
    @discardableResult func activate() -> [Any] {
        let children = host.accessibilityChildren() ?? []
        draw(3)
        return children
    }
    /// The screen point of `view`'s centre, as an accessibility client's hit test takes it.
    func screenCentre(of view: NSView) -> NSPoint {
        nsWindow.convertPoint(toScreen: view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil))
    }
}

@MainActor private func rig<Content: Element>(width: Float = 400, height: Float = 300,
                                              _ content: @escaping @MainActor () -> Content) throws -> Rig {
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    installAppKitEventSignal()
    let platform = AppKitPlatform(device: device, accessibilitySignal: { QuietSignal() })
    let platformWindow = try platform.openWindow(title: "NV5 \(UUID().uuidString)", size: Size(width: px(width), height: px(height)))
    let appKit = try #require(platformWindow as? AppKitWindow)
    let nsWindow = try #require(appKit.hostView.window)
    appKit.onInput = { _ in false }
    let window = Window(platformWindow: appKit, startsDisplayLink: false, textSystem: nil, content: content)
    return Rig(window: window, appKit: appKit, nsWindow: nsWindow)
}

@MainActor private func drain(_ seconds: Double = 0.05) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

private func role(_ element: Any) -> String { ((element as? NSObject)?.value(forKey: "accessibilityRole") as? String) ?? "nil" }
private func label(_ element: Any) -> String { ((element as? NSObject)?.value(forKey: "accessibilityLabel") as? String) ?? "nil" }

// MARK: - Laziness

/// **NVX-1** (`NV-I`, `AB-B`). Nothing native is vended before a client activates the bridge: a window that hosts a view and has
/// no client builds no accessibility tree, publishes no `nativeViews`, the container and the overlay stay out of the content
/// view's accessibility children and answer none of their own, and the hosted view has no node anywhere. The first client read
/// activates it and the next frames publish the node and its view. Mutations: `Window` filling `nativeViews` with no client
/// (the first arm), the container answering `super`'s children (the second), the bridge vending before `isActive` (the third).
@MainActor
@Test func nothingNativeIsVendedBeforeAClientActivatesTheBridge() throws {
    let probe = AXProbe()
    let r = try rig {
        ZStack(alignment: .topLeading) { ProbeRep(view: probe).frame(width: px(100), height: px(50)) }
            .frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(3)
    let container = try #require(r.appKit.hostedViews)
    #expect(!r.bridge.isActive && r.window.accessibility.buildCount == 0, "no client, no tree")
    #expect(r.bridge.tree.nativeViews.isEmpty && r.window.accessibility.lastPublished.nativeViews.isEmpty)
    #expect(!container.isAccessibilityElement() && container.accessibilityChildren()?.isEmpty == true)
    let content = try #require(r.nsWindow.contentView)
    let exposed = NSAccessibility.unignoredChildren(from: content.subviews)
    #expect(!exposed.contains { ($0 as? NSView)?.isDescendant(of: container) == true }, "\(exposed)")
    #expect(r.bridge.createdElementCount == 0)

    let children = r.activate()
    #expect(r.bridge.isActive && r.window.accessibility.buildCount > 0)
    #expect(r.window.accessibility.lastPublished.nativeViews.count == 1 && r.bridge.tree.nativeViews.count == 1)
    _ = children
    #expect((r.host.accessibilityChildren() ?? []).contains { $0 as AnyObject === probe })
    // The container and its wrapper stay out of the window's own children after activation too: the view is exposed once.
    let after = NSAccessibility.unignoredChildren(from: content.subviews)
    #expect(!after.contains { ($0 as? NSView)?.isDescendant(of: container) == true }, "\(after)")
}

// MARK: - Children in place

/// **NVX-2** (`NV-I`; probe R10.1, R10.6). The hosted view is vended **in place** of its node's element among its siblings, in
/// the tree's order: `Text`, the view, `Text`; inside a labelled container it is that container's child, and a view that is not an
/// element offers nothing (R10.2) while its node stays a group in MetalUI's own tree. Mutations: the view appended after the
/// siblings, the node's element vended as well as the view, the container's children not flat-mapped.
@MainActor
@Test func theHostedViewIsVendedInPlaceOfItsNodeAmongItsSiblings() throws {
    let probe = AXProbe()
    let plain = PlainProbe()
    let r = try rig {
        VStack(alignment: .leading, spacing: px(4)) {
            Text("Before")
            ProbeRep(view: probe).frame(width: px(100), height: px(50))
            Text("After")
            VStack {
                Text("Inside")
                ProbeRep(view: plain).frame(width: px(100), height: px(20))
            }.accessibilityElement(children: .contain).accessibilityLabel("Group")
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.activate()
    let kids = r.host.accessibilityChildren() ?? []
    let names = kids.map { $0 as AnyObject === probe ? "probe" : "\(role($0)):\(label($0))" }
    #expect(names.count == 4 && names[1] == "probe" && !names.contains("AXGroup:nil"), "\(names)")
    // The probe's node is its own element nowhere: the bridge made no element for it.
    let nodeID = try #require(r.bridge.tree.nativeViews.first { $0.value == r.appKit.hostedViews?.clips.keys.first { r.appKit.hostedViews?.clips[$0]?.hosted === probe } }?.key)
    #expect(r.bridge.elements[nodeID] == nil || !kids.contains { $0 as AnyObject === r.bridge.elements[nodeID] })
    // The node stays in MetalUI's tree as a group: a client that cannot reach the view still sees it.
    #expect(r.bridge.tree.nodes[nodeID]?.role == .group)
    // The plain view has a node and no element: the labelled group lists its text and nothing for the view.
    let group = try #require(kids.compactMap { $0 as? AppKitAccessibilityElement }.first { $0.node.label == "Group" })
    let inside = (group.accessibilityChildren() ?? [])
    #expect(inside.count == 1 && (inside.first as? AppKitAccessibilityElement)?.node.role == .staticText, "\(inside)")
    #expect(r.bridge.tree.nativeViews.count == 2)
}

// MARK: - The parent chain

/// **NVX-3** (`NV-I`; probe R10.1, R10.7). The accessibility parent of a hosted view climbs back into MetalUI's tree: for a node
/// inside a labelled container it is that container's element, for a root node the host view, and **before the bridge is
/// active** the host view; the climb from the view reaches the window. Mutations: `HostedViewClip.accessibilityParent` not
/// overridden (AppKit answers the ignored wrapper's own parent chain), the parent taken from `parents` of the wrong node.
@MainActor
@Test func theParentChainFromTheHostedViewReentersMetalUIsTree() throws {
    let inner = AXProbe()
    let outer = AXProbe()
    let r = try rig {
        VStack(alignment: .leading, spacing: px(4)) {
            ProbeRep(view: outer).frame(width: px(100), height: px(50))
            VStack { ProbeRep(view: inner).frame(width: px(100), height: px(50)) }
                .accessibilityElement(children: .contain).accessibilityLabel("Pane")
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(3)
    #expect(inner.accessibilityParent() as AnyObject? === r.host && outer.accessibilityParent() as AnyObject? === r.host,
            "before activation: the host view")
    r.activate()
    #expect(outer.accessibilityParent() as AnyObject? === r.host, "a root node's view: the host view")
    let parent = try #require(inner.accessibilityParent() as? AppKitAccessibilityElement)
    #expect(parent.node.label == "Pane" && parent.node.role == .group, "\(parent.node)")
    // The chain from the view reaches the window through the group and the host view.
    var chain: [String] = []
    var node: Any? = inner
    while let current = node as? NSObject, chain.count < 8 {
        chain.append("\(type(of: current))")
        node = current.value(forKey: "accessibilityParent")
    }
    #expect(chain.prefix(4).joined(separator: ">") == "AXProbe>AppKitAccessibilityElement>MetalHostView>NSWindow", "\(chain)")
}

// MARK: - Hit test and focus

/// **NVX-4** (`NV-I`; probe R10.7). The bridge's hit test over a hosted view answers the view's own element (through
/// `accessibilityHitTest`), ranked by MetalUI's order like any node: a point over the view and no popover is the view, a point
/// over a `Text` is its element. Mutations: the node's element returned for the view's point, `accessibilityHitTest` not called.
@MainActor
@Test func theAccessibilityHitTestReachesTheHostedViewsOwnElement() throws {
    let probe = AXProbe()
    let r = try rig {
        VStack(alignment: .leading, spacing: px(4)) {
            Text("Label")
            ProbeRep(view: probe).frame(width: px(100), height: px(50))
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.activate()
    #expect(r.host.accessibilityHitTest(r.screenCentre(of: probe)) as AnyObject? === probe)
    let text = try #require((r.host.accessibilityChildren() ?? []).compactMap { $0 as? AppKitAccessibilityElement }.first)
    let textPoint = r.nsWindow.convertPoint(toScreen: r.host.convert(NSPoint(x: text.node.role == .staticText ? 5 : 5, y: 5), to: nil))
    #expect(r.host.accessibilityHitTest(textPoint) is AppKitAccessibilityElement)
}

/// **NVX-5** (`NV-I`; `NV-H`). The window's accessibility focus while a hosted view holds the first responder is that view's
/// own element — the first responder's unignored ancestor — not the node's: a view with an element answers itself, a text
/// field's field editor answers the field. Mutations: the node's element answered (the first arm), the first responder not
/// consulted (the second).
@MainActor
@Test func theAccessibilityFocusOfAHostedViewIsTheFirstRespondersUnignoredAncestor() throws {
    let probe = AXProbe()
    let field = NSTextField(string: "field")
    let r = try rig {
        VStack(alignment: .leading, spacing: px(4)) {
            ProbeRep(view: probe).frame(width: px(100), height: px(50))
            ProbeRep(view: field).frame(width: px(100), height: px(24))
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.activate()
    #expect(r.bridge.focusedElement() == nil)
    _ = r.nsWindow.makeFirstResponder(probe)
    drain()
    r.draw(3)
    #expect(r.bridge.tree.focused != nil)
    #expect(r.host.accessibilityFocusedUIElement as AnyObject? === probe, "\(String(describing: r.host.accessibilityFocusedUIElement))")
    _ = r.nsWindow.makeFirstResponder(field)
    drain()
    r.draw(3)
    let focused = r.host.accessibilityFocusedUIElement as AnyObject?
    #expect(focused === field || focused === field.cell || (focused as? NSView)?.isDescendant(of: field) == true,
            "the field's own element: \(String(describing: focused))")
}

// MARK: - SwiftUI's modifiers (probe R10.4, R10.5)

/// **NVX-6** (`NV-I`; probe R10.4, R10.5). `.accessibilityLabel` on the representable reaches the view's element (SwiftUI's
/// button reported `outer`), and `.accessibilityHidden(true)` removes both the node and the view from the tree. Mutations: the
/// label not applied, the hidden node left in the map.
@MainActor
@Test func aLabelOnTheRepresentableReachesTheViewAndHiddenRemovesIt() throws {
    let labelled = PlainButtonProbe()
    let hidden = AXProbe()
    let r = try rig {
        VStack(alignment: .leading, spacing: px(4)) {
            ProbeRep(view: labelled).frame(width: px(100), height: px(24)).accessibilityLabel("outer")
            ProbeRep(view: hidden).frame(width: px(100), height: px(50)).accessibilityHidden(true)
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.activate()
    let kids = r.host.accessibilityChildren() ?? []
    #expect(kids.count == 1 && label(kids[0]) == "outer", "\(kids.map { label($0) })")
    #expect(r.bridge.tree.nativeViews.count == 1, "the hidden view has no node")
    #expect(!kids.contains { $0 as AnyObject === hidden })
}

@MainActor private final class PlainButtonProbe: NSView {
    override var isFlipped: Bool { true }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    private var storedLabel: String? = "Native"
    override func accessibilityLabel() -> String? { storedLabel }
    override func setAccessibilityLabel(_ label: String?) { storedLabel = label }
}

// MARK: - Cost

/// **NVX-7** (`NV-I`). A window with **no** hosted view pays nothing for the stage: against its own frame with no client, the
/// idle frame of a window the client is collecting from asks the same element requests (the tree is built from the records,
/// not by rebuilding elements), publishes no `nativeViews` and keeps `surfaceRegistry.native` nil. The number is the one master
/// measures (the stage touches no path of such a window beyond one nil check, record 494). Mutation: `Window` creating the
/// registry while collecting.
@MainActor
@Test func aCollectingWindowWithNoHostedViewAddsNoElementRequest() throws {
    func requests(active: Bool) throws -> (Int, Window, Rig) {
        let r = try rig { VStack { Text("A"); Text("B") }.frame(width: px(100), height: px(50)) }
        if active { r.activate() }
        var counted = -1
        r.window.testingOnFrameAdopted { counted = $0.elementRequests }
        r.draw(3)
        return (counted, r.window, r)
    }
    let (quiet, _, a) = try requests(active: false)
    let (collecting, window, b) = try requests(active: true)
    defer { a.nsWindow.close(); b.nsWindow.close() }
    #expect(quiet == collecting && quiet > 0, "\(quiet) against \(collecting)")
    #expect(window.surfaceRegistry.native == nil && window.accessibility.lastPublished.nativeViews.isEmpty)
    #expect(b.bridge.isActive && b.window.accessibility.buildCount > 0)
}

// MARK: - The tree value

/// **NVX-8** (`NV-I`). `nativeViews` is part of a tree's structure: two trees equal but for it are not the same structure (the
/// bridge re-reads children when a node gains or loses its view), the diff reports a structural change, and a fresh tree has none.
/// Mutations: `hasSameStructure` ignoring the map (the first expectation), `AccessibilityTreeChanges` ignoring it (the second).
@MainActor
@Test func nativeViewsTakePartInTheTreesStructure() {
    let node = AccessibilityNodeID("n")
    let frame = Bounds(origin: Point(x: Pixels(0), y: Pixels(0)), size: Size(width: Pixels(10), height: Pixels(10)))
    let geometry = AccessibilityGeometry(frame: frame, visibleFrame: frame)
    let plain = AccessibilityTree(roots: [node], nodes: [node: AccessibilityNode(role: .group)], geometry: [node: geometry], focused: nil)
    var native = plain
    native.nativeViews[node] = NativeViewToken(rawValue: 1)
    #expect(AccessibilityTree.empty.nativeViews.isEmpty && plain.nativeViews.isEmpty)
    #expect(!native.hasSameStructure(as: plain) && native != plain && plain.hasSameStructure(as: plain))
    #expect(AccessibilityTreeChanges(from: plain, to: native).structureChanged)
    #expect(!AccessibilityTreeChanges(from: native, to: native).structureChanged)
}

// MARK: - A sheet over a hosted view

@MainActor private final class SheetFlag { var shown = false }

/// **NVX-9** (`NV-I`, record 494 merge-up; `SV-AU`..`SV-BC`). A `.sheet` isolates MetalUI's tree to its own content, and the hosted
/// view behind it goes with the nodes it sat among: no `nativeViews` entry while the sheet is up, the view not among the
/// host view's accessibility children (so a client cannot reach a view the sheet covers), the sheet's own text there; closing
/// it brings the node and the view back. Mutation: `NativeViewRegistry.tokens(for:)` not skipping a view whose node is not in the
/// tree (the `nativeViews` expectations).
@MainActor
@Test func aSheetHidesTheHostedViewBehindItFromAccessibilityLikeTheNodesBehindIt() throws {
    let probe = AXProbe()
    let flag = SheetFlag()
    let r = try rig(width: 400, height: 300) {
        ZStack(alignment: .topLeading) { ProbeRep(view: probe).frame(width: px(100), height: px(50)) }
            .frame(width: px(400), height: px(300), alignment: .topLeading)
            .sheet(isPresented: Binding(get: { flag.shown }, set: { flag.shown = $0 })) {
                Text("In the sheet").frame(width: px(120), height: px(40))
            }
    }
    defer { r.nsWindow.close() }
    r.activate()
    #expect(r.window.accessibility.lastPublished.nativeViews.count == 1)
    #expect((r.host.accessibilityChildren() ?? []).contains { $0 as AnyObject === probe }, "no sheet: the view is exposed")
    flag.shown = true
    r.draw(6)
    #expect(r.window.lastOpenPopovers.contains { $0.isModal }, "the sheet is open")
    #expect(r.window.accessibility.lastPublished.nativeViews.isEmpty && r.bridge.tree.nativeViews.isEmpty, "no node, no view")
    let kids = r.host.accessibilityChildren() ?? []
    #expect(!kids.contains { $0 as AnyObject === probe }, "the covered view is not reachable")
    #expect(r.bridge.tree.nodes.values.contains { $0.role == .sheet } && r.bridge.tree.nodes.values.contains { $0.value == "In the sheet" } && !kids.isEmpty,
            "the sheet and its own text are in the tree")
    flag.shown = false
    r.draw(6)
    #expect(r.window.accessibility.lastPublished.nativeViews.count == 1)
    #expect((r.host.accessibilityChildren() ?? []).contains { $0 as AnyObject === probe }, "closed: the view is back")
}
