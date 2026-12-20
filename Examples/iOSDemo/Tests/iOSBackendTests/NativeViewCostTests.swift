#if os(iOS)
import Testing
import UIKit
import MetalUI
import MetalUIPlatform
@testable import MetalUIUIKit

// Stage 5 lane L2 (`UR-J`): what a `UIKitWindow` costs with and without a hosted view. The first test is measured on the base commit
// before any source change of the lane (Step 0); the others join it with the host.

@MainActor private final class GoLog { var entries: [String] = [] }

/// Root's `TouchCostFixture` (`Tests/MetalUITestingTests/TouchRoutingCostTests.swift`): a 200 x 200 scroller over a "Go" button and
/// nineteen colour rows.
private struct TouchCostFixture: Component {
    let log: GoLog
    var content: some ElementGroup {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Button("Go") { log.entries.append("go") }.frame(width: Pixels(100), height: Pixels(30))
                ForEach(Array(1..<20), id: \.self) { i in
                    Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20))
                }
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
}

private let phone = CGSize(width: 390, height: 844)

/// What one measured step did: the element requests of its last frame and the allocations it made.
private struct Measured: Equatable { var requests: Int; var allocations: Int }

/// A rig that counts the element requests of each frame the window adopts.
@MainActor private final class CostRig {
    let rig: UIKitTestSupport.AppRig
    let log = GoLog()
    private(set) var requests = 0
    private var clock = 1000.0

    init(hosted: Bool = false) throws {
        let log = self.log
        if hosted {
            rig = try UIKitTestSupport.app(points: phone, scale: 3) {
                ZStack(alignment: .topLeading) {
                    TouchCostFixture(log: log)
                    ProbeRep(fits: SizeD(width: 100, height: 50)).offset(x: Pixels(250), y: Pixels(300))
                }.frame(width: Pixels(Float(phone.width)), height: Pixels(Float(phone.height)), alignment: .topLeading)
            }
        } else {
            rig = try UIKitTestSupport.app(points: phone, scale: 3) {
                ZStack(alignment: .topLeading) { TouchCostFixture(log: log) }
                    .frame(width: Pixels(Float(phone.width)), height: Pixels(Float(phone.height)), alignment: .topLeading)
            }
        }
        rig.window.testingOnFrameAdopted { [weak self] work in self?.requests += work.elementRequests }
        for _ in 0..<4 { draw() }
    }

    func draw() {
        requests = 0
        rig.window.setNeedsRedraw()
        rig.window.drawFrameIfNeeded()
    }

    /// The centre of the "Go" button, in window points.
    var go: Point<Pixels> { Point(x: Pixels(100), y: Pixels(15)) }

    func touch(_ phase: TouchPhase, at point: Point<Pixels>) {
        clock += 0.01
        _ = rig.uikit.hostView.onInput?(.touch(TouchEvent(id: 0, phase: phase, position: point, tapCount: 1, timestamp: clock)))
        requests = 0
        rig.window.drawFrameIfNeeded()
    }

    func tap() {
        touch(.began, at: go)
        touch(.ended, at: go)
    }

    func measure(_ body: () -> Void) throws -> Measured {
        let allocations = try #require(countAllocations { body() })
        return Measured(requests: requests, allocations: allocations)
    }
}

@Suite(.serialized) @MainActor struct NativeViewCostTests {
    /// **A UIKit window with no hosted view costs what it did.** Measured on the base commit `adab4638a` (the stage 5 spec commit, over
    /// `mobile` `09d82f6b`) before the host lane's first source change: the touch cost fixture in a 390 x 844 window at scale 3, four warm
    /// redraws, then an idle redraw and a tap on "Go" (down, a frame, up, a frame) on the third window of three, as root's
    /// `aDesktopWindowCostsWhatItDidWithTouchRouting` measures: 46 element requests for both, 2132 allocations idle and at most 4454 for
    /// the tap (three runs: 4450, 4454, 4450; idle 2132 each). Mutation: the container made at window init.
    @Test func aUIKitWindowWithNoHostedViewCostsWhatItDid() throws {
        var idle = Measured(requests: 0, allocations: 0), tap = Measured(requests: 0, allocations: 0)
        // One whole window first, so what the process keeps from a first window and a first tap is warm whichever test ran before.
        let warm = try CostRig()
        warm.draw()
        warm.tap()
        for _ in 0..<3 {
            let rig = try CostRig()
            idle = try rig.measure { rig.draw() }
            tap = try rig.measure { rig.tap() }
            #expect(rig.log.entries == ["go"])
        }
        #expect(idle.requests == 46 && tap.requests == 46, "requests idle \(idle) tap \(tap)")
        #expect(idle.allocations <= 2132 && tap.allocations <= 4454, "allocations idle \(idle) tap \(tap)")
    }

