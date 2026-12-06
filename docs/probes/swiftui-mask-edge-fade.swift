// SwiftUI probe (record 473, `TBS-T`): what `.mask` with a horizontal alpha ramp does to a scroller's content over a backdrop,
// the semantic MetalUI's tab-strip fade over a clear bar follows. Arms M1 (the ramp), M2 (where the ramp is clear the backdrop
// shows, not a colour), M3 (a view beside the masked one is not faded).
//
// HOW TO RUN (ruling SA-O; needs a window server):
//
//   /usr/bin/swift docs/probes/swiftui-mask-edge-fade.swift 2>&1 | grep -v 'Connection\]\|warning:\|deprecated\|^ *[0-9]* |\|^ *|\|note:\|WARNING'
//
// METHOD. A 200 x 20 blue strip (a scroller's content stand-in) masked by `LinearGradient(clear -> black)` over its first 24
// points and black afterwards, over a red backdrop, rendered into an `NSBitmapImageRep` through `NSHostingView.cacheDisplay`;
// the blue channel is read along row 10. A 20 x 20 blue view beside it, unmasked, is M3.
//
// RECORDED 2026-12-05, macOS 27.2.1, Apple Swift 6.4.2, a 1x display, run twice with identical output:
//   M1 blue channel x=0,4,8,12,16,20,23,24,40: 73 110 144 174 203 231 253 255 255 (monotonic, 255 from the ramp's end; the
//      values are SwiftUI's gradient interpolation in its own colour space, not a straight 0..255 line)
//   M2 red channel x=0: 252 (the backdrop shows through where the mask is clear, not a flat colour)
//   M3 the unmasked neighbour reads blue 255 at its first and last column
// The reading: an alpha mask multiplies the content's alpha, so the tabs dissolve into whatever lies behind (SwiftUI's own
// answer for a clear bar). MetalUI draws the same ramp in 12 steps of 2 points (`ScrollEdgeFade`).
import AppKit
import SwiftUI

@MainActor func run() {
    let ramp = LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: UnitPoint(x: 24.0 / 200.0, y: 0.5))
    let view = HStack(spacing: 0) {
        Color.blue.frame(width: 200, height: 20).mask(ramp.frame(width: 200, height: 20))
        Color.blue.frame(width: 20, height: 20)
    }
    .frame(width: 220, height: 20)
    .background(Color.red)
    let host = NSHostingView(rootView: view)
    host.frame = NSRect(x: 0, y: 0, width: 220, height: 20)
    host.layoutSubtreeIfNeeded()
    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { print("no rep"); return }
    host.cacheDisplay(in: host.bounds, to: rep)
    func px(_ x: Int) -> (r: Int, b: Int) {
        let c = rep.colorAt(x: x, y: 10)?.usingColorSpace(.sRGB)
        return (Int(((c?.redComponent ?? 0) * 255).rounded()), Int(((c?.blueComponent ?? 0) * 255).rounded()))
    }
    print("M1", [0, 4, 8, 12, 16, 20, 23, 24, 40].map { px($0).b })
    print("M2", px(0).r)
    print("M3", px(200).b, px(219).b)
}
MainActor.assumeIsolated { run() }
