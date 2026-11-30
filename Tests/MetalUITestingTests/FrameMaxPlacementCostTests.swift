@testable import MetalUI
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 454 (`SA-V`): a `.frame` with a maximum re-measures its child at the placed extent only on an axis that was measured at no
// proposal and whose child answered more than the frame was placed in. These tests read the cost of the frames of a window that uses the
// idiom (`ProposalScrollView { page }.frame(maxHeight:).fixedSize(horizontal: false, vertical: true)`) and of windows that do not.
// The literals are master's (`e9287ba7`), measured in a scratch master worktree with this file copied in: the first frame and an idle
// frame of each tree. A tree whose child fits, a fixed frame, a minimum-only frame and a `maxWidth: .infinity` frame measure and place
// exactly as master did; only the overflowing idiom gains measures, on the frames that lay it out.

/// The first frame's and an idle frame's element requests and layout measure calls.
private struct Cost: Equatable, CustomStringConvertible {
    var firstRequests: Int, firstMeasures: Int, firstMisses: Int, idleRequests: Int, idleMeasures: Int, idleMisses: Int
    var description: String { "first \(firstRequests)/\(firstMeasures)/\(firstMisses), idle \(idleRequests)/\(idleMeasures)/\(idleMisses) (requests/measures/cache misses)" }
}

@MainActor private func cost<Root: Element>(_ content: @escaping @MainActor () -> Root) async throws -> Cost {
    let w = try harnessWindow(size: sz(400, 600), content)
    try await w.runUntilIdle()
    let first = try #require(w.frameWork.first)
    w.resetFrameWork()
    w.window.setNeedsRedraw(); w.tick()
    let idle = w.lastFrameWork
    return Cost(firstRequests: first.elementRequests, firstMeasures: first.layoutMeasureCalls,
                firstMisses: first.layoutCacheMisses, idleRequests: idle.elementRequests,
                idleMeasures: idle.layoutMeasureCalls, idleMisses: idle.layoutCacheMisses)
}

@MainActor private func page(_ height: Float) -> some ProposalElement { Color(.accent).frame(height: Pixels(height)) }

@Suite("a frame's maximum at placement costs nothing unless the child overflows it")
@MainActor
struct FrameMaxPlacementCostTests {
    @Test func theIdiomOverAPageThatFitsCostsWhatMasterDid() async throws {
        let c = try await cost { ProposalScrollView(.vertical) { page(120) }.frame(maxHeight: Pixels(300)).fixedSize(horizontal: false, vertical: true) }
        print("fits: \(c)")
        #expect(c == masterFits, "\(c)")
    }

    @Test func aWindowWithoutTheIdiomCostsWhatMasterDid() async throws {
        let plain = try await cost { VStack(spacing: Pixels(0)) { ProposalText("header"); page(120); Spacer() } }
        print("plain: \(plain)")
        #expect(plain == masterPlain, "\(plain)")
        let flexible = try await cost { page(120).frame(maxWidth: .infinity).frame(minHeight: Pixels(40)).frame(height: Pixels(200)) }
        print("flexible: \(flexible)")
        #expect(flexible == masterFlexible, "\(flexible)")
    }

    @Test func theIdiomOverAPageThatOverflowsAddsMeasuresOnlyToTheFramesThatLayItOut() async throws {
        let c = try await cost { ProposalScrollView(.vertical) { page(900) }.frame(maxHeight: Pixels(300)).fixedSize(horizontal: false, vertical: true) }
        print("overflow: \(c)")
        var expected = masterOverflow
        expected.firstMisses += 1    // the one re-measure of the overflowing page, on the frame that lays it out
        #expect(c == expected, "\(c) against master's \(masterOverflow) and one more miss on the first frame")
    }
}

/// Master `e9287ba7`'s costs of the same trees (requests/measures/cache misses of the first frame, then of an idle frame).
private let masterFits = Cost(firstRequests: 3, firstMeasures: 1, firstMisses: 5, idleRequests: 3, idleMeasures: 0, idleMisses: 0)
private let masterPlain = Cost(firstRequests: 4, firstMeasures: 4, firstMisses: 8, idleRequests: 4, idleMeasures: 0, idleMisses: 0)
private let masterFlexible = Cost(firstRequests: 1, firstMeasures: 1, firstMisses: 5, idleRequests: 1, idleMeasures: 0, idleMisses: 0)
private let masterOverflow = Cost(firstRequests: 3, firstMeasures: 1, firstMisses: 5, idleRequests: 3, idleMeasures: 0, idleMisses: 0)
