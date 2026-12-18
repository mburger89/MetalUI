#if canImport(UIKit)
import UIKit
import UniformTypeIdentifiers
import MetalUIPlatform

// The clipboard on UIKit (ruling `UK-I`), over `UIPasteboard.general`; the semantics are the AppKit
// backend's (`AppKitPlatform`, `AppKitClipboardItems`): a write replaces everything, zero-byte `.now`
// representations are dropped, `false` and the pasteboard untouched when nothing remains. A `.later`
// representation is exported **at write time** (UIKit has no lazy item data provider short of
// `NSItemProvider`, which the pasteboard's `items` API does not take). Edit-menu commands are native on
// iOS and arrive in stage 2, so `setClipboardCommands` does nothing.

extension UIKitWindow {
    func readClipboard() -> String? { services.pasteboard.string }

    func writeClipboard(_ text: String) {
        ownWrite { services.pasteboard.string = text }
    }

    /// One pasteboard item carrying every representation, replacing everything held.
    func writeClipboard(_ representations: [ClipboardRepresentation]) -> Bool {
        guard !representations.isEmpty else { return false }
        var item: [String: Any] = [:]
        for representation in representations { item[representation.type.identifier] = Data(representation.bytes) }
        ownWrite { services.pasteboard.items = [item] }
        return true
    }

    func clipboardTypeIdentifiers() -> [String] {
        var seen = Set<String>(), result: [String] = []
        for item in services.pasteboard.items {
            for key in item.keys.sorted() where seen.insert(key).inserted { result.append(key) }
        }
        return result
    }

    func readClipboard(identifier: String) -> [UInt8]? {
        for index in services.pasteboard.items.indices {
            if let bytes = readClipboard(item: index, identifier: identifier) { return bytes }
        }
        return nil
    }

    func setClipboardCommands(_ commands: ClipboardCommands) {}

    /// N pasteboard items in one write, in order; an item with no representation left is dropped.
    func writeClipboard(items: [ClipboardItem]) -> Bool {
        var objects: [[String: Any]] = []
        for item in items {
            var object: [String: Any] = [:]
            for payload in item.payloads {
                let bytes: [UInt8]
                switch payload.bytes {
                case .now(let now): bytes = now
                case .later(let export): bytes = export()
                }
                guard !bytes.isEmpty else { continue }
                if object[payload.type.identifier] == nil { object[payload.type.identifier] = Data(bytes) }
            }
            if !object.isEmpty { objects.append(object) }
        }
        guard !objects.isEmpty else { return false }
        ownWrite { services.pasteboard.items = objects }
        return true
    }

    /// The identifiers each item holds; an item's identifiers are sorted, as a dictionary has no order.
    func clipboardItems() -> [[String]] {
        services.pasteboard.items.map { $0.keys.sorted() }.filter { !$0.isEmpty }
    }

    /// Item `item`'s bytes stored as `identifier`; `nil` when the item or the type is absent or the bytes empty.
    func readClipboard(item: Int, identifier: String) -> [UInt8]? {
        let pasteboard = services.pasteboard
        guard pasteboard.items.indices.contains(item) else { return nil }
        guard let data = pasteboard.data(forPasteboardType: identifier, inItemSet: IndexSet(integer: item))?.first,
              !data.isEmpty else { return nil }
        return Array(data)
    }

    func setClipboardChangeHandler(_ handler: (@MainActor () -> Void)?) {
        let state = services
        state.clipboardChangeHandler = handler
        if let observer = state.clipboardObserver {
            NotificationCenter.default.removeObserver(observer)
            state.clipboardObserver = nil
        }
        guard handler != nil else { return }
        state.lastClipboardChangeCount = state.pasteboard.changeCount
        state.clipboardObserver = NotificationCenter.default.addObserver(
            forName: UIPasteboard.changedNotification, object: state.pasteboard, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollClipboardChange() }
        }
    }

    /// Runs `write` against the pasteboard, then records the count and tells the handler once: the
    /// change notification an own write posts (possibly during it) is not a foreign write.
    func ownWrite(_ write: () -> Void) {
        services.isWritingClipboard = true
        write()
        services.isWritingClipboard = false
        noteClipboardWrite()
    }

    /// Records the count after an own write and tells the handler once.
    func noteClipboardWrite() {
        services.lastClipboardChangeCount = services.pasteboard.changeCount
        services.clipboardChangeHandler?()
    }

    /// Calls the handler when `changeCount` differs from the last one seen (a foreign write).
    func pollClipboardChange() {
        let state = services
        guard let handler = state.clipboardChangeHandler, !state.isWritingClipboard else { return }
        let count = state.pasteboard.changeCount
        guard count != state.lastClipboardChangeCount else { return }
        state.lastClipboardChangeCount = count
        handler()
    }
}
#endif
