import Testing
import Foundation
import Observation
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
@testable import MetalUI

// `.documentEdited(_:)` and `.navigationDocument(_: URL?)` (ruling `AS-V`, probe
// `docs/probes/swiftui-document-edited.sh`), and the live following of `.navigationTitle` and
// `.navigationDocument` over an `@Observable` model (the same ruling's item 4). Headless over `FakePlatform`.
// The edited state is compared with what the platform was last sent, so an unchanged frame makes no call.

private func px(_ v: Float) -> Pixels { Pixels(v) }
private let fileA = URL(fileURLWithPath: "/tmp/a.plexus")
private let fileB = URL(fileURLWithPath: "/tmp/b.plexus")

@Observable @MainActor private final class DocModel {
    var edited = false
    var title = "one"
    var url: URL? = URL(fileURLWithPath: "/tmp/a.plexus")
    var mode = 0
}

@MainActor private func box() -> some Element { Box().frame(width: px(10), height: px(10)) }

@MainActor
private func open(_ app: App, @ElementBuilder _ build: @escaping @MainActor () -> some ElementGroup) throws -> Window {
    try app.openWindow(title: "Window", size: Size(width: px(64), height: px(64)),
                       startsDisplayLink: false) { Column { build() } }
}

/// The dot follows an observed flag, set and cleared, and a rebuild with no change sends nothing.
/// Mutation: `adoptShellPreferences` does not call `reconcileDocumentEdited` (red); the modifier's report is dropped (red).
@MainActor
@Test func theDotFollowsAnObservedFlagThroughTheModifier() throws {
    let (app, platform) = try shellApp()
    let model = DocModel()
    let window = try open(app) { box().documentEdited(model.edited) }
    let fake = try #require(platform.openedWindows.last)
    #expect(fake.documentEditedCalls.isEmpty, "a clean window never tells the platform")
    model.edited = true
    window.drawFrameIfNeeded()
    #expect(fake.documentEditedCalls == [true])
    #expect(window.isDocumentEdited)
    model.edited = false
    window.drawFrameIfNeeded()
    #expect(fake.documentEditedCalls == [true, false])
    #expect(!window.isDocumentEdited)
}

/// An unchanged value makes no platform call, however many frames are drawn.
/// Mutation: send on every adopt (red).
@MainActor
@Test func anUnchangedEditedStateMakesNoPlatformCall() throws {
    let (app, platform) = try shellApp()
    let model = DocModel()
    model.edited = true
    let window = try open(app) { box().documentEdited(model.edited) }
    let fake = try #require(platform.openedWindows.last)
    #expect(fake.documentEditedCalls == [true], "in the first presented frame")
    for _ in 0..<4 { window.setNeedsRedraw(); window.drawFrameIfNeeded() }
    window.isDocumentEdited = true   // the property's value is shadowed and equals the effective one
    #expect(fake.documentEditedCalls == [true])
}

/// Inner beats outer, the first sibling beats the second (post-order, as the title).
/// Mutation: the last report wins (siblings red); outer wins (nesting red).
@MainActor
@Test func theNearestEditedWriterWins() throws {
    let (app, platform) = try shellApp()
    let model = DocModel()
    let window = try open(app) {
        if model.mode == 0 { Column { box().documentEdited(true) }.documentEdited(false) }
        if model.mode == 1 { box().documentEdited(false); box().documentEdited(true) }
    }
    let fake = try #require(platform.openedWindows.last)
    #expect(fake.documentEditedCalls == [true], "the inner modifier beats the enclosing one")
    model.mode = 1
    window.drawFrameIfNeeded()
    #expect(fake.documentEditedCalls == [true, false], "the first sibling beats the second")
}

/// The modifier beats the imperative property, and the property shows again when the modifier leaves.
/// Mutation: the property wins; the removal keeps the modifier's value (red).
@MainActor
@Test func theModifierBeatsTheImperativePropertyAndRemovalRestoresIt() throws {
    let (app, platform) = try shellApp()
    let model = DocModel()
    let window = try open(app) { if model.mode == 0 { box().documentEdited(false) } else { box() } }
    let fake = try #require(platform.openedWindows.last)
    window.isDocumentEdited = true
    #expect(fake.documentEditedCalls.isEmpty, "the modifier says clean: the property's write sends nothing")
    #expect(!window.isDocumentEdited, "the getter reads the effective state")
    model.mode = 1
    window.drawFrameIfNeeded()
    #expect(fake.documentEditedCalls == [true], "the property's value is back")
    #expect(window.isDocumentEdited)
    model.mode = 0
    window.drawFrameIfNeeded()
    #expect(fake.documentEditedCalls == [true, false])
    window.isDocumentEdited = false
    model.mode = 1
    window.drawFrameIfNeeded()
    #expect(fake.documentEditedCalls == [true, false], "false is false: nothing to send")
}

