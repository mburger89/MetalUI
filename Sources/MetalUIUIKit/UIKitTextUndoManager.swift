#if canImport(UIKit)
import UIKit
import MetalUIPlatform

/// What UIKit's three-finger swipe and shake ask: `canUndo`, `undo()`, `canRedo`, `redo()`, answered by the client (`UT-D`, the
/// ⌘Z and ⇧⌘Z key path). It records nothing itself; MetalUI keeps the history. UIKit calls it on the main thread.
final class UIKitTextUndoManager: UndoManager, @unchecked Sendable {
    /// The client of the moment; nil answers "nothing to undo". Set once by the view that owns the manager.
    nonisolated(unsafe) var client: @MainActor () -> (any TextInputClient)? = { nil }

    override var canUndo: Bool { MainActor.assumeIsolated { client()?.canPerform(.undo) ?? false } }
    override var canRedo: Bool { MainActor.assumeIsolated { client()?.canPerform(.redo) ?? false } }
    override func undo() { MainActor.assumeIsolated { client()?.perform(.undo) } }
    override func redo() { MainActor.assumeIsolated { client()?.perform(.redo) } }
}
#endif