    /// **A window with no hosted view installs nothing** (spec §6.4, §13): after frames, a tap and a hardware key the host view has no
    /// subview and the six recognizers stages 1 to 4 left, `nativeViews` holds nothing, `invalidateIntrinsicContentSize` is as it was before
    /// the window and no observer was added. Mutation: the container made in `UIKitWindow.init` reddens the first arm.
    @Test func aUIKitWindowWithNoHostedViewInstallsNothing() throws {
        let wrappedBefore = UIKitIntrinsicSizeInvalidation.isInstalled
        let implementationBefore = UIKitIntrinsicSizeInvalidation.currentImplementation
        let observedBefore = UIKitIntrinsicSizeInvalidation.observedCount
        let rig = try CostRig()
        rig.tap()
        let host = rig.rig.uikit.hostView
        _ = host.handleKeyDown(hidUsage: 4, characters: "a", charactersIgnoringModifiers: "a", modifierFlags: 0, timestamp: 1)
        _ = host.handleKeyUp(hidUsage: 4, characters: "a", charactersIgnoringModifiers: "a", modifierFlags: 0, timestamp: 1)
        rig.draw()
        #expect(rig.log.entries == ["go"])
        #expect(host.subviews.isEmpty, "no container, no probe, no anchor: \(host.subviews)")
        #expect(host.gestureRecognizers?.count == 6, "what stage 4 left: \(String(describing: host.gestureRecognizers))")
        #expect(rig.rig.uikit.nativeViews.isPristine)
        #expect(rig.rig.uikit.nativeViews.observers.isEmpty)
        #expect(UIKitIntrinsicSizeInvalidation.isInstalled == wrappedBefore)
        #expect(UIKitIntrinsicSizeInvalidation.currentImplementation == implementationBefore)
        #expect(UIKitIntrinsicSizeInvalidation.observedCount == observedBefore)
    }

    /// **A static hosted view idles** (`NV-B` cost on UIKit): after its first frame thirty ticks that nothing dirtied draw no frame, and
    /// five forced frames re-send no placement list; the surface presents asynchronously. Mutation: placements re-sent every frame
    /// (`finishFrame` sending without the change test) reddens the second arm.
    @Test func aStaticHostedViewIdlesOnUIKit() throws {
        let rig = try hostedRig { ProbeRep(fits: SizeD(width: 100, height: 50)) }
        let state = rig.uikit.nativeViews
        let drawn = rig.window.framesDrawn
        for _ in 0..<30 { rig.window.drawFrameIfNeeded() }
        #expect(rig.window.framesDrawn == drawn, "no frame over thirty ticks")
        let applied = state.placementApplications
        #expect(applied >= 1)
        redraw(rig, 5)
        #expect(rig.window.framesDrawn == drawn + 5)
        #expect(state.placementApplications == applied, "the placement list is sent only when it changed")
        #expect(rig.uikit.surface.layer.presentsWithTransaction == false)
    }

    /// **A frame that moves no hosted view presents asynchronously, a scroll step that moves one is synced** (`NV-E`). Mutation: `synced`
    /// always false reddens the second test, always true the first.
    @Test func aFrameThatMovesNoHostedViewPresentsAsync() throws {
        let rig = try hostedRig { ProbeRep(fits: SizeD(width: 100, height: 50)) }
        let before = rig.uikit.surface.transactionPresents
        redraw(rig, 3)
        #expect(rig.uikit.surface.transactionPresents == before && rig.uikit.surface.layer.presentsWithTransaction == false)
    }

    @Test func aScrollStepThatMovesAHostedViewIsSynced() throws {
        let rig = try hostedRig {
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ProbeRep(fits: SizeD(width: 200, height: 100))
                    Color(red: 0.5, green: 0.5, blue: 0.5).frame(height: Pixels(1200))
                }
            }.frame(width: Pixels(300), height: Pixels(400))
        }
        let clip = try #require(clips(rig).first)
        let before = rig.uikit.surface.transactionPresents
        let top = clip.frame.minY
        let event = ScrollEvent(position: Point(x: Pixels(150), y: Pixels(300)), delta: Point(x: Pixels(0), y: Pixels(-30)))
        _ = rig.uikit.hostView.onInput?(.scrollWheel(event))
        rig.window.drawFrameIfNeeded()
        #expect(clip.hosted.frame.minY != 0 || clip.frame.minY != top, "the view moved with the scroller: \(clip.frame) \(clip.hosted.frame)")
        #expect(rig.uikit.surface.transactionPresents == before + 1 && rig.uikit.surface.layer.presentsWithTransaction)
    }

    /// **A frame with one hosted `UIView`** costs its pinned allocations on UIKit (`UR-J`): the same idle redraw as the base test with a
    /// hosted view under the scroller's row. Measured on this lane's first host commit (idle redraw, third window of three, no `SWIFT_DETERMINISTIC_HASHING`): 48 element
    /// requests (the base's 46 and the view's two), 2229 to 2236 allocations over four runs; pinned `<=` the largest. The base's 2132 is the same fixture without the view.
    @Test func aHostedFrameCostsItsPinnedAllocationsOnUIKit() throws {
        var measured = Measured(requests: 0, allocations: 0)
        for _ in 0..<3 {
            let rig = try CostRig(hosted: true)
            measured = try rig.measure { rig.draw() }
            #expect(rig.rig.uikit.nativeViews.container != nil)
        }
        #expect(measured.requests == 48 && measured.allocations <= 2236, "hosted idle \(measured)")
    }
}
#endif
