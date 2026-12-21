// Shared by every probe app (iOS stage 2, Task 2): the log the test run collects and the UIKit view-tree walkers.
import SwiftUI
import UIKit

/// Appends one line to the file named by the launch environment `PROBE_LOG` (and prints it). The test passes the
/// path; `run-ui-probe.sh` prints the file at the end.
enum ProbeLog {
    nonisolated(unsafe) static var queue = DispatchQueue(label: "probe.log")
    static func write(_ line: String) {
        print(line)
        guard let path = ProcessInfo.processInfo.environment["PROBE_LOG"] else { return }
        queue.sync {
            if let h = FileHandle(forWritingAtPath: path) {
                h.seekToEndOfFile()
                h.write((line + "\n").data(using: .utf8)!)
                try? h.close()
            } else {
                try? (line + "\n").write(toFile: path, atomically: false, encoding: .utf8)
            }
        }
    }
}

extension UIView {
    /// Every descendant (this view included), depth first.
    func probeDescendants() -> [UIView] { [self] + subviews.flatMap { $0.probeDescendants() } }
}

@MainActor enum ProbeWindow {
    static var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }.first
            ?? UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first
    }
    static func all<T: UIView>(_ type: T.Type) -> [T] {
        window?.probeDescendants().compactMap { $0 as? T } ?? []
    }
    static func rect(_ v: UIView) -> String {
        let r = v.convert(v.bounds, to: nil)
        return String(format: "%.2f %.2f %.2f %.2f", r.minX, r.minY, r.width, r.height)
    }
}

extension UITextInput {
    /// UTF-16 offsets of the selection: (anchor/start, end).
    var probeSelection: (Int, Int)? {
        guard let r = selectedTextRange else { return nil }
        return (offset(from: beginningOfDocument, to: r.start), offset(from: beginningOfDocument, to: r.end))
    }
}

/// Frames and strings views report through `probeReport(_:)`; `ProbeHub.dump` prints them sorted, in global coordinates.
struct ProbeReportKey: PreferenceKey {
    static let defaultValue: [String: String] = [:]
    static func reduce(value: inout [String: String], nextValue: () -> [String: String]) { value.merge(nextValue()) { $1 } }
}

extension View {
    /// Reports this view's frame in the window's coordinate space (`global`) and, when `insets` is true, the safe-area insets its
    /// geometry proxy sees, under `name`.
    func probeReport(_ name: String, insets: Bool = false) -> some View {
        background(GeometryReader { p in
            let f = p.frame(in: .global)
            let s = String(format: "%.2f %.2f %.2f %.2f", f.minX, f.minY, f.width, f.height)
                + (insets ? String(format: " insets t%.2f l%.2f b%.2f r%.2f", p.safeAreaInsets.top, p.safeAreaInsets.leading, p.safeAreaInsets.bottom, p.safeAreaInsets.trailing) : "")
            Color.clear.preference(key: ProbeReportKey.self, value: [name: s])
        })
    }
}

@MainActor enum ProbeKeyboard {
    /// The keyboard's frame as the last notification reported it (window coordinates), "none" before any.
    static var frame = "none"
    static func install(_ onChange: @escaping @MainActor (String) -> Void) {
        for n in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardDidShowNotification, UIResponder.keyboardWillHideNotification, UIResponder.keyboardDidHideNotification, UIResponder.keyboardWillChangeFrameNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { note in
                let f = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
                let name = n.rawValue.replacingOccurrences(of: "UIKeyboard", with: "").replacingOccurrences(of: "Notification", with: "")
                let s = String(format: "%@ end=%.2f %.2f %.2f %.2f", name, f.minX, f.minY, f.width, f.height)
                MainActor.assumeIsolated { frame = s; onChange(s) }
            }
        }
    }
}
