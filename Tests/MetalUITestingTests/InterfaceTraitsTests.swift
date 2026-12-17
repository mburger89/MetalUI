import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// `UC-A`: `PlatformWindow.interfaceTraits` says whether a window is shown on a desktop or a touch device. `Window` copies it as
// it copies `scenePhase` and stamps the root environment only when it is not `.desktop`; controls read
// `EnvironmentValues.usesTouchStyles`. Each test names the mutation that reddens it.

private struct TraitsReader: Component {
    @Environment(\.interfaceTraits) var traits
    @Environment(\.dynamicTypeSize) var size
    var content: some ElementGroup {
        Text("\(traits.idiom) compact=\(traits.isHorizontallyCompact) size=\(size)")
    }
}

@MainActor private final class BuildLog {
    var builds = 0
    func note(_ value: Bool) -> Bool { builds += 1; return value }
}

private struct CompactReader: Component, Equatable {
    @Environment(\.interfaceTraits) var traits
    let log: BuildLog
    var content: some ElementGroup { Text("compact=\(log.note(traits.isHorizontallyCompact))") }
    /// Always equal, so the occurrence is replayed unless the environment fingerprint says otherwise.
    nonisolated static func == (_: CompactReader, _: CompactReader) -> Bool { true }
}

private func touch(compact: Bool = false, size: PlatformInterfaceTraits.TextSize = .large) -> PlatformInterfaceTraits {
    PlatformInterfaceTraits(idiom: .touch, isHorizontallyCompact: compact, textSize: size)
}

/// **A desktop window has desktop traits**, the environment's default included. Mutation: the key's default is `.touch`.
@Test @MainActor func aDesktopWindowHasDesktopTraits() throws {
    let w = try harnessWindow { VStack(spacing: 0) { TraitsReader() } }
    _ = try w.element(label: "desktop compact=false size=large")
    #expect(w.platformWindow.interfaceTraits == .desktop)
    #expect(EnvironmentValues().interfaceTraits == .desktop)
    #expect(!EnvironmentValues().usesTouchStyles)
    #expect(PlatformInterfaceTraits.touch.idiom == .touch)
}

/// **Touch traits given to the platform window reach the environment**, and `usesTouchStyles` is true.
/// Mutation: drop the stamp line in `buildAndAdoptFrame`.
@Test @MainActor func touchTraitsReachTheEnvironment() throws {
    let w = try harnessWindow(options: .init(interfaceTraits: touch(compact: true))) { VStack(spacing: 0) { TraitsReader() } }
    _ = try w.element(label: "touch compact=true size=large")
}

/// **A change redraws once and a repeat does not** (`scenePhase`'s reason). Mutation: drop the `didSet` guard on
/// `Window.interfaceTraits`.
@Test @MainActor func aTraitChangeRedrawsOnceAndARepeatDoesNot() throws {
    let w = try harnessWindow { VStack(spacing: 0) { Text("x") } }
    w.platformWindow.simulateInterfaceTraits(.desktop)
    #expect(!w.window.needsRedraw)
    w.platformWindow.simulateInterfaceTraits(touch())
    #expect(w.window.needsRedraw)
    w.tick()
    #expect(!w.window.needsRedraw)
    w.platformWindow.simulateInterfaceTraits(touch())
    #expect(!w.window.needsRedraw)
    w.setInterfaceTraits(touch(compact: true))
    _ = try w.element(label: "x")
}

/// **The system text size becomes `dynamicTypeSize` unless the app set one.** Mutation: stamp it always (the app's
/// `.small` becomes `.xxLarge`).
@Test @MainActor func theSystemTextSizeIsTheDynamicTypeSizeUnlessTheAppSetOne() throws {
    let w = try harnessWindow(options: .init(interfaceTraits: touch(size: .xxLarge))) { VStack(spacing: 0) { TraitsReader() } }
    _ = try w.element(label: "touch compact=false size=xxLarge")
    let app = try harnessWindow(options: .init(interfaceTraits: touch(size: .xxLarge))) { VStack(spacing: 0) { TraitsReader() } }
    app.window.environment.dynamicTypeSize = .small
    app.window.setNeedsRedraw(); app.tick()
    _ = try app.element(label: "touch compact=false size=small")
    // A system change moves the first window's.
    w.setInterfaceTraits(touch(size: .accessibility3))
    _ = try w.element(label: "touch compact=false size=accessibility3")
}

@MainActor private let buildLog = BuildLog()

private struct RetainedHost: Component {
    var content: some ElementGroup { CompactReader(log: buildLog).equatable() }
}

/// **A trait change reaches an `.equatable()` subtree that an idle redraw does not rebuild.** Mutation: drop the stamp
/// (red, as in `touchTraitsReachTheEnvironment`). Writing a constant reading in `stampInterfaceTraits` does NOT redden it:
/// the occurrence is rebuilt on a trait change whatever the reading says (retained trace: a `serial` miss), so the test
/// cannot tell the fingerprint's reading from the other cause; recorded in `UC-A`.
@Test @MainActor func theStampReachesARetainedSubtree() throws {
    let w = try harnessWindow(options: .init(interfaceTraits: touch())) { VStack(spacing: 0) { RetainedHost() } }
    _ = try w.element(label: "compact=false")
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
    let settled = buildLog.builds
    w.window.setNeedsRedraw(); w.tick()
    #expect(buildLog.builds == settled, "the occurrence is retained: an idle redraw does not rebuild it")
    w.setInterfaceTraits(touch(compact: true))
    _ = try w.element(label: "compact=true")
    #expect(buildLog.builds > settled, "builds \(buildLog.builds) settled \(settled)")
    w.setInterfaceTraits(touch())
    _ = try w.element(label: "compact=false")
}
