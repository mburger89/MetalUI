import Foundation
import MetalUIPlatform
import MetalUIScene

// One handler object for text links (ruling `LI-H`; record 546). MetalUI's own: SwiftUI has `openURL` and no help,
// menu or hover underline of a link's own (probe `docs/probes/swiftui-text-link-handler.swift`).

/// One object that answers for every text link below it: what a click opens, the help of a link, and its menu.
/// Set it with ``ElementGroup/textLinkHandler(_:underlinesOnHover:)``.
///
/// ```swift
/// transcript.textLinkHandler(links, underlinesOnHover: true)
/// ```
///
/// It is compared by identity, so keep one instance alive (not a new one in each `content`): then a handler set at a
/// window's root leaves unchanged `.equatable()` rows below it skipped.
@MainActor
public protocol TextLinkHandler: AnyObject {
    /// A click or an accessibility press on a link: what to do with its `url`. It replaces `\.openURL` below the
    /// modifier; `.systemAction` reaches the window's platform as it does there, a `file:` URL included, so check a URL
    /// from text the app did not write.
    func open(_ url: URL) -> OpenURLAction.Result
    /// The link's tooltip and accessibility hint; `nil` leaves the text's own `.help`, if any. Asked as the pointer
    /// moves over the link, and when the link is laid out for an accessibility client.
    func help(for url: URL) -> String?
    /// The link's context menu, asked at each open. Empty leaves the text's own menu, if any.
    func menu(for url: URL) -> [TextLinkMenuItem]
}

/// One item of a link's context menu (``TextLinkHandler/menu(for:)``).
public struct TextLinkMenuItem {
    let title: String
    let action: @MainActor () -> Void

    /// An item showing `title` that runs `action` when chosen.
    public init(_ title: String, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.action = action
    }
}

/// What the modifier writes.
struct TextLinkSetting {
    let handler: any TextLinkHandler
    let underlinesOnHover: Bool
}

/// The setting's retained reading (`LI-C`): the handler's identity and the flag, so an unchanged write keeps rows skipped.
private struct TextLinkStamp: Equatable {
    let handler: ObjectIdentifier?
    let underlinesOnHover: Bool
}

private struct TextLinkKey: EnvironmentKey {
    static var defaultValue: TextLinkSetting? { nil }
}

extension EnvironmentValues {
    /// The nearest `.textLinkHandler(_:)`'s handler, or `nil`.
    var textLink: TextLinkSetting? { self[TextLinkKey.self] }

    /// What a link press runs: the handler's `open`, with the window's opener, or `\.openURL` with no handler.
    @MainActor var linkAction: OpenURLAction {
        guard let handler = textLink?.handler else { return openURL }
        var action = OpenURLAction { handler.open($0) }
        action.opener = openURL.opener
        return action
    }
}

extension ElementGroup {
    /// Gives every text link below to `handler` (``TextLinkHandler``): clicks, help and context menus. The nearest
    /// writer wins, and `nil` removes an outer one. MetalUI's own; SwiftUI has no such modifier.
    ///
    /// - Parameter underlinesOnHover: underline the whole link under the pointer. The window draws it: no element is
    ///   built or laid out again for it. It does not show under a shadow or blur of the text's own group.
    public func textLinkHandler(_ handler: (any TextLinkHandler)?,
                                underlinesOnHover: Bool = false) -> EnvironmentScope<Self> {
        let setting = handler.map { TextLinkSetting(handler: $0, underlinesOnHover: underlinesOnHover) }
        let stamp = TextLinkStamp(handler: handler.map { ObjectIdentifier($0) }, underlinesOnHover: underlinesOnHover)
        return EnvironmentScope(content: self, write: .transform { values in
            values.setCustom(TextLinkKey.self, setting, reading: .value(stamp))
        })
    }
}

/// The link a hit region stands for, carried by its ``ContextualAttachment`` so a retained row keeps it.
@MainActor struct TextLinkTarget {
    let url: URL
    let handler: any TextLinkHandler
}

/// A link's menu as menu content.
struct TextLinkMenu: MenuContent {
    let items: [TextLinkMenuItem]

    func _menuNodes(in context: _MenuContext) -> _MenuNodes {
        _MenuNodes(items.map { item in
            MenuNode(kind: .action, title: item.title, isEnabled: context.isEnabled, run: item.action)
        })
    }
}

/// The key a link's hover underline is found by, from the link's id: two floats that hold 24 bits each exactly.
func textLinkKey(_ id: GlobalElementID) -> SIMD2<Float> {
    let hash = id.hashValue
    return SIMD2(Float(hash & 0xFFFFFF), Float((hash >> 24) & 0xFFFFFF))
}

extension Window {
    /// The link region a node stands for, for its accessibility menu.
    func linkRegion(for id: GlobalElementID) -> Hitbox? {
        lastHitboxes.last { $0.id == id && $0.handlers.contextual?.link != nil }
    }

    /// A link's own menu as a record, for an accessibility open: asked then.
    func linkMenuRecord(for id: GlobalElementID) -> ContextMenuRecord? {
        guard let region = linkRegion(for: id), let attachment = linkMenu(of: region) else { return nil }
        return ContextMenuRecord(attachment: attachment, isEnabled: true, bounds: region.bounds)
    }

    /// The attachment a secondary press on `region` opens: the link's menu, or `nil` for an empty one.
    func linkMenu(of region: Hitbox) -> ContextualAttachment? {
        guard let link = region.handlers.contextual?.link else { return nil }
        let items = StateDispatch.dispatching(to: region.id) { link.handler.menu(for: link.url) }
        guard !items.isEmpty else { return nil }
        return ContextualAttachment(locatedMenu: { _ in MenuItems([TextLinkMenu(items: items)]) }, help: nil)
    }
}
