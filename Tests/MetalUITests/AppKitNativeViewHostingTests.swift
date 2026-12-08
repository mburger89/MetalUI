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

// Native `NSView` hosting on AppKit, stage 2 (`NV-E`, `NV-F`, `NV-G`, record 490): a real `AppKitPlatform` window and its own
// `NSWindow`, never ordered on screen, with a real `Window` drawing real frames into its Metal layer. The hosted views are a
// plain `NSView` subclass, never a `WKWebView`. What the compositor then shows is human check `NVH`.

@MainActor private final class QuietSignal: AccessibilityClientSignal {
    func observe(_ handler: @escaping @MainActor (Bool) -> Void) { handler(false) }
}

@MainActor private final class HostedProbe: NSView {
    var intrinsic = NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    override var intrinsicContentSize: NSSize { intrinsic }
    override var isFlipped: Bool { true }
    var cursorRectsCalls = 0
}

/// A hosted element over a shared probe view: the representable value is `Equatable` (never changes), so the view is made once.
private struct ProbeRep: NSViewRepresentable, @MainActor Equatable {
    let view: HostedProbe
    nonisolated static func == (a: ProbeRep, b: ProbeRep) -> Bool { a.view === b.view }
    func makeNSView(context: Context) -> HostedProbe { view }
    func updateNSView(_ nsView: HostedProbe, context: Context) {}
}

@MainActor private func px(_ v: Float) -> Pixels { Pixels(v) }

@MainActor private struct Rig {
    let window: Window
    let appKit: AppKitWindow
    let nsWindow: NSWindow
    let layer: CAMetalLayer
    let content: NSView

    func draw(_ times: Int = 1) {
        for _ in 0..<times { window.setNeedsRedraw(); window.drawFrameIfNeeded() }
    }
    /// A point in the window's top-left coordinates as `contentView.hitTest` takes it (the frame view's, bottom-left).
    func hit(_ x: CGFloat, _ y: CGFloat) -> NSView? {
        let point = NSPoint(x: x, y: content.bounds.height - y)
        return content.hitTest(content.convert(point, to: content.superview))
    }
    var container: HostedViewsContainer? { appKit.hostedViews }
}

@MainActor private func rig<Content: Element>(width: Float = 400, height: Float = 300,
                                              _ content: @escaping @MainActor () -> Content) throws -> Rig {
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    installAppKitEventSignal()
    let platform = AppKitPlatform(device: device, accessibilitySignal: { QuietSignal() })
    let platformWindow = try platform.openWindow(title: "NV2 \(UUID().uuidString)", size: Size(width: px(width), height: px(height)))
    let appKit = try #require(platformWindow as? AppKitWindow)
    let nsWindow = try #require(appKit.hostView.window)
    appKit.onInput = { _ in false }
    let window = Window(platformWindow: appKit, startsDisplayLink: false, textSystem: nil, content: content)
    return Rig(window: window, appKit: appKit, nsWindow: nsWindow,
               layer: try #require(appKit.hostView.layer as? CAMetalLayer), content: try #require(nsWindow.contentView))
}

@MainActor private func drain(_ seconds: Double = 0.05) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

// MARK: - The view hierarchy

/// **NVA-1** (`NV-G`, `WB-I` amended). A window that hosts no view has the host view as the content view's only subview and no
/// container; the first hosted view makes the container **above** the host view (`[host, container]`, with a material
/// backdrop `[effect, host, container]`), the view sits in a wrapper inside it, and the container is not an accessibility
/// element and hides its children from the content view. Mutations: the container made eagerly (the first arm), added below
/// the host (the order arms), the container's own `accessibilityChildren` answering `super`'s (the last arm: AppKit then lists the hosted view at window level).
@MainActor
@Test func theContainerIsMadeByTheFirstHostedViewAboveTheHostView() throws {
    let probe = HostedProbe()
    var showing = false
    let r = try rig {
        ZStack(alignment: .topLeading) {
            if showing { ProbeRep(view: probe).frame(width: px(100), height: px(50)) }
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(2)
    #expect(r.container == nil && r.content.subviews.count == 1 && r.content.subviews.first === r.appKit.hostView,
            "no hosted view, no container")
    showing = true
    r.window.setNeedsRedraw()
    r.draw(2)
    let container = try #require(r.container)
    #expect(r.content.subviews.count == 2 && r.content.subviews[0] === r.appKit.hostView && r.content.subviews[1] === container,
            "host, then container")
    #expect(probe.superview is HostedViewClip && probe.superview?.superview === container)
    #expect(!container.isAccessibilityElement() && container.accessibilityChildren()?.isEmpty == true)
    let exposed = NSAccessibility.unignoredChildren(from: r.content.subviews)
    #expect(!exposed.contains { ($0 as? NSView)?.isDescendant(of: container) == true },
            "the window's unignored accessibility children exclude the container and the hosted view: \(exposed)")
    #expect(r.appKit.setWindowBackdrop(.material(.regular)))
    let subs = r.content.subviews
    #expect(subs.count == 3 && subs[0] === r.appKit.backdropEffectView && subs[1] === r.appKit.hostView && subs[2] === container,
            "effect, host, container")
}

