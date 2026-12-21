#if canImport(UIKit)
import UIKit
import QuartzCore

/// `METALUI_TRACE_ACCESSIBILITY=1` writes one line to standard output for each thing a client makes the backend do: a focus
/// arriving, a notification posted, a scroll. The VoiceOver harness (`docs/probes/ios/voiceover`) reads them; nothing else does.
/// Read once, at the first line a client causes, so an app with no client never looks at the environment (`UV-A`).
enum UIKitAccessibilityTrace {
    static let isOn = ProcessInfo.processInfo.environment["METALUI_TRACE_ACCESSIBILITY"] == "1"

    static func log(_ line: @autoclosure () -> String) {
        guard isOn else { return }
        print(String(format: "AX %.3f ", CACurrentMediaTime()) + line())
        fflush(stdout)
    }

    /// A notification by name; the system's own constants are opaque.
    static func name(_ notification: UIAccessibility.Notification) -> String {
        switch notification {
        case .screenChanged: "screenChanged"
        case .layoutChanged: "layoutChanged"
        case .pageScrolled: "pageScrolled"
        case .announcement: "announcement"
        default: "other(\(notification.rawValue))"
        }
    }

    static func rect(_ rect: CGRect) -> String {
        String(format: "%.1f,%.1f,%.1f,%.1f", rect.minX, rect.minY, rect.width, rect.height)
    }
}
#endif
