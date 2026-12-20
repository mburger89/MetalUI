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

    init() throws {
        let log = self.log
        rig = try UIKitTestSupport.app(points: phone, scale: 3) {
            ZStack(alignment: .topLeading) { TouchCostFixture(log: log) }
                .frame(width: Pixels(Float(phone.width)), height: Pixels(Float(phone.height)), alignment: .topLeading)
        }
        rig.window.testingOnFrameAdopted { [unowned self] work in self.requests += work.elementRequests }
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
        for _ in 0..<3 {
            let rig = try CostRig()
            idle = try rig.measure { rig.draw() }
            tap = try rig.measure { rig.tap() }
            #expect(rig.log.entries == ["go"])
        }
        #expect(idle.requests == 46 && tap.requests == 46, "requests idle \(idle) tap \(tap)")
        #expect(idle.allocations <= 2132 && tap.allocations <= 4454, "allocations idle \(idle) tap \(tap)")
    }
}
#endif
