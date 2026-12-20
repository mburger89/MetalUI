import Foundation
import MetalUICore
import MetalUIPlatform

// `.quickLookPreview` (ruling `SV-BD`, record 512; probe
// `docs/probes/swiftui-quick-look-preview.swift` `Q1`..`Q7`). A presentation
// scope of the `.menu` kind (`MN-AK`): its record is noted in layout, the window
// reconciles it after the frame (`reconcileQuickLook`), it holds no dialog slot
// and so neither waits for nor blocks a dialog or an alert. The platform shows
// the one shared preview; what the user does there returns as
// `InputEvent.quickLook` and is written to the binding from input.

/// What a `.quickLookPreview` scope asks for, read in layout (ruling `SV-BD`).
struct QuickLookRequest {
    /// The files to preview, in order.
    let urls: [URL]
    /// The shown file's index; `nil` when the selection is not among `urls`
    /// (`Q4`: the first is shown and the selection rewritten to it).
    let index: Int?
    /// Writes the selection for the file at an index of `urls` (a no-op for
    /// the single-URL form, whose one file is the binding).
    let select: @MainActor (Int) -> Void
}

/// The preview the window has asked its platform for (ruling `SV-BD`): kept
/// on the registry, `nil` while none is open.
struct QuickLookSession {
    var key: PresentationRecord.Key
    var preview: PlatformQuickLook
}

extension PresentationRequest {
    /// Whether this is a `.quickLookPreview` scope rather than a dialog, alert or menu.
    var isQuickLook: Bool { if case .quickLook = self { true } else { false } }
}

extension Window {
    /// After the frame (ruling `SV-BD`; `reconcileMenuBindings`' place, outside
    /// every phase; `reconcilePresentations` finds `live` in its one scan of the records): the first `.quickLookPreview` record whose binding is
    /// non-`nil` is shown — asked of the platform only when the files or the
    /// index differ from what it was last asked (`Q1`: a new URL replaces the
    /// item); a binding that turned `nil` closes it; a record that left the
    /// tree leaves the preview as it is (`Q6`). A platform that cannot show
    /// one gets the binding written `nil`.
    func reconcileQuickLook(_ live: PresentationRecord?) {
        if let live {
            showQuickLook(of: live)
            return
        }
        guard let session = presentations.quickLook else { return }
        presentations.quickLook = nil
        // The record is still there, its binding `nil`: close. Gone (the modifier left): leave it open (`Q6`).
        if presentations.record(for: session.key) != nil { hideQuickLookOnPlatform() }
    }

    /// Shows `live`'s files, or closes what is open when it has none.
    private func showQuickLook(of live: PresentationRecord) {
        guard case .quickLook(let request) = live.request, !request.urls.isEmpty else {
            if presentations.quickLook != nil {
                presentations.quickLook = nil
                hideQuickLookOnPlatform()
            }
            return
        }
        let index = request.index ?? 0
        if request.index == nil {
            StateDispatch.dispatching(to: live.owner) { request.select(0) }
        }
        let preview = PlatformQuickLook(urls: request.urls, index: index)
        if presentations.quickLook?.preview == preview {
            presentations.quickLook?.key = live.key
            return
        }
        if showQuickLookOnPlatform(preview) {
            presentations.quickLook = QuickLookSession(key: live.key, preview: preview)
        } else {
            presentations.quickLook = nil
            StateDispatch.dispatching(to: live.owner) { live.isPresented.wrappedValue = false }
        }
    }

    /// The platform's preview moved or closed on its own (`Q2`, `Q3`), from
    /// input: the binding follows. Nothing when no preview is open or its
    /// modifier left the tree.
    func handleQuickLook(_ event: QuickLookEvent) {
        guard let session = presentations.quickLook,
              let record = presentations.record(for: session.key),
              case .quickLook(let request) = record.request else { return }
        switch event {
        case .closed:
            presentations.quickLook = nil
            StateDispatch.dispatching(to: record.owner) { record.isPresented.wrappedValue = false }
        case .index(let index):
            guard session.preview.urls.indices.contains(index), index != session.preview.index else { return }
            presentations.quickLook?.preview.index = index
            StateDispatch.dispatching(to: record.owner) { request.select(index) }
        }
    }
}

extension ElementGroup {
    /// Previews the file `item` holds in the platform's Quick Look while it is
    /// non-`nil` — SwiftUI's `quickLookPreview(_:)` (ruling `SV-BD`; probe
    /// `docs/probes/swiftui-quick-look-preview.swift` `Q1`..`Q7`, macOS only).
    ///
    /// Setting a URL opens the shared preview on it, **even for a file that
    /// does not exist** (`Q5`); another URL while it is open replaces the item
    /// in the same preview (`Q1`); `nil` closes it. When the user closes the
    /// preview, `item` is written `nil` (`Q2`). It works while the app is
    /// inactive and the window is not key (`Q7`). Removing the modifier while
    /// the preview is open leaves it open, `item` untouched (`Q6`). Shown after
    /// the frame in which `item` became non-`nil`, from input and the frame
    /// phases' point of view never inside one, so the write-backs are legal
    /// `@State` writes.
    ///
    /// **macOS only** (divergence 263): on a platform with no Quick Look — SDL
    /// on Linux and Windows — the binding is written `nil` straight away.
    public func quickLookPreview(_ item: Binding<URL?>) -> PresentationScope<Self> {
        PresentationScope(content: self, isPresented: quickLookIsPresented(item), request: .quickLook(
            QuickLookRequest(urls: item.wrappedValue.map { [$0] } ?? [], index: item.wrappedValue == nil ? nil : 0,
                             select: { _ in })))
    }

    /// Previews the file `selection` holds, paging through `items`, in the
    /// platform's Quick Look — SwiftUI's `quickLookPreview(_:in:)` (ruling
    /// `SV-BD`; probe `Q3`, `Q4`). The preview lists `items` in order, opened
    /// on the selection's index; when the user pages to another file,
    /// `selection` is written with it (`Q3`). A selection that is not among
    /// `items` opens the first and is rewritten to it (`Q4`); with no `items`
    /// nothing opens. Everything else is
    /// ``quickLookPreview(_:)``'s, including macOS only (divergence 263).
    public func quickLookPreview<Items: RandomAccessCollection>(_ selection: Binding<URL?>, in items: Items)
        -> PresentationScope<Self> where Items.Element == URL {
        let urls = Array(items)
        let current = selection.wrappedValue
        return PresentationScope(content: self, isPresented: quickLookIsPresented(selection), request: .quickLook(
            QuickLookRequest(urls: urls, index: current.flatMap { urls.firstIndex(of: $0) },
                             select: { index in if urls.indices.contains(index) { selection.wrappedValue = urls[index] } })))
    }
}

/// The scope's `isPresented`: whether the URL binding holds one; written `false`, it clears the URL.
@MainActor private func quickLookIsPresented(_ item: Binding<URL?>) -> Binding<Bool> {
    Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
}