// MARK: - Placement, clip, opacity

/// **NVA-2** (`NV-F`). The wrapper's frame is the clip in force, the hosted view's frame is its laid-out rect relative to it,
/// a rounded clip is the layer's corner radius and unequal corners a shape mask, the painted opacity is the wrapper's alpha,
/// and a view clipped out is hidden. Mutations: the hosted frame relative to the window (the frame arm), `masksToBounds` off,
/// the radii ignored (the radius arm), the alpha on the hosted view instead of the wrapper.
@MainActor
@Test func theFrameClipRadiiAndOpacityAreAppliedToTheWrapper() throws {
    let probe = HostedProbe()
    let rounded = HostedProbe()
    let uneven = HostedProbe()
    let r = try rig {
        ZStack(alignment: .topLeading) {
            ProbeRep(view: probe).frame(width: px(100), height: px(50)).offset(x: px(20), y: px(30))
            ProbeRep(view: rounded).frame(width: px(80), height: px(60)).clipShape(RoundedRectangle(cornerRadius: px(12)))
                .opacity(0.5).offset(x: px(200), y: px(10))
            ProbeRep(view: uneven).frame(width: px(80), height: px(60))
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: px(10), bottomLeadingRadius: px(0),
                                                  bottomTrailingRadius: px(20), topTrailingRadius: px(0)))
                .offset(x: px(200), y: px(150))
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(2)
    let plain = try #require(probe.superview as? HostedViewClip)
    #expect(plain.frame == NSRect(x: 20, y: 30, width: 100, height: 50), "\(plain.frame)")
    #expect(probe.frame == NSRect(x: 0, y: 0, width: 100, height: 50) && plain.layer?.masksToBounds == true && !plain.isHidden)
    #expect(plain.alphaValue == 1 && plain.layer?.cornerRadius == 0 && plain.layer?.mask == nil)
    let card = try #require(rounded.superview as? HostedViewClip)
    #expect(card.frame == NSRect(x: 200, y: 10, width: 80, height: 60), "\(card.frame)")
    #expect(card.layer?.cornerRadius == 12, "\(String(describing: card.layer?.cornerRadius))")
    #expect(card.alphaValue == 0.5 && rounded.alphaValue == 1, "the alpha is on the wrapper, as SwiftUI puts it (probe R4)")
    let odd = try #require(uneven.superview as? HostedViewClip)
    #expect(odd.layer?.cornerRadius == 0 && odd.layer?.mask is CAShapeLayer, "unequal corners mask the layer")
}

