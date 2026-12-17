import MetalUIPlatform

// iOS stage 2, Task 10 (`UT-I`, record 507): reveal and dismissal. Task 1 holds the entries the hooks call and the types
// `TextInputRuntime` carries; the bodies are Task 10's.

/// Why a reveal is asked for (H12, H13).
enum TextRevealReason {
    case caretMoved, focusMoved
}

/// A reveal waiting for the frame that shows its result (Task 10).
struct TextRevealRequest {}

extension Window {
    /// Notes that the caret or the focus moved while text is hosted (Task 10).
    func noteTextReveal(_ reason: TextRevealReason) {
        guard stateTable.textInput != nil else { return }
    }

    /// Serves a waiting reveal, at each tick (H2).
    func advanceTextReveal(to time: Double) {
        guard stateTable.textInput != nil else { return }
    }

    /// After a single-line field's `onSubmit` (H10): ends editing if the focus is still `focusBefore` (Task 10).
    func endEditingAfterSubmit(focusBefore: GlobalElementID) {
        guard stateTable.textInput != nil else { return }
    }
}
