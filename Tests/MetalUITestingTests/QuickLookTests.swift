import Foundation
import MetalUI
import MetalUIPlatform
import MetalUITesting
import Observation
import Testing

// `.quickLookPreview` read at the seam (ruling `SV-BD`, record 512; probe
// `docs/probes/swiftui-quick-look-preview.swift` `Q1`..`Q7`): the files and the
// index the window asks its platform for, and the user's closing and paging
// answered as a platform answers, queued `InputEvent`s. PLAIN imports.

@Observable @MainActor private final class QuickLookModel {
    var url: URL?
    var shown = false

    var binding: Binding<URL?> { Binding(get: { self.url }, set: { self.url = $0 }) }
}

/// A frame after a model write. Off Apple platforms an `@Observable` write dirties the window asynchronously, so a
/// bare `tick()` would draw nothing; the explicit redraw makes the frame the same on macOS, Linux and Windows.
@MainActor private func settle(_ w: TestWindow) {
    w.window.setNeedsRedraw()
    w.tick()
}

private let fileA = URL(fileURLWithPath: "/tmp/ql/a.txt")
private let fileB = URL(fileURLWithPath: "/tmp/ql/b.txt")
private let fileC = URL(fileURLWithPath: "/tmp/ql/c.txt")

@MainActor private func singleTree(_ m: QuickLookModel) -> some Element {
    VStack(spacing: 0) {
        Button("Preview") {}.quickLookPreview(m.binding)
    }
}

@MainActor private func listTree(_ m: QuickLookModel, items: [URL]) -> some Element {
    VStack(spacing: 0) {
        Button("Preview") {}.quickLookPreview(m.binding, in: items)
    }
}

/// **Q1** Setting the URL asks the platform to preview it; another URL replaces the item in the same preview; `nil`
/// hides it. Mutation: `reconcileQuickLook` compares nothing (every frame asks), or never hides.
@Test @MainActor func aURLOpensTheSeamsPreviewAndNilHidesIt() throws {
    let m = QuickLookModel()
    let w = try harnessWindow { singleTree(m) }
    #expect(w.quickLookPreview == nil)
    #expect(w.platformQuickLookRequests.isEmpty)
    m.url = fileA; settle(w)
    #expect(w.quickLookPreview == PlatformQuickLook(urls: [fileA], index: 0))
    settle(w); settle(w)
    #expect(w.platformQuickLookRequests.count == 1, "an unchanged preview asks nothing again")
    m.url = fileB; settle(w)
    #expect(w.quickLookPreview == PlatformQuickLook(urls: [fileB], index: 0))
    #expect(w.platformQuickLookRequests.count == 2)
    #expect(w.platformQuickLookHides == 0, "a new URL replaces the item, no hide")
    m.url = nil; settle(w)
    #expect(w.quickLookPreview == nil)
    #expect(w.platformQuickLookHides == 1)
    settle(w)
    #expect(w.platformQuickLookHides == 1)
    m.url = fileA; settle(w)
    #expect(w.quickLookPreview == PlatformQuickLook(urls: [fileA], index: 0), "setting it again reopens (Q2)")
}

/// **Q2** The user closing the preview writes the binding `nil`, and the window asks the platform to hide nothing.
/// Mutation: the event ignored.
@Test @MainActor func theUserClosingThePreviewWritesTheBindingNil() throws {
    let m = QuickLookModel()
    let w = try harnessWindow { singleTree(m) }
    m.url = fileA; settle(w)
    try w.closeQuickLookPreview()
    #expect(m.url == nil)
    #expect(w.platformQuickLookHides == 0, "the platform already closed it")
    #expect(w.platformQuickLookRequests.count == 1)
    #expect(throws: TestHarnessError.nothingPresented("Quick Look preview")) { try w.closeQuickLookPreview() }
}

