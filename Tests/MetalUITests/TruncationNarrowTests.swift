import CoreText
import Foundation
import Testing
import MetalUITestSupport
import MetalUITesting
@testable import MetalUI
@testable import MetalUIText

// Record 462, ruling TE-AX: a one-line `Text` given a width narrower than its
// truncation token draws the longest cluster that fits, at least one (`TE-T`
// item 4), and that cluster is clipped at the text's frame, as SwiftUI's is
// (`docs/probes/swiftui-truncation-narrow.swift`, `N3`: a clipped "w" at widths
// 4, 8 and 10; Alloy's HStack gave the path 0 to 1 pt, `N6`).

private let narrowPath = "weather/format.py"

@MainActor
private func render<C: ElementGroup>(system: any TextSystem, path: [Int],
                                     @ElementBuilder _ content: () -> C) throws -> (path: Bounds<Pixels>, glyphs: [MUIGlyph]) {
    var root = controlRoot(width: 400, height: 100) { content() }
    let frame = Frame(contentSize: Size(width: controlPx(400), height: controlPx(100)), scaleFactor: 1,
                      textSystem: system, reportsUnlowerableFields: true, recordsElementBounds: true)
    frame.render(&root)
    return (try controlBounds(frame, controlID(path)), frame.finalizedScene().glyphs)
}

@MainActor
private func systems() throws -> [(String, any TextSystem)] {
    [("CoreText", CoreTextTextSystem()), ("portable", try tePortableSystem())]
}

private func maskRight(_ glyph: MUIGlyph) -> Float { glyph.contentMask.origin.x + glyph.contentMask.size.width }

/// Alloy's repro, at the HStack width that gives the path 1 pt on CoreText (SwiftUI gives it 0, probe `N6`): the path's one
/// cluster is wider than its frame and is cut at the frame's trailing edge, not drawn over the text beside it.
///
/// Mutation **M462a**: the clip removed (`drawTextGlyphs` takes its first branch always).
@MainActor
@Test func aClusterWiderThanItsFrameIsClippedAtTheFrame() throws {
    let (path, glyphs) = try render(system: CoreTextTextSystem(), path: [0, 0, 0, 0]) {
        HStack {
            Text(narrowPath).lineLimit(1).truncationMode(.middle)
            Text("Pyright not installed").layoutPriority(1)
        }.frame(width: Pixels(130), alignment: .leading)
    }
    try #require(path.size.width.value > 0 && path.size.width.value < 4, "the path's frame is \(path.size.width.value)")
    let first = try #require(glyphs.first, "the path drew nothing")
    #expect(first.bounds.size.width > path.size.width.value, "the cluster is wider than its frame")
    #expect(maskRight(first) <= path.origin.x.value + path.size.width.value + 0.01, "the mask ends at \(maskRight(first))")
}

/// A lone path in a 4 pt frame, in every mode and both text systems: the cluster is clipped at the frame.
///
/// Mutation **M462a**.
@MainActor
@Test(arguments: [Text.TruncationMode.tail, .head, .middle])
func aNarrowFrameClipsItsClusterInBothSystems(mode: Text.TruncationMode) throws {
    for (name, system) in try systems() {
        let (path, glyphs) = try render(system: system, path: [0, 0]) {
            Text(narrowPath).lineLimit(1).truncationMode(mode).frame(width: Pixels(4), alignment: .leading)
        }
        let first = try #require(glyphs.first, "\(name) \(mode): drew nothing")
        #expect(first.bounds.size.width > 4, "\(name) \(mode): the cluster is wider than the frame")
        #expect(maskRight(first) <= path.origin.x.value + 4 + 0.01, "\(name) \(mode): the mask ends at \(maskRight(first))")
    }
}

/// A frame wide enough for the token, and a text that fits, keep the window's mask: no clip is pushed.
///
/// Mutation **M462b**: the clip taken whenever a limit is set.
@MainActor
@Test func aTextThatFitsItsFrameIsNotClipped() throws {
    for (name, system) in try systems() {
        for width: Float in [30, 400] {
            let (_, glyphs) = try render(system: system, path: [0, 0]) {
                Text(narrowPath).lineLimit(1).truncationMode(.middle).frame(width: Pixels(width), alignment: .leading)
            }
            let first = try #require(glyphs.first)
            #expect(first.contentMask.size.width == 400, "\(name) \(width): the mask is the window's, \(first.contentMask)")
        }
    }
}

// MARK: - Cost

/// A window of texts that never meet the clip (a plain one, a limited one that fits, a limited one truncated with room
/// for its token, a wrapped one): an idle frame's element requests and allocations. Pinned at master's numbers, taken
/// with the clip's guard forced off (`guard false`), which draws exactly what master drew.
@MainActor
private func idleCost() throws -> (requests: Int, allocations: Int?) {
    let w = try TestWindow(size: Size(width: Pixels(300), height: Pixels(200))) {
        Column {
            Text("plain")
            Text("fits").lineLimit(1)
            Text(narrowPath).lineLimit(1).truncationMode(.middle).frame(width: Pixels(60), alignment: .leading)
            Text("a sentence that wraps over two lines").lineLimit(2).frame(width: Pixels(90), alignment: .leading)
        }
    }
    defer { withExtendedLifetime(w) {} }
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    let allocations = countAllocations { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    return (w.lastFrameWork.elementRequests, allocations)
}

/// Mutation **M462c**: the clip taken for every limited text (`widestLine > 0`) raises the allocations over the pin.
@MainActor
@Test func aTextThatNeverTruncatesToAClusterCostsWhatItCost() throws {
    let cost = try idleCost()
    #expect(cost.requests == 6, "element requests: \(cost.requests)")
    #if canImport(Darwin)
    let allocations = try #require(cost.allocations)
    // 888; 844 after `LI-J` (record 549). Pinned down, never up.
    #expect(allocations == 844, "an idle frame of texts that never reach a cluster: \(allocations)")
    #endif
}