/// A close handler that asks before closing an edited window sees the modifier's state.
/// Mutation: the getter returns the stored property only (red).
@MainActor
@Test func theCloseAskSeesTheEditedStateFromTheModifier() throws {
    let (app, platform) = try shellApp()
    let model = DocModel()
    let window = try open(app) { box().documentEdited(model.edited) }
    let fake = try #require(platform.openedWindows.last)
    window.onCloseRequest = { [weak window] in window?.isDocumentEdited == true ? .later : .now }
    model.edited = true
    window.drawFrameIfNeeded()
    #expect(!fake.simulateCloseRequest(), "an edited window is asked about, not closed")
    #expect(window.isCloseRequestPending)
    window.replyToCloseRequest(false)
    model.edited = false
    window.drawFrameIfNeeded()
    #expect(fake.simulateCloseRequest(), "a clean one closes")
}

/// `navigationDocument(nil)` clears the represented URL, beats the property, nests like a URL, and a non-file
/// URL is ignored as before. Mutations: nil reports nothing (the property shows: red); nil does not beat an outer URL.
@MainActor
@Test func aNilDocumentClearsTheRepresentedFile() throws {
    let (app, platform) = try shellApp()
    let model = DocModel()
    let window = try open(app) { box().navigationDocument(model.url) }
    let fake = try #require(platform.openedWindows.last)
    window.representedURL = fileB
    #expect(fake.representedPaths == ["/tmp/a.plexus"], "the tree's URL beats the property")
    model.url = nil
    window.drawFrameIfNeeded()
    #expect(fake.representedPaths == ["/tmp/a.plexus", nil], "nil shows no file, not the property's")
    model.url = URL(string: "https://example.com/doc")
    window.drawFrameIfNeeded()
    #expect(fake.representedPaths == ["/tmp/a.plexus", nil], "a non-file URL represents nothing: still none")
    model.url = fileB
    window.drawFrameIfNeeded()
    #expect(fake.representedPaths == ["/tmp/a.plexus", nil, "/tmp/b.plexus"])
}

/// An inner nil beats an outer URL; with no writer the property shows.
@MainActor
@Test func aNilDocumentIsAReportLikeAUrlAndWithoutWritersThePropertyShows() throws {
    let (app, platform) = try shellApp()
    let model = DocModel()
    let window = try open(app) {
        if model.mode == 0 { Column { box().navigationDocument(nil as URL?) }.navigationDocument(fileA) }
        if model.mode == 2 { Column { box().navigationDocument(fileA) }.navigationDocument(nil as URL?) }
    }
    let fake = try #require(platform.openedWindows.last)
    window.representedURL = fileB
    #expect(fake.representedPaths.isEmpty, "inner nil beats the outer URL and the property: \(fake.representedPaths)")
    model.mode = 1
    window.drawFrameIfNeeded()
    #expect(fake.representedPaths.last == .some("/tmp/b.plexus"), "no writer: the property shows")
    model.mode = 2
    window.drawFrameIfNeeded()
    #expect(fake.representedPaths.last == .some("/tmp/a.plexus"), "inner URL beats the outer nil")
}

/// Item 3: title and document follow observed values live, and send only on change.
/// Mutation: `adoptShellPreferences` reads the title from the first build only (red).
@MainActor
@Test func titleAndDocumentFollowObservedValuesLive() throws {
    let (app, platform) = try shellApp()
    let model = DocModel()
    let window = try open(app) { box().navigationTitle(model.title).navigationDocument(model.url) }
    let fake = try #require(platform.openedWindows.last)
    let titles = fake.titleWrites.count
    #expect(fake.title == "one")
    model.title = "two"
    window.drawFrameIfNeeded()
    #expect(fake.title == "two")
    model.url = fileB
    window.drawFrameIfNeeded()
    #expect(fake.representedPaths == ["/tmp/a.plexus", "/tmp/b.plexus"])
    for _ in 0..<3 { window.setNeedsRedraw(); window.drawFrameIfNeeded() }
    #expect(fake.titleWrites.count == titles + 1)
    #expect(fake.representedPaths.count == 2)
}

// MARK: - Cost

#if canImport(Darwin)
/// An app using none of the modifiers: the idle frame's element requests and allocations are master's (measured
/// on master with the same test: 3 requests, 372 allocations; the branch measures the same).
@MainActor
@Test func aWindowWithNoWindowPreferencesCostsWhatItDid() throws {
    let w = try TestWindow(size: Size(width: Pixels(200), height: Pixels(100))) {
        Column { Text("plain"); Box().frame(width: px(10), height: px(10)) }
    }
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    let allocations = countAllocations { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    #expect(w.lastFrameWork.elementRequests == 3, "requests \(w.lastFrameWork.elementRequests)")
    #expect(allocations ?? 0 <= 372, "allocations \(String(describing: allocations))")
}
#endif
