import MetalUICore
import MetalUIPlatform

// Page Up, Page Down, Home and End scroll a focused vertical scroller (record 456, `KF-AN`..`KF-AQ`). SwiftUI's `ScrollView` takes no
// such key (probe `docs/probes/swiftui-scroll-keys.swift`, `SK1`..`SK3b`): MetalUI adds them for the peer app Alloy (divergence 254).
// Space and Shift-Space are NOT taken (`SK1`..`SK3`: SwiftUI does not page on them).

extension ControlKeys {
    /// What a focused scroller's page keys are (`KF-AO`).
    enum ScrollKey: Equatable { case pageUp, pageDown, home, end }

    /// A focused scroller's key (`KF-AO`): Page Up, Page Down, Home or End with no modifier; every other key, Space included, and any
    /// modifier declines it. Read first by `Window.dispatchScrollKey`, so any other key costs one comparison.
    static func scrollKey(_ event: KeyEvent) -> ScrollKey? {
        guard event.modifiers.isEmpty else { return nil }
        switch event.charactersIgnoringModifiers {
        case TextEditing.pageUp: return .pageUp
        case TextEditing.pageDown: return .pageDown
        case TextEditing.home: return .home
        case TextEditing.end: return .end
        default: return nil
        }
    }
}

extension ScrollChrome {
    /// The points a page key moves (`KF-AO`, probe `SK7`): `viewport - 10`, as AppKit's `pageDown` does at viewports 100, 200, 400
    /// and 333, never less than 1. AppKit also takes the content margins off the viewport (`SK7`, 110 in 200 with 40 each side);
    /// the scroller's hitbox carries no margin, so MetalUI's step ignores them (`KF-AQ`, carried).
    static func pageStep(viewport: Double) -> Double { max(1, viewport - pageOverlap) }

    /// What a page keeps of the page before it (`KF-AO`, probe `SK7`).
    static let pageOverlap = 10.0

    /// What End stores (`KF-AO`): a finite offset past every content, which prepaint clamps to the end and writes back (`XS-U`: input
    /// writes unbounded, prepaint clamps); finite at any backing scale and inside `Float`'s range.
    static let keyEndOffset = 1e15
}

extension Window {
    /// The scroll region a page key moves (`KF-AN`), as an index into `lastHitboxes`, or `nil`. Needs a focused element (nothing
    /// focused takes no key, as SwiftUI: probe `SK1`, `SK6`). Walks the focus chain innermost first for the last vertical scroller
    /// whose content exceeds its viewport (`scrollTakes`: a scroller that fits passes the key on, a horizontal one is skipped);
    /// else a vertical scroller whose parent is the focused element (`.focusable()` written on the scroller, `KF-AN`). Counted in
    /// `scrollKeyLookups`; runs at input time only.
    func keyScrollTarget() -> Int? {
        guard let focused = focusedElement else { return nil }
        scrollKeyLookups += 1
        func takes(_ box: Hitbox) -> Bool { box.scroll == .vertical && box.scrollTakes.contains(.vertical) }
        for id in focusChain {
            if let index = lastHitboxes.lastIndex(where: { $0.id == id && takes($0) }) { return index }
        }
        return lastHitboxes.lastIndex { $0.id.parent == focused && takes($0) }
    }

    /// Page Up, Page Down, Home and End scroll the focused scroller (`KF-AN`, `KF-AO`): after every key stage but Tab, so a keymap
    /// binding, `onKeyPress`, a focused field, a control, a `List`, a `Table`, a clipboard handler, a shortcut and a command all take
    /// the key first, and an unclaimed key reaches `onInput` when no scroller takes it. Instant: no glide, the stored offset moves
    /// and prepaint clamps it (`XS-U`); a running `scrollTo` glide ends where it stands (`SP-F`). The key is claimed at the end of
    /// the content.
    func dispatchScrollKey(_ event: InputEvent) -> Bool {
        guard case .keyDown(let key) = event, let scrollKey = ControlKeys.scrollKey(key), !testingDisablesScrollKeys,
              let index = keyScrollTarget() else { return false }
        let region = lastHitboxes[index]
        stateTable.withState(region.id, initial: ScrollState()) {
            guard $0.viewportExtent > 0 else { return }
            let base = ScrollChrome.currentOffset($0, now: key.timestamp)
            let step = ScrollChrome.pageStep(viewport: $0.viewportExtent)
            switch scrollKey {
            case .home: $0.offset = 0
            case .end: $0.offset = ScrollChrome.keyEndOffset
            case .pageDown: $0.offset = base + step
            case .pageUp: $0.offset = max(0, base - step)
            }
            $0.glide = nil
            $0.residue = 0
            $0.lastScrollTime = key.timestamp
        }
        return true
    }
}
