import MetalUIPlatform

// iOS stage 2, Task 9 (`UT-H`, record 507): the keyboard as a safe area. Task 1 holds the stamp the frame build calls (H3); the
// body is Task 9's.

extension Window {
    /// Writes the keyboard's overlap into the root environment while it exceeds the container's bottom inset (Task 9); nothing on a
    /// window with no host.
    func stampKeyboardOverlap(into environment: inout EnvironmentValues) {
        guard stateTable.textInput != nil else { return }
    }
}
