import MetalUIPlatform

// iOS stage 2, Task 6 (`UT-A`, record 507): the clients of a `CodeView` and of the terminal's `ExternalTextInput`. Task 1 holds the
// entries the seam calls and nothing else; the bodies are Task 6's.

extension Window {
    /// A client for the `CodeView` `id` (`target.codeSession`), or `nil` while none exists (Task 6).
    func makeCodeClient(_ id: GlobalElementID, _ target: TextInputTarget) -> (any TextInputClient)? {
        nil
    }

    /// A client for the terminal `id` (`target.external`), or `nil` while none exists (Task 6).
    func makeExternalClient(_ id: GlobalElementID, _ target: TextInputTarget) -> (any TextInputClient)? {
        nil
    }
}
