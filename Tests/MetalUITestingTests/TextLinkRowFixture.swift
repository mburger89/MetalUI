import Foundation
@testable import MetalUI
import MetalUIPlatform
import MetalUITestSupport
@testable import MetalUITesting
import Observation

// Record 546: a streamed transcript of `.equatable()` rows with one link each, the last row growing. It names no API of
// `LI-H`, so `TextLinkNoHandlerCostTests` runs unchanged over master's sources.

@Observable @MainActor final class TLModel { var step = 0 }
@MainActor var tlRowBuilds = 0

struct TLRow: Component, @MainActor Equatable {
    let index: Int
    let cells: Int
    var lined = false
    var content: some ElementGroup {
        tlRowBuilds += 1
        return HStack(spacing: Pixels(2)) {
            Text(content: .runs([TextRunRequest(string: "docs", underline: lined ? Text.LineStyle() : nil,
                                                link: "https://x.org/\(index)"),
                                 TextRunRequest(string: " row \(index)")]))
            ForEach(0..<cells, id: \.self) { n in Text("c\(n)") }
        }
        .frame(height: Pixels(20))
    }
}

struct TLStreamRow: Component, @MainActor Equatable {
    let step: Int
    var content: some ElementGroup { Text("streaming \(step)").frame(height: Pixels(20 + Float(step) * 4)) }
}

struct TLTranscript: Component {
    let model: TLModel
    var anchor: UnitPoint = .top
    var cells = 0
    var lined = false
    var content: some ElementGroup {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Pixels(0)) {
                ForEach(0..<6, id: \.self) { index in TLRow(index: index, cells: cells, lined: lined).equatable() }
                TLStreamRow(step: model.step).equatable()
            }
        }
        .defaultScrollAnchor(anchor)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The link hit regions of the last frame, one per laid-out piece.
@MainActor func tlLinkBoxes(_ window: TestWindow) -> [Hitbox] {
    window.window.lastHitboxes.filter { hit in
        if case .named(let name) = hit.id.component, name.name.hasPrefix("$link") { return hit.handlers.onClick != nil }
        return false
    }
}

@MainActor func tlPoint(_ box: Hitbox) -> Point<Pixels> {
    Point(x: Pixels(box.bounds.origin.x.value + 3),
          y: Pixels(box.bounds.origin.y.value + box.bounds.size.height.value / 2))
}

/// One frame's element requests and allocations (`-1` where allocations cannot be counted).
struct TLCost: CustomStringConvertible {
    var requests: Int
    var allocations: Int
    var description: String { "\(requests)/\(allocations)" }
}

@MainActor func tlCost(_ window: TestWindow, _ body: () -> Void) -> TLCost {
    #if canImport(Darwin)
    let allocations = countAllocations(body) ?? -1
    #else
    body()
    let allocations = -1
    #endif
    return TLCost(requests: window.lastFrameWork.elementRequests + window.lastFrameWork.redoneElementRequests,
                  allocations: allocations)
}

/// Six streamed deltas, one frame each.
@MainActor func tlStream(_ window: TestWindow, _ model: TLModel) -> [TLCost] {
    (0..<6).map { _ in
        model.step += 1
        return tlCost(window) { window.advanceFrames(1) }
    }
}
