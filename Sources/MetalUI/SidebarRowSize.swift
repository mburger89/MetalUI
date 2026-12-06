import Foundation
import MetalUICore

/// The size of the rows of a sidebar-style list — SwiftUI's `SidebarRowSize` (ruling `OG-R`; probe
/// `swiftui-sidebar-row-size.swift`). It sets the row height only: 24, 32 and 40 points for `.small`, `.medium` and
/// `.large`. The indent per level (12), the label's x, the chevron cell's width, the selection highlight's inset and corner
/// radius do not change with it (probe `S`). The content `List` and the outline `List` inits are MetalUI's `.sidebar` look
/// and read it; a `.default` case does not exist in SwiftUI either — an unwritten environment follows the system's
/// Sidebar icon size setting (see ``EnvironmentValues/sidebarRowSize``).
public enum SidebarRowSize: Sendable, Hashable, CaseIterable {
    case small, medium, large

    /// A row's height in points (probe `S`: `rowSizeStyle` 1, 2, 3 are 24, 32, 40).
    var rowHeight: Double {
        switch self {
        case .small: return 24
        case .medium: return 32
        case .large: return 40
        }
    }
}

/// What the environment holds for `sidebarRowSize`: nothing written (the system's setting), or a size. A value that compares,
/// so a retained subtree's key sees a change (`EE-F`).
enum SidebarRowSizeChoice: Hashable { case system, fixed(SidebarRowSize) }

struct SidebarRowSizeKey: EnvironmentKey { static let defaultValue = SidebarRowSizeChoice.system }

extension EnvironmentValues {
    /// The size of the rows of the sidebar-style lists below (SwiftUI's `sidebarRowSize`, ruling `OG-R`): 24, 32 or 40
    /// points tall. Not written, it is the system's *Sidebar icon size* on macOS (`NSTableViewDefaultSizeMode`: 1 small, 2 medium,
    /// 3 large; unset is medium) and `.medium` elsewhere; the system value is read once and again after the defaults change.
    public var sidebarRowSize: SidebarRowSize {
        get {
            if case .fixed(let size) = self[SidebarRowSizeKey.self] { return size }
            return SidebarRowSizeSystem.current
        }
        set { self[SidebarRowSizeKey.self] = .fixed(newValue) }
    }
}

/// The system's Sidebar icon size, cached: reading `UserDefaults` costs allocations, so it is read when first asked and again
/// after `UserDefaults.didChangeNotification` (the setting is another process's write; a change shows on the next read).
/// Not main-actor: `EnvironmentValues` is a plain value, so the cache is behind a lock.
enum SidebarRowSizeSystem {
    private final class Box: @unchecked Sendable {
        let lock = NSLock()
        var cached: SidebarRowSize?
        var observing = false
        var observer: (any NSObjectProtocol)?
    }
    private static let box = Box()

    static var current: SidebarRowSize {
        box.lock.lock()
        defer { box.lock.unlock() }
        if let cached = box.cached { return cached }
        let size = read()
        box.cached = size
        if !box.observing {
            box.observing = true
            let box = box
            box.observer = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { _ in
                box.lock.lock()
                box.cached = nil
                box.lock.unlock()
            }
        }
        return size
    }

    /// Forgets the cached value (a test that changed the defaults).
    static func refresh() {
        box.lock.lock()
        box.cached = nil
        box.lock.unlock()
    }

    private static func read() -> SidebarRowSize {
        #if os(macOS)
        switch UserDefaults.standard.integer(forKey: "NSTableViewDefaultSizeMode") {
        case 1: return .small
        case 3: return .large
        default: return .medium
        }
        #else
        return .medium
        #endif
    }
}
