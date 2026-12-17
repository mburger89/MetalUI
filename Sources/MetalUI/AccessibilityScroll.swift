import MetalUIPlatform

extension Window {
    /// Hands a platform window that scrolls for its accessibility client (`UV-D`) the core's entry. A desktop window does not
    /// conform, so nothing is installed and nothing runs there.
    func installAccessibilityScrolling() {
        (platformWindow as? any AccessibilityScrollHosting)?.onAccessibilityScroll = { [weak self] in self?.handleAccessibilityScroll($0) }
    }

    func handleAccessibilityScroll(_ request: AccessibilityScrollRequest) -> AccessibilityScrollStatus? { nil }   // Task 4
}