/// **NVA-3** (`NV-F`, `NV-B`). Paint order is z order among hosted views; a view the build drops is detached, its wrapper gone,
/// and its size observer goes. Mutations: the subviews left in attach order, the observer not removed, the wrapper not removed.
@MainActor
@Test func hostedViewsStackInPaintOrderAndADroppedViewLeavesCleanly() throws {
    let below = HostedProbe(), above = HostedProbe()
    var both = true
    let r = try rig {
        ZStack(alignment: .topLeading) {
            ProbeRep(view: above).frame(width: px(100), height: px(50))
                .background { if both { ProbeRep(view: below).frame(width: px(100), height: px(50)) } }
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(2)
    let container = try #require(r.container)
    #expect(container.subviews.map { ($0 as? HostedViewClip)?.hosted } .elementsEqual([below, above]) { $0 === $1 },
            "a background paints first: the first subview is the lowest")
    let observed = IntrinsicSizeInvalidation.observedCount
    both = false
    r.draw(2)
    #expect(container.subviews.count == 1 && below.superview == nil, "the dropped view and its wrapper left")
    #expect(IntrinsicSizeInvalidation.observedCount == observed - 1, "and its size observer")
    #expect(r.hit(50, 25) === above)
}

// MARK: - Hit testing and the cursor

/// **NVA-4** (`NV-G`). `contentView.hitTest` returns the hosted view where nothing outranks it, `MetalHostView` outside it, and
/// `MetalHostView` under an opaque MetalUI hitbox painted above it (a popover's, a scrim's, a ZStack sibling's); a hidden
/// (clipped out) view answers nothing. Mutations: the container's `hitTest` answering without asking MetalUI (the overlay arm),
/// the native hitbox not opaque or not registered.
@MainActor
@Test func theHitTestRoutesByMetalUIsHitboxOrder() throws {
    let probe = HostedProbe()
    let r = try rig {
        ZStack(alignment: .topLeading) {
            ProbeRep(view: probe).frame(width: px(200), height: px(100))
            Box().frame(width: px(60), height: px(40)).onTapGesture {}.offset(x: px(20), y: px(20))
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(2)
    #expect(r.hit(150, 70) === probe, "over the view: the view")
    #expect(r.hit(40, 40) === r.appKit.hostView, "under an opaque MetalUI hitbox above it: MetalUI")
    #expect(r.hit(300, 200) === r.appKit.hostView, "beside the view: MetalUI")
    #expect(r.hit(210, 70) === r.appKit.hostView, "just past the view's edge: MetalUI")
}

/// **NVA-5** (`NV-G`). A popover's opaque presentation hitbox over the view takes the click from the view. Mutation: as above.
@MainActor
@Test func aPopoverOverTheViewTakesTheClickFromIt() throws {
    let probe = HostedProbe()
    var open = false
    let r = try rig {
        ZStack(alignment: .topLeading) {
            ProbeRep(view: probe).frame(width: px(300), height: px(200))
            Box().frame(width: px(20), height: px(20)).offset(x: px(10), y: px(10))
                .popover(isPresented: Binding(get: { open }, set: { open = $0 })) {
                    Box().frame(width: px(120), height: px(80))
                }
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(2)
    #expect(r.hit(250, 150) === probe)
    open = true
    r.draw(2)
    let presented = r.window.lastHitboxes.filter { $0.opaque && $0.layer > 0 }
    #expect(!presented.isEmpty, "the popover registered an opaque hitbox on the presentation layer")
    let target = try #require(presented.first)
    let x = CGFloat(target.bounds.origin.x.value + target.bounds.size.width.value / 2)
    let y = CGFloat(target.bounds.origin.y.value + target.bounds.size.height.value / 2)
    #expect(r.hit(x, y) === r.appKit.hostView, "the popover wins the click at (\(x), \(y)) although the view is under it")
}

/// **NVA-6** (`NV-G`). The cursor over a hosted view is the view's: `cursorUpdate` on the host view and `setPointerStyle` leave
/// the cursor alone while the pointer is over a view MetalUI does not outrank, and set it elsewhere. Mutation: the guard removed.
@MainActor
@Test func theCursorOverAHostedViewIsLeftToTheView() throws {
    let probe = HostedProbe()
    let r = try rig {
        ZStack(alignment: .topLeading) {
            ProbeRep(view: probe).frame(width: px(200), height: px(100))
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(2)
    let height = r.content.bounds.height
    func place(_ x: CGFloat, _ y: CGFloat) { r.appKit.pointerLocationOverride = { NSPoint(x: x, y: height - y) } }
    let event = try #require(NSEvent.mouseEvent(with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0,
                                                windowNumber: r.nsWindow.windowNumber, context: nil, eventNumber: 0,
                                                clickCount: 0, pressure: 0))
    r.appKit.hostView.pointerCursor = .pointingHand
    place(100, 50)
    NSCursor.arrow.set()
    r.appKit.hostView.cursorUpdate(with: event)
    #expect(NSCursor.current === NSCursor.arrow, "over the view MetalUI's cursor is not set")
    #expect(r.appKit.pointerIsOverNativeView)
    place(300, 200)
    r.appKit.hostView.cursorUpdate(with: event)
    #expect(NSCursor.current === NSCursor.pointingHand, "elsewhere it is")
    #expect(!r.appKit.pointerIsOverNativeView)
}

// MARK: - Frame sync

/// **NVA-7** (`NV-E`). `presentsWithTransaction` is on exactly for a frame that moved a hosted view (the first, a move, the
/// drop of a view) or came from a resize, and off for an unchanged frame, which presents async. The count of synced frames is
/// the renderer's. Mutations: the flag always on (the unchanged arm), never set (the first arm), the placements compared after
/// the send (the moved arm).
@MainActor
@Test func aFrameIsPresentedWithTheTransactionOnlyWhenItMovedAHostedView() throws {
    let probe = HostedProbe()
    var x: Float = 20
    let r = try rig {
        ZStack(alignment: .topLeading) {
            ProbeRep(view: probe).frame(width: px(100), height: px(50)).offset(x: px(x), y: px(30))
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    #expect(!r.layer.presentsWithTransaction && r.appKit.windowRenderer.syncedFrames == 0)
    r.draw()
    #expect(r.layer.presentsWithTransaction && r.appKit.windowRenderer.syncedFrames == 1, "the first frame places the view")
    r.draw()
    #expect(!r.layer.presentsWithTransaction && r.appKit.windowRenderer.syncedFrames == 1, "an unchanged frame presents async")
    x = 60
    r.draw()
    #expect(r.layer.presentsWithTransaction && r.appKit.windowRenderer.syncedFrames == 2, "a moved view")
    r.draw(3)
    #expect(!r.layer.presentsWithTransaction && r.appKit.windowRenderer.syncedFrames == 2)
    #expect((probe.superview as? HostedViewClip)?.frame.origin.x == 60)
}

/// **NVA-8** (`NV-E`). Live resize: in `setFrame(_:display:)` steps the hosted view's frame is the layout's **before any
/// run-loop turn**, the frame having been drawn inside AppKit's resize and presented with the transaction; and the draw is
/// once per size. Mutations: the synchronous draw removed from `onResize` (frames stale until a tick), the flag dropped (the
/// synced count arm).
@MainActor
@Test func liveResizeStepsPlaceTheHostedFrameBeforeAnyRunLoopTurn() throws {
    let probe = HostedProbe()
    let r = try rig {
        ProbeRep(view: probe).padding(px(10))
    }
    defer { r.nsWindow.close() }
    r.draw(2)
    drain()
    r.appKit.hostView.viewWillStartLiveResize()
    var frame = r.nsWindow.frame
    var wrong: [String] = []
    let syncedBefore = r.appKit.windowRenderer.syncedFrames
    for step in 0..<30 {
        frame.size.width += step.isMultiple(of: 3) ? -21 : 15
        frame.size.height += step.isMultiple(of: 4) ? 9 : -7
        r.nsWindow.setFrame(frame, display: true)
        let size = r.appKit.contentSize
        let expected = NSRect(x: 10, y: 10, width: CGFloat(size.width.value) - 20, height: CGFloat(size.height.value) - 20)
        let clip = probe.superview as? HostedViewClip
        if clip?.frame != expected || probe.frame != NSRect(origin: .zero, size: expected.size) {
            wrong.append("step \(step): wrapper \(String(describing: clip?.frame)) hosted \(probe.frame) expected \(expected)")
        }
    }
    r.appKit.hostView.viewDidEndLiveResize()
    #expect(wrong.isEmpty, "frames off the layout right after setFrame: \(wrong.prefix(3)) (\(wrong.count) in all)")
    #expect(r.appKit.windowRenderer.syncedFrames - syncedBefore >= 20,
            "the resize frames were presented with the transaction: \(r.appKit.windowRenderer.syncedFrames - syncedBefore)")
}

// MARK: - The carried item: `invalidateIntrinsicContentSize`

/// **NVA-9** (`NV-C`; carried from stage 1). A hosted view that calls `invalidateIntrinsicContentSize` with the window idle
/// dirties the window, which then re-measures it: its frame follows the new intrinsic size. and a view no longer hosted is not heard. Mutations: the method not wrapped (the first arm), the observer kept after the view left
/// (the last arm), a notification during a build dirtying the window.
@MainActor
@Test func invalidatingAHostedViewsIntrinsicSizeMeasuresItAgain() throws {
    let probe = HostedProbe()
    probe.intrinsic = NSSize(width: 80, height: 20)
    let r = try rig {
        HStack(spacing: 0) { ProbeRep(view: probe).fixedSize(); Spacer() }
            .frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(2)
    drain()
    var dirtied = 0
    r.appKit.onNativeIntrinsicSizeChange = { dirtied += 1; r.window.setNeedsRedraw() }
    #expect(r.window.needsRedraw == false)
    let clip = try #require(probe.superview as? HostedViewClip)
    #expect(clip.frame.size == NSSize(width: 80, height: 20), "\(clip.frame)")

    probe.intrinsic = NSSize(width: 120, height: 40)
    probe.invalidateIntrinsicContentSize()
    #expect(dirtied == 1 && r.window.needsRedraw, "the invalidation reached the window")
    r.window.drawFrameIfNeeded()
    #expect(clip.frame.size == NSSize(width: 120, height: 40), "measured again: \(clip.frame)")
    let other = HostedProbe()
    other.invalidateIntrinsicContentSize()
    #expect(dirtied == 1, "a view that is not hosted is not heard")
}

// MARK: - Cost

/// **NVA-10** (`NV-B`, cost). A window with no hosted view makes no container, no wrapper and no layer change: its frames are
/// all async, `presentsWithTransaction` is never set, the renderer counts no synced frame, and the content view holds the host
/// view alone. A static hosted view idles: after its frames nothing draws and nothing is sent; an unchanged frame touches no
/// wrapper and presents async. Mutations: `pendingSynced` set for every frame of a registry-less window, a placement applied
/// per frame (the wrapper's `applied` counter via an `alphaValue` spy), the container made at init.
@MainActor
@Test func aWindowWithoutHostedViewsTouchesNothingAndAStaticOneIdles() throws {
    let plain = try rig { Box().frame(width: px(100), height: px(50)) }
    defer { plain.nsWindow.close() }
    plain.draw(5)
    #expect(plain.container == nil && plain.content.subviews.count == 1)
    #expect(!plain.layer.presentsWithTransaction && plain.appKit.windowRenderer.syncedFrames == 0 && plain.window.surfaceRegistry.native == nil)

    let probe = HostedProbe()
    let r = try rig {
        ZStack(alignment: .topLeading) { ProbeRep(view: probe).frame(width: px(100), height: px(50)) }
            .frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(2)
    let clip = try #require(probe.superview as? HostedViewClip)
    let applied = clip.applied
    let synced = r.appKit.windowRenderer.syncedFrames
    let drawn = r.window.framesDrawn
    for _ in 0..<20 { r.window.drawFrameIfNeeded() }
    #expect(r.window.framesDrawn == drawn, "nothing is dirty: no frame")
    r.draw(3)
    #expect(r.appKit.windowRenderer.syncedFrames == synced && clip.applied == applied && !r.layer.presentsWithTransaction,
            "an unchanged frame sends no placement and presents async")
}

// MARK: - Stage 3: the overlay layer (`NV-D`, record 492)

/// **NVA-11** (`NV-D`). The overlay layer of a split frame: a popover over a hosted view makes an `OverlayMetalView` — the last
/// subview of the content view, above the container, with no hit test and no accessibility, its layer a transparent
/// premultiplied `CAMetalLayer` of the host layer's drawable size — shown in the transaction of the frame that splits (which is
/// synced: both layers present inside it, the overlay's flag set) and hidden by the frame that does not; a steady split
/// presents async and both layers take one drawable per frame. Closing the popover and a second of no split releases the view
/// and the surface, and a resize keeps the overlay's drawable in step. A window with a view and no overlap never makes it.
/// Mutations: the view added below the container (the order arm), `hitTest` answering `super` (the click arm), the hide
/// left out of `applyNativeOverlay` (the hidden arm), the release callback removed (the release arm), the overlay's resize left
/// out of `syncSurfaceGeometry` (the size arm), the toggle left out of the synced decision (the flag arms).
@MainActor
@Test func aPopoverOverTheViewMakesTheOverlayViewAndTheIdleReleaseRemovesIt() async throws {
    let probe = HostedProbe()
    var open = false
    let r = try rig {
        ZStack(alignment: .topLeading) {
            ProbeRep(view: probe).frame(width: px(300), height: px(200))
            Box().frame(width: px(20), height: px(20)).offset(x: px(10), y: px(10))
                .popover(isPresented: Binding(get: { open }, set: { open = $0 })) {
                    Box().frame(width: px(120), height: px(80))
                }
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.appKit.windowRenderer.idleReleaseDelay = .milliseconds(300)
    let baseSurface = try #require(r.appKit.surface as? MetalLayerSurface)
    r.draw(3)
    #expect(r.appKit.overlayView == nil && r.content.subviews.count == 2, "a hosted view with nothing over it makes no overlay")
    #expect(r.appKit.windowRenderer.splitFrames == 0)

    let presentedBefore = baseSurface.transactionPresents
    open = true
    r.draw(1)
    let overlay = try #require(r.appKit.overlayView, "the first split frame makes the overlay")
    let overlaySurface = try #require(r.appKit.overlaySurface)
    #expect(r.content.subviews.last === overlay && r.content.subviews[1] === r.container, "last subview, above the container")
    #expect(!overlay.isHidden && r.appKit.windowRenderer.splitFrames == 1)
    #expect(overlay.hitTest(NSPoint(x: 50, y: 50)) == nil && !overlay.isAccessibilityElement() && overlay.accessibilityChildren()?.isEmpty == true)
    #expect(r.hit(250, 150) !== overlay, "a click never reaches it")
    let layer = overlaySurface.backingLayer
    #expect(overlay.layer === layer && !layer.isOpaque && layer.pixelFormat == r.layer.pixelFormat)
    #expect(layer.drawableSize == r.layer.drawableSize, "\(layer.drawableSize) against \(r.layer.drawableSize)")
    #expect(layer.presentsWithTransaction && r.layer.presentsWithTransaction, "the frame that splits is synced, both layers in it")
    #expect(baseSurface.transactionPresents == presentedBefore + 1 && overlaySurface.transactionPresents == 1,
            "both drawables presented in the transaction, once")
    r.draw(2)
    #expect(!layer.presentsWithTransaction && !r.layer.presentsWithTransaction, "a steady split presents async")
    #expect(r.appKit.windowRenderer.splitFrames == 3 && !overlay.isHidden)

    // A resize keeps the overlay's drawable the host's.
    r.nsWindow.setContentSize(NSSize(width: 480, height: 320))
    drain()
    r.draw(2)
    #expect(layer.drawableSize == r.layer.drawableSize && layer.drawableSize.width >= 480, "\(layer.drawableSize)")

    open = false
    r.draw(1)
    #expect(overlay.isHidden && r.appKit.overlayView === overlay, "hidden in the frame that does not split, not yet released")
    #expect(r.layer.presentsWithTransaction, "the frame that unsplits is synced: the base presents in the transaction the hide lands in")
    r.draw(2)
    #expect(overlay.isHidden)
    try await Task.sleep(for: .milliseconds(900))
    #expect(r.appKit.overlayView == nil && r.appKit.overlaySurface == nil && r.appKit.windowRenderer.overlaySurface == nil,
            "released after the idle delay")
    #expect(r.content.subviews.count == 2 && overlay.superview == nil)

    // It is made again by the next split.
    open = true
    r.draw(2)
    #expect(r.appKit.overlayView != nil && r.content.subviews.last === r.appKit.overlayView && r.appKit.overlayView?.isHidden == false)
}

/// **NVA-12** (`NV-D`, cost). A window that hosts a view and never has anything over it draws one drawable a frame, makes no
/// overlay view or surface, and sets no overlay flag; a window with no hosted view never scans. Mutation: the overlay made
/// with the container.
@MainActor
@Test func aWindowWhoseViewHasNothingOverItNeverMakesTheOverlay() throws {
    let probe = HostedProbe()
    let r = try rig {
        ZStack(alignment: .topLeading) {
            ProbeRep(view: probe).frame(width: px(200), height: px(150))
            Box().frame(width: px(20), height: px(20)).offset(x: px(300), y: px(200))
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(6)
    #expect(r.appKit.overlayView == nil && r.appKit.windowRenderer.overlaySurface == nil && r.appKit.windowRenderer.splitFrames == 0)
    #expect(r.window.nativeOverlapScans > 0 && r.content.subviews.count == 2)
    let plain = try rig { Box().frame(width: px(100), height: px(50)) }
    defer { plain.nsWindow.close() }
    plain.draw(4)
    #expect(plain.window.nativeOverlapScans == 0 && plain.appKit.overlayView == nil)
}

// MARK: - Focus and the keyboard (stage 4, `NV-H`, record 493)

/// A hosted view that is a key view and records what AppKit tells it: the key loop's direction when it becomes and stops being
/// the first responder, and the key equivalents it is offered.
@MainActor private final class FocusProbe: NSView {
    var log: [String] = []
    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }
    private func dir() -> String {
        switch window?.keyViewSelectionDirection {
        case .selectingNext: return "next"
        case .selectingPrevious: return "previous"
        default: return "direct"
        }
    }
    override func becomeFirstResponder() -> Bool { log.append("become \(dir())"); return true }
    override func resignFirstResponder() -> Bool { log.append("resign \(dir())"); return true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool { log.append("equivalent"); return false }
}

private struct FocusRep: NSViewRepresentable, @MainActor Equatable {
    let view: FocusProbe
    nonisolated static func == (a: FocusRep, b: FocusRep) -> Bool { a.view === b.view }
    func makeNSView(context: Context) -> FocusProbe { view }
    func updateNSView(_ nsView: FocusProbe, context: Context) {}
}

@MainActor private func keyEvent(_ characters: String, code: UInt16, flags: NSEvent.ModifierFlags, in window: NSWindow) throws -> NSEvent {
    try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                  windowNumber: window.windowNumber, context: nil, characters: characters,
                                  charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
}

/// **NVA-13** (`NV-H`, cost). A window that hosts no view observes nothing and has no key-equivalent hook; the first hosted view
/// installs both. Mutation: the observation installed at window creation (first arm).
@MainActor
@Test func theFocusBridgeIsInstalledByTheFirstHostedViewOnly() throws {
    let probe = FocusProbe()
    var showing = false
    let r = try rig {
        ZStack(alignment: .topLeading) {
            if showing { FocusRep(view: probe).frame(width: px(100), height: px(50)) }
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(2)
    let content = try #require(r.content as? HostContainerView)
    #expect(r.appKit.firstResponderObservation == nil && content.nativeKeyEquivalent == nil)
    showing = true
    r.window.setNeedsRedraw()
    r.draw(2)
    #expect(r.appKit.firstResponderObservation != nil && content.nativeKeyEquivalent != nil)
}

/// **NVA-14** (`NV-H`, R8). A recording view reads `keyViewSelectionDirection` in `becomeFirstResponder`: `focusNativeView`
/// forward enters with `selectingNext`, backward with `selectingPrevious`, direct with a direct selection. Leaving through the
/// key loop reports `left` with the loop's direction (forward from `selectKeyView(following:)`, backward from
/// `selectKeyView(preceding:)`), a `makeFirstResponder` direct, and entering reports `entered`. Mutations: the direction taken
/// from the wrong enum case (the swapped arms), the host view not set as `nextKeyView` (the leave arms fail), the key views not
/// re-pointed on entry.
@MainActor
@Test func theKeyLoopDirectionIsSeenOnEntryAndReportedOnLeaving() throws {
    let probe = FocusProbe()
    let r = try rig {
        ZStack(alignment: .topLeading) { FocusRep(view: probe).frame(width: px(100), height: px(50)) }
            .frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(2)
    let token = try #require(r.container?.clips.keys.first)
    var events: [NativeFocusEvent] = []
    r.appKit.onNativeFocus = { events.append($0) }
    func kind(_ e: NativeFocusEvent) -> String {
        switch e {
        case .entered: return "entered"
        case .left(_, let d): return "left \(d)"
        }
    }

    #expect(r.appKit.focusNativeView(token: token, direction: .forward))
    #expect(probe.log == ["become next"], "\(probe.log)")
    #expect(events.map(kind) == ["entered"] && r.nsWindow.firstResponder === probe)
    #expect(probe.nextKeyView === r.appKit.hostView && r.appKit.hostView.nextKeyView === probe, "re-pointed on entry")
    // Tab out at the page's last element: the next key view is the host view.
    probe.log = []; events = []
    r.nsWindow.selectKeyView(following: probe)
    #expect(r.nsWindow.firstResponder === r.appKit.hostView && probe.log == ["resign next"], "\(probe.log)")
    #expect(events.map(kind) == ["left forward"], "\(events.map(kind))")
    // Shift-Tab out at the first element.
    #expect(r.appKit.focusNativeView(token: token, direction: .backward))
    #expect(probe.log.last == "become previous", "\(probe.log)")
    probe.log = []; events = []
    r.nsWindow.selectKeyView(preceding: probe)
    #expect(r.nsWindow.firstResponder === r.appKit.hostView && events.map(kind) == ["left backward"], "\(events.map(kind))")
    // Direct entry and a direct resign.
    probe.log = []; events = []
    #expect(r.appKit.focusNativeView(token: token, direction: .direct))
    #expect(probe.log == ["become direct"] && events.map(kind) == ["entered"], "\(probe.log) \(events.map(kind))")
    events = []
    r.appKit.resignNativeFocus()
    #expect(r.nsWindow.firstResponder === r.appKit.hostView && events.map(kind) == ["left direct"], "\(events.map(kind))")
    // A request while it already holds focus changes nothing.
    _ = r.nsWindow.makeFirstResponder(probe)
    events = []
    #expect(r.appKit.focusNativeView(token: token, direction: .forward) && events.isEmpty)
}

/// **NVA-15** (`NV-H`). KVO reports `makeFirstResponder` into a hosted view, out of it, and from one hosted view to another as a
/// single `entered` (never a `left` between them, though AppKit passes through the window itself), including a text field's
/// field editor; it reports a hosted view that is not a key view not at all. Mutations: the transient window state reported as
/// `left` (the third arm), the field editor not mapped to its hosted ancestor.
@MainActor
@Test func firstResponderObservationReportsEntryExitAndHandOverOnce() async throws {
    let a = FocusProbe(), b = FocusProbe()
    let field = NSTextField(string: "field")
    let fieldProbe = HostedFieldRep.make(field)
    let r = try rig {
        ZStack(alignment: .topLeading) {
            FocusRep(view: a).frame(width: px(100), height: px(50))
            FocusRep(view: b).frame(width: px(100), height: px(50)).offset(x: px(150), y: px(0))
            fieldProbe.frame(width: px(100), height: px(24)).offset(x: px(0), y: px(100))
        }.frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(2)
    var events: [String] = []
    let tokens = r.container?.clips.keys.sorted { $0.rawValue < $1.rawValue } ?? []
    #expect(tokens.count == 3)
    r.appKit.onNativeFocus = { event in
        switch event {
        case .entered(let t): events.append("entered \(t.rawValue)")
        case .left(let t, let d): events.append("left \(t.rawValue) \(d)")
        }
    }
    let ta = try #require(r.container?.clips.first { $0.value.hosted === a }?.key)
    let tb = try #require(r.container?.clips.first { $0.value.hosted === b }?.key)
    let tf = try #require(r.container?.clips.first { $0.value.hosted === field }?.key)
    _ = r.nsWindow.makeFirstResponder(a)
    #expect(events == ["entered \(ta.rawValue)"], "\(events)")
    events = []
    _ = r.nsWindow.makeFirstResponder(b)
    #expect(events == ["entered \(tb.rawValue)"], "a hand-over is one entry: \(events)")
    events = []
    _ = r.nsWindow.makeFirstResponder(field)
    #expect(events == ["entered \(tf.rawValue)"] && r.appKit.hostedToken(for: r.nsWindow.firstResponder) == tf,
            "the field editor belongs to its field: \(events)")
    events = []
    _ = r.nsWindow.makeFirstResponder(a)   // the field editor resigns through the window itself on the way
    drain()
    #expect(events == ["entered \(ta.rawValue)"], "the window passed through is not a stop: \(events)")
    _ = r.nsWindow.makeFirstResponder(field)
    events = []
    _ = r.nsWindow.makeFirstResponder(r.appKit.hostView)
    drain()
    #expect(events == ["left \(tf.rawValue) direct"], "\(events)")
    events = []
    _ = r.nsWindow.makeFirstResponder(r.appKit.hostView)
    drain()
    #expect(events.isEmpty, "no change, no report")
}

private enum HostedFieldRep {
    @MainActor static func make(_ field: NSTextField) -> some Element { FieldRep(view: field) }
}
private struct FieldRep: NSViewRepresentable, @MainActor Equatable {
    let view: NSTextField
    nonisolated static func == (a: FieldRep, b: FieldRep) -> Bool { a.view === b.view }
    func makeNSView(context: Context) -> NSTextField { view }
    func updateNSView(_ nsView: NSTextField, context: Context) {}
}

/// **NVA-16** (`NV-H`, R9). A ⌘-key offered to the window while a hosted view is first responder reaches the window's shortcut
/// stage **before** the hosted responder: a claimed key never reaches the view (`performKeyEquivalent` not called), a declined
/// one does, in that order. While the host view is first responder, or while the input method is composing, nothing is offered
/// to the hosted-view hook. Mutations: the hook removed (the first arm), the view offered first (the order arm).
@MainActor
@Test func aKeyEquivalentIsOfferedToTheShortcutStageBeforeTheHostedResponder() throws {
    let probe = FocusProbe()
    let r = try rig {
        ZStack(alignment: .topLeading) { FocusRep(view: probe).frame(width: px(100), height: px(50)) }
            .frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(2)
    var order: [String] = []
    var claim = true
    r.appKit.onNativeKeyEquivalent = { key in order.append("window \(key.charactersIgnoringModifiers)"); return claim }
    let command = try keyEvent("k", code: 40, flags: .command, in: r.nsWindow)
    // The host view is first responder: the hosted-view hook is not consulted.
    #expect(r.nsWindow.firstResponder === r.appKit.hostView)
    _ = r.nsWindow.performKeyEquivalent(with: command)
    #expect(order.isEmpty, "\(order)")
    _ = r.nsWindow.makeFirstResponder(probe)
    probe.log = []
    #expect(r.nsWindow.performKeyEquivalent(with: command), "claimed")
    #expect(order == ["window k"] && !probe.log.contains("equivalent"), "a claimed key never reaches the view: \(order) \(probe.log)")
    claim = false
    order = []
    let second = try keyEvent("j", code: 38, flags: .command, in: r.nsWindow)
    _ = r.nsWindow.performKeyEquivalent(with: second)
    #expect(order == ["window j"] && probe.log.contains("equivalent"), "declined, then the view: \(order) \(probe.log)")
    // The same event offered twice runs the stage once.
    order = []
    _ = r.nsWindow.performKeyEquivalent(with: second)
    #expect(order.isEmpty, "\(order)")
}

/// **NVA-17** (`NV-H`). A click on MetalUI content resigns the hosted view **before** the press reaches the window: the report
/// (`left`, direct) comes before the mouse-down, as AppKit's `acceptsFirstResponder` on the host view orders it. Mutation: the
/// host view refusing first responder (`acceptsFirstResponder` false) reddens it.
@MainActor
@Test func aClickOnMetalUIResignsTheHostedViewBeforeThePressArrives() throws {
    let probe = FocusProbe()
    let r = try rig {
        ZStack(alignment: .topLeading) { FocusRep(view: probe).frame(width: px(100), height: px(50)) }
            .frame(width: px(400), height: px(300), alignment: .topLeading)
    }
    defer { r.nsWindow.close() }
    r.draw(2)
    var order: [String] = []
    r.appKit.onNativeFocus = { event in if case .left(_, let d) = event { order.append("left \(d)") } }
    r.appKit.onInput = { event in
        if case .mouseDown = event { order.append("mouseDown") }
        return false
    }
    _ = r.nsWindow.makeFirstResponder(probe)
    // A press well away from the view, on the host view: AppKit makes the host view first responder first.
    let press = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 300, y: 100), modifierFlags: [],
                                                timestamp: 0, windowNumber: r.nsWindow.windowNumber, context: nil,
                                                eventNumber: 1, clickCount: 1, pressure: 1))
    // An off-screen window drops `sendEvent` for a mouse press, so the two steps AppKit takes are made one after the other: the
    // host view is offered first responder (`acceptsFirstResponder`), then it gets `mouseDown`. The real order is human check `NVH`.
    if r.appKit.hostView.acceptsFirstResponder { _ = r.nsWindow.makeFirstResponder(r.appKit.hostView) }
    r.appKit.hostView.mouseDown(with: press)
    drain()
    #expect(order == ["left direct", "mouseDown"], "\(order)")
}
