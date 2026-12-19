import Foundation
import MetalUI
import MetalUIScene
import MetalUITestSupport
import MetalUITesting
import Testing

// Record 513 (ruling `PF-O`, Bismuth's report): a test run that makes many fresh `TestWindow`s with `.shadow` and `.blur`
// paid for the CPU box blur in an unoptimized build, though a headless window reads no pixel. The fixture is Bismuth's shape:
// a 600 x 400 window of three 300 x 80 cards (radii 12, 8 and 20) carrying a shadow, a blur and a material with a shadow,
// ticked three frames, no pixel read. Text-free, so the counts are the same on every platform's text system.

private let pageSize = Size(width: Pixels(600), height: Pixels(400))

@MainActor private func bismuthPage() -> some Element {
    VStack(spacing: Pixels(12)) {
        Color.white.frame(width: Pixels(300), height: Pixels(80)).cornerRadius(Pixels(12))
            .shadow(color: .black, radius: Pixels(10), y: Pixels(4))
        Color.blue.frame(width: Pixels(300), height: Pixels(80)).cornerRadius(Pixels(8)).blur(radius: Pixels(4))
        Color.clear.frame(width: Pixels(300), height: Pixels(80)).background(.regularMaterial).cornerRadius(Pixels(20))
            .shadow(color: .black, radius: Pixels(16), y: Pixels(8))
    }
}

@MainActor private func plainPage() -> some Element {
    VStack(spacing: Pixels(12)) {
        Color.white.frame(width: Pixels(300), height: Pixels(80)).cornerRadius(Pixels(12))
        Color.blue.frame(width: Pixels(300), height: Pixels(80)).cornerRadius(Pixels(8))
    }
}

/// What a fresh window's frames cost: the CPU work each frame reports (rasterized and blurred pixels, element requests).
@MainActor private func frames<Root: Element>(_ count: Int = 3, @ElementBuilder _ content: @escaping @MainActor () -> Root)
throws -> (window: TestWindow, work: [FrameWork]) {
    let w = try TestWindow(size: pageSize, textSystem: harnessTextSystem, content: content)
    for _ in 0..<(count - 1) { w.window.setNeedsRedraw(); w.tick() }
    return (w, w.frameWork)
}

/// FNV-1a over every texture the frame references (the blurred shadow and blur images included), its size and its bytes.
@MainActor private func textureHash(_ w: TestWindow) -> (textures: Int, hash: UInt64) {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    func mix(_ v: UInt64) { hash = (hash ^ v) &* 0x0000_0100_0000_01b3 }
    var count = 0
    func walk(_ scene: Scene) {
        for t in scene.textures {
            count += 1
            mix(UInt64(t.width)); mix(UInt64(t.height))
            for b in t.pixels { mix(UInt64(b)) }
        }
        for g in scene.groupScenes { walk(g) }
    }
    walk(w.scene)
    return (count, hash)
}

/// The CPU work of the fixture, frame by frame, equal to master's (the change is the speed of the blur, not its amount).
/// First frame: 153,792 pixels blurred and 144,000 rasterized, over the three cards; the next frames hit the window's cache
/// and do none. Mutations: `RasterCache.noteBlurred` counting twice reddens the first arm; a shadow key that carries the frame
/// number (a cache that never hits) reddens the steady arms.
@Test @MainActor func aNoReadbackPageBlursWhatItDidAndOnlyOnItsFirstFrame() throws {
    let r = try frames { bismuthPage() }
    try #require(r.work.count == 3)
    #expect(r.work.map(\.blurredPixels) == [153_792, 0, 0], "\(r.work.map(\.blurredPixels))")
    #expect(r.work.map(\.rasterizedPixels) == [144_000, 0, 0], "\(r.work.map(\.rasterizedPixels))")
    #expect(r.work.map(\.elementRequests) == [6, 6, 6], "\(r.work.map(\.elementRequests))")
}

/// The cache is the window's own: a second fresh window blurs its page again (Bismuth makes hundreds of windows, so each pays
/// once). Mutation: a process-wide cache would make the second arm 0 and this red.
@Test @MainActor func everyFreshWindowBlursItsOwnPageOnce() throws {
    for _ in 0..<3 {
        let r = try frames { bismuthPage() }
        #expect(r.work.map(\.blurredPixels) == [153_792, 0, 0])
    }
}

/// The blurred bytes are master's: a hash of every texture the first frame references (three: the two shadows and the blur),
/// taken on master's loops and equal on the rewritten ones. Mutations (each reddens this, `theFastBoxBlurEqualsTheReferenceByteForByte`
/// and `aPooledBoxBlurEqualsTheReferenceByteForByte`): the running sum's lead one short (`k < lead`), the narrowing clamp
/// at 254, a stale plane (no zero-fill).
@Test @MainActor func theBlurredTexturesAreMastersBytes() throws {
    let r = try frames { bismuthPage() }
    let (count, hash) = textureHash(r.window)
    #expect(count == 3)
    #expect(hash == 784_892_524_681_864_097, "\(hash)")
}

/// An app with no blur or shadow pays nothing for any of this: its frames do no CPU raster work, ask 4 elements and a steady
/// frame allocates at most master's 205 (SWIFT_DETERMINISTIC_HASHING=1 pins allocations as the sibling cost tests do).
@Test @MainActor func aPageWithNoBlurOrShadowCostsWhatItDid() throws {
    let p = try frames { plainPage() }
    #expect(p.work.map(\.blurredPixels) == [0, 0, 0])
    #expect(p.work.map(\.rasterizedPixels) == [0, 0, 0])
    #expect(p.work.map(\.elementRequests) == [4, 4, 4])
    #if canImport(Darwin)
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        let w = p.window
        let steady = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
        #expect(steady <= 205, "a steady plain frame: \(steady)")
    }
    #endif
}

#if canImport(Darwin)
/// The blur page's allocations: a steady frame at most master's 597, and a fresh window's whole first run (three frames, the
/// three blurs) 406,352 against master's 4,508,843 in this unoptimized build, the unoptimized zero-fill of the blur's planes
/// having appended one element at a time. Mutation: `RasterScratch.zero` back to `removeAll(keepingCapacity:)` and
/// `append(contentsOf: repeatElement(0, count:))` reddens the second.
@Test @MainActor func aBlurPageAllocatesAtMostWhatTheRewrittenBlurDoes() throws {
    guard ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" else { return }
    let r = try frames { bismuthPage() }
    let w = r.window
    let steady = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
    #expect(r.window.lastFrameWork.elementRequests == 6)
    #expect(steady <= 597, "a steady blur page frame: \(steady)")
    let first = try #require(countAllocations { _ = try? frames { bismuthPage() } })
    #expect(first <= 410_000, "a fresh blur window's first three frames: \(first)")
}
#endif

/// The timing of record 513, gated like the other measurements (`METALUI_BLUR_TIMING=1`; `FIXN` windows, default 50): wall time
/// of that many fresh windows of the fixture, three frames each.
@Test @MainActor func timeTheFixture() throws {
    guard ProcessInfo.processInfo.environment["METALUI_BLUR_TIMING"] == "1" else { return }
    let n = Int(ProcessInfo.processInfo.environment["FIXN"] ?? "50") ?? 50
    let clock = ContinuousClock()
    let start = clock.now
    for _ in 0..<n { _ = try frames { bismuthPage() } }
    print("TIMING \(n) windows: \(clock.now - start)")
}
