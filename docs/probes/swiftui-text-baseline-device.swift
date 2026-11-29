// SwiftUI probe: is the baseline a Text reports rounded to a point or to a
// device pixel, and is its ink drawn at that reported baseline (DZ-e, ruling
// TE-AW in docs/superpowers/2026-09-28-text-semantics-decisions.md)? A
// companion to `swiftui-text-semantics.swift` B1, which measured the guide at
// displayScale 2 only.
//
// HOW TO RUN, from the repository root:
//
//   xcrun swiftc docs/probes/swiftui-text-baseline-device.swift -o /tmp/baseline-device && /tmp/baseline-device
//
// For each system size and each scale in 1, 1.5, 2, 3 it prints (a) the
// `.firstTextBaseline` guide of `Text("H")` under `\.displayScale` = scale
// and (b) the device row the ink of an `H` (a flat-bottomed capital) ends on,
// from `ImageRenderer` at that scale: `inkBottom` is the first row below the
// ink whose coverage is under 1/8, `partial` the coverage of the row above it
// (1.0 means the bottom edge is crisp on a device row, less means it is
// anti-aliased across two).
//
// RECORDED OUTPUT (2026-11-28, macOS 27.2, Xcode's Swift 6.4):
//
//     size 11.0 (AppKit ascender 10.634765625)
//       scale 1.0: guide=11.0 guide*scale=11.0 inkBottom=11 partial=1.00
//       scale 1.5: guide=11.333333333333332 guide*scale=17.0 inkBottom=17 partial=1.00
//       scale 2.0: guide=11.0 guide*scale=22.0 inkBottom=22 partial=1.00
//       scale 3.0: guide=11.0 guide*scale=33.0 inkBottom=33 partial=1.00
//     size 11.5 (AppKit ascender 11.1181640625)
//       scale 1.0: guide=11.0 guide*scale=11.0 inkBottom=11 partial=1.00
//       scale 1.5: guide=11.333333333333332 guide*scale=17.0 inkBottom=17 partial=1.00
//       scale 2.0: guide=11.0 guide*scale=22.0 inkBottom=22 partial=1.00
//       scale 3.0: guide=11.0 guide*scale=33.0 inkBottom=33 partial=1.00
//     size 13.0 (AppKit ascender 12.568359375)
//       scale 1.0: guide=13.0 guide*scale=13.0 inkBottom=13 partial=0.91
//       scale 1.5: guide=13.333333333333332 guide*scale=20.0 inkBottom=20 partial=1.00
//       scale 2.0: guide=13.0 guide*scale=26.0 inkBottom=26 partial=1.00
//       scale 3.0: guide=13.0 guide*scale=39.0 inkBottom=39 partial=1.00
//     size 17.0 (AppKit ascender 16.435546875)
//       scale 1.0: guide=16.0 guide*scale=16.0 inkBottom=16 partial=1.00
//       scale 1.5: guide=16.0 guide*scale=24.0 inkBottom=24 partial=1.00
//       scale 2.0: guide=16.0 guide*scale=32.0 inkBottom=32 partial=1.00
//       scale 3.0: guide=16.0 guide*scale=48.0 inkBottom=48 partial=1.00
//     size 26.0 (AppKit ascender 25.13671875)
//       scale 1.0: guide=25.0 guide*scale=25.0 inkBottom=25 partial=1.00
//       scale 1.5: guide=25.333333333333332 guide*scale=38.0 inkBottom=38 partial=1.00
//       scale 2.0: guide=25.0 guide*scale=50.0 inkBottom=50 partial=1.00
//       scale 3.0: guide=25.0 guide*scale=75.0 inkBottom=75 partial=1.00
//
// READING. The guide is the point-rounded ascent (`round(AppKit ascender)`: 10.635 to 11,
// 11.118 to 11, 12.568 to 13, 16.436 to 16, 25.137 to 25) snapped to the device grid: at the
// integer scales it is that integer; at scale 1.5 it is the next device pixel (11 is 16.5 px and
// reports 17 px, 13 is 19.5 px and reports 20, 25 is 37.5 px and reports 38, 16 is 24 px and stays).
// It is not `round(ascent * scale) / scale` (10.635 at 1.5 would be 16 px). And the ink is drawn
// ON the reported baseline: `inkBottom` equals `guide * scale` in every row (the 0.91 at 13 pt,
// scale 1 is anti-aliasing of the bottom row, not a different row). So SwiftUI's reported baseline
// and drawn baseline are the same device row (`TE-AW`).

import AppKit
import SwiftUI

nonisolated(unsafe) var log: [String: CGFloat] = [:]

struct Measure: Layout {
    let key: String
    func sizeThatFits(proposal _: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        log[key] = subviews[0].dimensions(in: .unspecified)[.firstTextBaseline]
        return subviews[0].sizeThatFits(.unspecified)
    }
    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: .unspecified)
    }
}

@MainActor
func guide(_ size: CGFloat, scale: CGFloat) -> CGFloat {
    log["g"] = nil
    let host = NSHostingView(rootView: Measure(key: "g") {
        Text("H").font(.system(size: size))
    }.environment(\.displayScale, scale))
    _ = host.fittingSize
    return log["g"] ?? -1
}

@MainActor
func ink(_ size: CGFloat, scale: CGFloat) -> (bottom: Int, partial: Double, top: CGFloat)? {
    let view = Text("H").font(.system(size: size)).foregroundStyle(.black)
        .frame(width: 40, height: 60, alignment: .topLeading).background(Color.white)
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    guard let image = renderer.cgImage else { return nil }
    let w = image.width, h = image.height
    var data = [UInt8](repeating: 0, count: w * h * 4)
    let context = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    func rowDark(_ y: Int) -> Double {
        var best = 0.0
        for x in 0..<w { best = max(best, 1 - Double(data[(y * w + x) * 4]) / 255) }
        return best
    }
    var bottom = -1
    for y in 0..<h where rowDark(y) >= 0.125 { bottom = y }
    guard bottom >= 0 else { return nil }
    return (bottom + 1, rowDark(bottom), 0)
}

@MainActor
func run() {
    for size in [11, 11.5, 13, 17, 26] as [CGFloat] {
        let ct = NSFont.systemFont(ofSize: size).ascender
        print("size \(size) (AppKit ascender \(ct))")
        for scale in [1, 1.5, 2, 3] as [CGFloat] {
            let g = guide(size, scale: scale)
            let i = ink(size, scale: scale)
            print("  scale \(scale): guide=\(g) guide*scale=\(g * scale) inkBottom=\(i.map { String($0.bottom) } ?? "-") partial=\(i.map { String(format: "%.2f", $0.partial) } ?? "-")")
        }
    }
}

MainActor.assumeIsolated { run() }
