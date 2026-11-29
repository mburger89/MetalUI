import Foundation
import Testing
import MetalUICore
import MetalUILayout
import MetalUIPortableText
import MetalUITextSystem
@testable import MetalUI

// Metalcreator gap DZ-e (ruling TE-AM): the baseline a `Text` reports to layout is the baseline its glyphs are drawn at.

private let fontsDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Fonts")

@MainActor
private func portableSystem(_ file: String = "NotoSans-Regular.ttf") throws -> PortableTextSystem {
    let data = [UInt8](try Data(contentsOf: fontsDirectory.appendingPathComponent(file)))
    return PortableTextSystem(resolver: try PortableFontResolver(defaultFont: data))
}

/// A layout that records the first baseline each subview reports and places each at the top of `bounds`.
private final class Reports: @unchecked Sendable { var baselines: [Double] = [] }
private struct Recorder: ProposalLayout {
    let reports: Reports
    func sizeThatFits(proposal: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        reports.baselines = subviews.map { $0.sizeThatFits(ProposedSize(width: nil, height: nil)).firstBaseline ?? -1 }
        return LayoutMeasurement(size: SizeD(width: 100, height: 100))
    }
    func placeSubviews(in bounds: LayoutRect, proposal: ProposedSize, subviews: PlacementSubviews) {}
}

/// What one text reports and where its glyph is drawn.
struct BaselineReading {
    /// The first baseline the layout reports, in points from the text's top.
    let reported: Double
    /// The text's top in points.
    let top: Double
    /// The device row the drawn glyph's bottom edge sits on (an `H` has a flat bottom on the baseline).
    let drawnRow: Double
    let scale: Double
}

@MainActor
private func makeFrame(scale: Float, system: (any TextSystem)?) -> Frame {
    Frame(contentSize: Size(width: Pixels(200), height: Pixels(100)), scaleFactor: scale, textSystem: system,
          recordsElementBounds: true)
}

/// One `H` of `size` points under a recording layout, rendered at `scale`.
@MainActor
func readBaseline(size: Double, scale: Float, system: (any TextSystem)?) throws -> BaselineReading {
    let reports = Reports()
    var root = ProposalLayoutContainer(Recorder(reports: reports)) { ProposalText("H").font(size: size) }
    let frame = makeFrame(scale: scale, system: system)
    frame.render(&root)
    let text = try #require(frame.elementBounds[childID([0, 0])], "the text recorded no bounds")
    let glyphs = frame.finalizedScene().glyphs
    try #require(glyphs.count == 1, "one H, one glyph")
    let glyph = glyphs[0]
    return BaselineReading(reported: try #require(reports.baselines.first), top: Double(text.origin.y.value),
                           drawnRow: Double(glyph.bounds.origin.y + glyph.bounds.size.height), scale: Double(scale))
}

private func childID(_ path: [Int]) -> GlobalElementID {
    var id = GlobalElementID.child(of: nil, at: path[0], name: nil)
    for index in path.dropFirst() { id = GlobalElementID.child(of: id, at: index, name: nil) }
    return id
}

/// The systems under test: the portable one everywhere, CoreText's too where it exists.
@MainActor
private func systems() throws -> [(name: String, system: (any TextSystem)?)] {
    var all: [(name: String, system: (any TextSystem)?)] = [("portable", try portableSystem())]
    #if canImport(MetalUIText)
    all.append(("coretext", nil))
    #endif
    return all
}

/// Every glyph raster carries one row of fringe under an `H`'s flat foot: a glyph's bottom edge is its baseline row
/// plus one. Measured on both rasterizers, at every size here, before the fix (record 449).
private let rasterFringe = 1.0

private let sizes: [Double] = [11, 11.5, 13, 17, 26]

/// **DZ-e, ruling TE-AW.** The baseline a text reports is the baseline its glyph is drawn at: the device row of
/// `(top + reported) × scale`. Exact at scales 1 and 2; at 1.5 the row is that value rounded, at most half a device pixel
/// away. Red with the placement's ascent unrounded: at 13, 11.5, 17 pt (CoreText, scale 2) and 11.5, 13, 17 (portable)
/// the drawn row is a device pixel off the reported one.
@MainActor
@Test func theBaselineAReportedIsTheBaselineADrawn() throws {
    for (name, system) in try systems() {
        for scale: Float in [1, 2, 1.5] {
            for size in sizes {
                let r = try readBaseline(size: size, scale: scale, system: system)
                let reportedRow = (r.top + r.reported) * r.scale
                let drawn = r.drawnRow - rasterFringe
                if scale == 1.5 {
                    #expect(abs(drawn - reportedRow) <= 0.5, "\(name) \(size) pt at \(scale): drawn \(drawn) reported \(reportedRow)")
                } else {
                    #expect(drawn == reportedRow, "\(name) \(size) pt at \(scale): drawn \(drawn) reported \(reportedRow)")
                }
            }
        }
    }
}

/// An `HStack(alignment: .firstTextBaseline)` of two texts of different sizes draws both baselines on one device row.
/// Red with the ascent unrounded: the two ascents' fractions differ, so the rows differ by one at 11.5 and 17 pt.
@MainActor
@Test func firstBaselineAlignedTextsShareADrawnRow() throws {
    for (name, system) in try systems() {
        for scale: Float in [1, 2, 1.5] {
            for pair in [(13.0, 26.0), (11.5, 17.0), (11.0, 13.0), (26.0, 11.5)] {
                var root = HStack(alignment: .firstTextBaseline, spacing: Pixels(0)) {
                    ProposalText("H").font(size: pair.0)
                    ProposalText("H").font(size: pair.1)
                }
                let frame = makeFrame(scale: scale, system: system)
                frame.render(&root)
                let glyphs = frame.finalizedScene().glyphs
                try #require(glyphs.count == 2)
                let rows = glyphs.map { $0.bounds.origin.y + $0.bounds.size.height }
                #expect(rows[0] == rows[1], "\(name) \(pair) at \(scale): rows \(rows)")
            }
        }
    }
}