/// **Q3** The list form asks for every item, opened on the selection's index; the user's paging writes the selection and
/// asks the platform for nothing; a selection written from code moves the preview. Mutation: the index always 0, or the
/// paging not written.
@Test @MainActor func theListFormFollowsTheSelectionBothWays() throws {
    let m = QuickLookModel()
    let items = [fileA, fileB, fileC]
    let w = try harnessWindow { listTree(m, items: items) }
    m.url = fileB; settle(w)
    #expect(w.quickLookPreview == PlatformQuickLook(urls: items, index: 1))
    try w.pageQuickLookPreview(to: 2)
    #expect(m.url == fileC)
    #expect(w.platformQuickLookRequests.count == 1, "the platform already shows index 2: nothing asked back")
    m.url = fileA; settle(w)
    #expect(w.quickLookPreview == PlatformQuickLook(urls: items, index: 0))
    #expect(w.platformQuickLookRequests.count == 2)
    #expect(w.platformQuickLookHides == 0)
    try w.pageQuickLookPreview(to: 7)   // outside the list: nothing
    #expect(m.url == fileA)
    m.url = nil; settle(w)
    #expect(w.quickLookPreview == nil)
}

/// **Q4** A selection that is not among the items opens the first and is rewritten to it. Mutation: the selection left.
@Test @MainActor func aSelectionOutsideTheItemsOpensTheFirstAndIsRewritten() throws {
    let m = QuickLookModel()
    let w = try harnessWindow { listTree(m, items: [fileA, fileB]) }
    m.url = fileC; settle(w); settle(w)
    #expect(w.quickLookPreview == PlatformQuickLook(urls: [fileA, fileB], index: 0))
    #expect(m.url == fileA)
    #expect(w.platformQuickLookRequests.count == 1)
}

/// **Q6** The modifier leaving the tree while the preview is open leaves it open and the binding alone; the user's close
/// afterwards writes nothing. Mutation: a removed record hides the preview.
@Test @MainActor func removingTheModifierLeavesTheOpenPreviewAlone() throws {
    let m = QuickLookModel()
    let w = try harnessWindow {
        VStack(spacing: 0) {
            if m.shown { Button("Preview") {} } else { Button("Preview") {}.quickLookPreview(m.binding) }
        }
    }
    m.url = fileA; settle(w)
    #expect(w.quickLookPreview != nil)
    m.shown = true; settle(w); settle(w)
    #expect(w.quickLookPreview == PlatformQuickLook(urls: [fileA], index: 0))
    #expect(w.platformQuickLookHides == 0)
    #expect(m.url == fileA)
    try w.closeQuickLookPreview()
    #expect(m.url == fileA, "no modifier is left to write the close to")
}

/// A platform with no Quick Look (SDL) gets the binding written `nil` and keeps no preview. Mutation: the answer ignored.
@Test @MainActor func aPlatformWithoutQuickLookClearsTheBinding() throws {
    var options = HeadlessPlatformWindow.Options()
    options.showsQuickLook = false
    let m = QuickLookModel()
    let w = try harnessWindow(options: options) { singleTree(m) }
    m.url = fileA; settle(w); settle(w)
    #expect(m.url == nil)
    #expect(w.quickLookPreview == nil)
    #expect(w.platformQuickLookRequests.count == 1, "asked once, not every frame")
}

/// A preview holds no dialog slot: an importer shows while a preview is open, and the preview does not block a second
/// importer. Mutation: `holdsNoSlot` drops `isQuickLook`.
@Test @MainActor func aPreviewDoesNotBlockADialog() throws {
    let m = QuickLookModel()
    let w = try harnessWindow {
        VStack(spacing: 0) {
            Button("Preview") {}.quickLookPreview(m.binding)
                .fileImporter(isPresented: Binding(get: { m.shown }, set: { m.shown = $0 }),
                              allowedContentTypes: [.json]) { _ in }
        }
    }
    m.url = fileA; m.shown = true; settle(w); settle(w)
    #expect(w.quickLookPreview != nil)
    #expect(w.presentedFileDialog != nil)
}
