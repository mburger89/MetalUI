import Foundation
import MetalUICore
import MetalUITextSystem

// Clickable text links (round 4 item R4-4 PR D; rulings `LI-A`…; divergence 150 retired). A `Text` with a link run
// registers one click region per laid-out piece of the run in prepaint, and one accessibility link per run. A text
// with no link run takes none of this (`RT-M`: it is one `contains` over its runs).

extension Text {
    /// Whether any run carries a destination: the one test a plain `Text`'s prepaint pays (`LI-A`).
    var hasLinkRun: Bool {
        guard case .runs(let runs) = content else { return false }
        return runs.contains { $0.link != nil }
    }
}

/// The walk from a run to an end of its link: **one link is the adjacent runs with the same destination** (`BM-V`). It
/// runs once per laid-out piece of a link and once more per link while a client collects, and allocates nothing.
@MainActor
enum LinkRuns {
    /// Test hook: how many times each walk is made, 1 in an app. The cost test's control differs only in this, so a
    /// frame that walks more often allocates the same exactly while the walk allocates nothing (record 547).
    package static var testingWalks = 1
    /// Test hook: the steps the walks have taken, so the cost test cannot pass with no walk in its frame.
    package static var testingSteps = 0

    /// The last run reached from `run` going by `step` (-1 to the link's first run, 1 to its last).
    ///
    /// Integer comparisons and a `repeat` only: a `Range` iterated or asked `contains` here allocated once a walk in a
    /// debug build on CI's toolchain (record 547).
    static func end(of run: Int, in paints: [TextRunPaint], by step: Int) -> Int {
        var at = run
        var left = testingWalks
        repeat {
            at = run
            while true {
                let next = at + step
                guard next >= 0, next < paints.count, paints[next].link == paints[run].link else { break }
                at = next
                testingSteps += 1
            }
            left -= 1
        } while left > 0
        return at
    }
}

extension Frame {
    /// Registers the link regions of `resolved`, laid out exactly as paint lays it out (`origin`, `width`, `height` are
    /// paint's own; the layout call is the same one, so `RichTextPaint`'s segments and these agree, `LI-B`).
    ///
    /// - one hitbox per segment (a run wrapped over two lines, or a bidi run with two visual pieces, has several),
    ///   each the segment's `minX`..`maxX` by its **line's** box, under one numbered child id per resolved run
    ///   (`$link<n>`), so a press on one piece and a release on another of the same run still opens it;
    /// - each through `registerHandlers`, so the disabled, `allowsHitTesting`, clip and translation gates are the
    ///   ordinary ones (`LI-A`), with the pointing-hand style on the region (`LI-F`);
    /// - **one link is the adjacent runs with the same destination** (`BM-V`): a styled link (bold or code inside it)
    ///   is several runs under the first one's id, one link element and one pressed id;
    /// - one accessibility link per link, labelled with its whole text, framed by the union of its pieces (probe
    ///   `LK12`: SwiftUI publishes one link element for a wrapped run), and only while a client collects.
    ///
    /// A destination `URL` cannot parse registers nothing (it could be neither opened nor handed to an action).
    @MainActor
    func registerTextLinks(_ resolved: ResolvedRichText, id: GlobalElementID, origin: Point<Pixels>,
                           width: Double, height: Double, action: OpenURLAction, link setting: TextLinkSetting? = nil) {
        guard resolved.paints.contains(where: { $0.link != nil }) else { return }
        let laid = styledTextLines(resolved, system: textSystem, wrappingAt: width, height: height)
        let x = Double(origin.x.value), y = Double(origin.y.value)
        let layout = textSystem.layOut(resolved.text, wrappingAt: width, options: laid.options, origin: (x: x, y: y),
                                       scaleFactor: scaleFactor)
        let lines = layout.measurement.lines
        var unions: [Int: (id: GlobalElementID, minX: Double, minY: Double, maxX: Double, maxY: Double)] = [:]
        var order: [Int] = []
        for segment in layout.segments {
            guard let destination = resolved.paints[segment.run].link, let url = URL(string: destination) else { continue }
            let line = lines[segment.line]
            let top = y + line.top
            let head = LinkRuns.end(of: segment.run, in: resolved.paints, by: -1)   // the link's first run
            let runID = GlobalElementID.child(of: id, at: head, name: ElementID("$link\(head)"))
            var handlers = Handlers()
            handlers.onClick = { action(url) }
            let pointer = PointerAttachment(scrollWheel: nil, style: .link)
            handlers.pointer = pointer
            // Under a `.textLinkHandler` (`LI-H`): its help and menu ride a contextual region that declares no menu, so a
            // retained row still moves (`RK-AW`); the hover key is carried only when the underline is asked for.
            if let setting {
                handlers.contextual = ContextualAttachment(link: TextLinkTarget(url: url, handler: setting.handler))
                if setting.underlinesOnHover { pointer.linkKey = textLinkKey(runID) }
            }
            let piece = Bounds(origin: Point(x: Pixels(Float(segment.minX)), y: Pixels(Float(top))),
                               size: Size(width: Pixels(Float(segment.maxX - segment.minX)),
                                          height: Pixels(Float(line.height))))
            registerHandlers(handlers, at: piece, id: runID, accessibleText: nil, synthesizesAccessibility: false)
            if var known = unions[head] {
                known.minX = Swift.min(known.minX, segment.minX)
                known.maxX = Swift.max(known.maxX, segment.maxX)
                known.minY = Swift.min(known.minY, top)
                known.maxY = Swift.max(known.maxY, top + line.height)
                unions[head] = known
            } else {
                unions[head] = (runID, segment.minX, top, segment.maxX, top + line.height)
                order.append(head)
            }
        }
        guard collectsAccessibility, !order.isEmpty else { return }
        // Each link's text: the UTF-16 span of its runs in the whole string.
        var starts: [Int] = []
        var offset = 0
        for run in resolved.text.runs {
            starts.append(offset)
            offset += run.length
        }
        let units = Array(resolved.text.string.utf16)
        for run in order {
            guard let union = unions[run] else { continue }
            let last = LinkRuns.end(of: run, in: resolved.paints, by: 1)
            let lower = starts[run], upper = starts[last] + resolved.text.runs[last].length
            let label = String(decoding: units[lower..<upper], as: UTF16.self)
            let bounds = Bounds(origin: Point(x: Pixels(Float(union.minX)), y: Pixels(Float(union.minY))),
                                size: Size(width: Pixels(Float(union.maxX - union.minX)),
                                           height: Pixels(Float(union.maxY - union.minY))))
            var node = AXNode(label: label)
            node.declarations.addedTraits.insert(.isLink)   // the published role is `.link` (`publishedRole`)
            if let setting, let url = resolved.paints[run].link.flatMap(URL.init(string:)) {
                node.declarations.hint = setting.handler.help(for: url)
            }
            recordAccessibility(text: nil, declared: node, at: bounds, id: union.id)
        }
    }
}
