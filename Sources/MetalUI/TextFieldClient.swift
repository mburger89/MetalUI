import MetalUIPlatform

// iOS stage 2, Task 5 (`UT-A`, record 507): the client of `.field`, `.verticalField`, `.editor` and `.secure` text. Task 1 holds
// the entry the seam calls and nothing else; the body is Task 5's.

extension Window {
    /// A client for the plain field `id` (`target`), or `nil` while no client exists (Task 5).
    func makeFieldClient(_ id: GlobalElementID, _ target: TextInputTarget) -> (any TextInputClient)? {
        nil
    }
}
