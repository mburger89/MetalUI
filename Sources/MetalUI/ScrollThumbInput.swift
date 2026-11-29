import Foundation
import MetalUICore
import MetalUIPlatform

// A scroller's thumb takes the pointer (record 455, rulings `XS-W`..`XS-AA`): a press on it drags it, a press on the track pages
// toward the pointer (or jumps, by the system's setting), and a pointer resting in its strip reveals and widens it. Everything
// here runs at input time against the last frame's hitboxes; a frame does none of it (`XS-Z`).

/// An open thumb drag or track press (`XS-W`, `XS-X`).
struct ScrollThumbSession {
    let scroller: GlobalElementID
    let layer: Int
    /// The horizontal thumb of a two-axis scroller.
    let cross: Bool

    enum Mode {
        /// The thumb follows the pointer: `grab` is how far along the thumb the pointer took hold (logical points).
        case drag(grab: Double)
        /// The track is held: it pages toward `pointer` (along the axis, logical) when `next` has come, until the thumb covers it.
        case page(pointer: Double, next: Double)
    }
    var mode: Mode
    /// True while paging and the thumb has not reached the pointer: the display link keeps ticking (`awaitsATimer`).
    var needsTicks: Bool
}

/// What a point on a scroller's thumb strip finds (`XS-W`).
struct ScrollThumbHit {
    /// The scroller's index in `lastHitboxes`.
    let index: Int
    let cross: Bool
    /// The chrome of the axis hit (`crossChrome` for the horizontal thumb of a two-axis scroller).
    let chrome: ScrollChrome
    /// The viewport in the space the thumb is drawn in.
    let viewport: Bounds<Pixels>
    let geometry: ScrollThumbGeometry
    /// The point's position along the axis from the viewport's leading edge (logical).
    let along: Double

    /// Whether the point is on the thumb's length (the strip's whole width counts: the thumb is 3 points across).
    var onThumb: Bool { along >= geometry.thumbStart && along <= geometry.thumbStart + geometry.thumbLength }
}

extension Window {
    // MARK: Finding a thumb under a point

    /// The indices of the last frame's hitboxes that carry a thumb (`Hitbox.scrollContent`), rebuilt on the first input after a
    /// frame and reused until the next. Bounded by the number of scrollers.
    private func scrollThumbRegionIndices() -> [Int] {
        let cached = scrollThumbRegions
        if cached.frame == framesDrawn, cached.hitboxes == lastHitboxes.count { return cached.indices }
        let empty = Size<Pixels>(width: Pixels(0), height: Pixels(0))
        let indices = lastHitboxes.indices.filter { lastHitboxes[$0].scrollContent != empty }
        scrollThumbRegions = (framesDrawn, lastHitboxes.count, indices)
        return indices
    }

    /// The chrome, viewport and geometry of one axis of `region` as the last frame painted it, or `nil` when that axis has no thumb
    /// (hidden, nothing to scroll, or not an axis of this scroller). **The geometry is `ScrollChrome.thumbGeometry`, the function
    /// paint fills from** (`XS-Z`).
    private func scrollThumbAxis(of region: Hitbox, state: ScrollState, cross: Bool, now: Double)
        -> (chrome: ScrollChrome, viewport: Bounds<Pixels>, geometry: ScrollThumbGeometry)? {
        guard !state.indicator.hidden else { return nil }   // `XS-AA`: no indicator, no scroller to press
        let primary = ScrollChrome.forThumb(of: region, facts: state.indicator)
        if cross, !primary.crossAxis { return nil }
        let chrome = cross ? primary.crossChrome : primary
        let viewport = region.unclipped ?? region.bounds
        let content = region.scrollContent
        // `XS-D`: where both thumbs show, each track stops short of the shared corner, as paint's rule reads it.
        let horizontal = primary.crossChrome
        let both = primary.crossAxis && primary.extent(content) > primary.extent(viewport.size)
            && horizontal.extent(content) > horizontal.extent(viewport.size)
        let extent = chrome.extent(viewport.size), contentExtent = chrome.extent(content)
        let stored = cross ? ScrollChrome.currentCrossOffset(state, now: now) : ScrollChrome.currentOffset(state, now: now)
        let offset = min(max(stored, 0), max(0, contentExtent - extent))   // a wheel's unclamped write is not where the thumb is drawn
        guard let geometry = chrome.thumbGeometry(bounds: viewport, offset: offset, content: contentExtent, viewport: extent,
                                                  trackInset: both ? ScrollChrome.cornerInset : 0) else { return nil }
        return (chrome, viewport, geometry)
    }

    /// The thumb strip under `point` (`XS-W`), innermost scroller first, or `nil`. `requiringLive`: only a thumb that is shown (held
    /// by the pointer or scrolled within `thumbLiveSpan`) takes a press (probe `TH8`: a faded overlay scroller passes the click to
    /// the content); a hover looks for the strip whatever its fade. **A scroller under a popover, a scrim or a sibling overlay is not
    /// found**: the topmost opaque hitbox at the point must be on the scroller's layer and be it or a descendant.
    func scrollThumbTarget(at point: Point<Pixels>, now: Double, requiringLive: Bool) -> ScrollThumbHit? {
        let candidates = scrollThumbRegionIndices()
        guard !candidates.isEmpty else { return nil }
        scrollThumbLookups += 1
        var cover: Hitbox?
        var coverKnown = false
        for index in candidates.reversed() {   // registered outer first, so reversed is innermost first
            let region = lastHitboxes[index]
            guard region.contains(point), let state = stateTable.stored(region.id, as: ScrollState.self) else { continue }
            if requiringLive, state.thumb == .idle, now - state.lastScrollTime >= ScrollChrome.thumbLiveSpan { continue }
            let local = region.localPoint(point)
            for cross in [false, true] {
                guard let axis = scrollThumbAxis(of: region, state: state, cross: cross, now: now),
                      axis.geometry.zone.contains(local) else { continue }
                if !coverKnown {
                    cover = topmostOpaqueHitbox(in: lastHitboxes, at: point).map { lastHitboxes[$0] }
                    coverKnown = true
                }
                guard let top = cover, top.layer == region.layer, top.id.isOrDescends(from: region.id) else { break }
                return ScrollThumbHit(index: index, cross: cross, chrome: axis.chrome, viewport: axis.viewport,
                                      geometry: axis.geometry, along: axis.chrome.along(local, in: axis.viewport))
            }
        }
        return nil
    }

    // MARK: The system's setting

    /// Whether a plain press on the track jumps the thumb to the pointer instead of paging (`XS-X`): macOS's "Jump to the spot that's
    /// clicked" (`AppleScrollerPagingBehavior`, probe `TH5`), read at each press; never true elsewhere.
    private func scrollerJumpsOnTrackClick() -> Bool {
        if let forced = testingScrollerJumpsOnTrackClick { return forced }
        #if os(macOS)
        return UserDefaults.standard.bool(forKey: "AppleScrollerPagingBehavior")
        #else
        return false
        #endif
    }

    // MARK: Writes

    /// One compared-nothing write to a scroller's slot, input's footing (as the wheel's): a position (ending a glide and the
    /// sub-pixel residue, as the wheel does), a phase, and the stamp that lights the thumb. Does nothing for an id that has no slot.
    private func writeScrollThumb(_ id: GlobalElementID, cross: Bool, offset: Double? = nil, phase: ScrollThumbPhase? = nil,
                                  stamp: Double? = nil) {
        guard stateTable.stored(id, as: ScrollState.self) != nil else { return }
        stateTable.withState(id, initial: ScrollState()) { state in
            if let offset {
                if cross {
                    state.cross.glide = nil
                    state.cross.residue = 0
                    state.cross.offset = offset
                } else {
                    state.glide = nil
                    state.residue = 0
                    state.offset = offset
                }
            }
            if let phase { state.thumb = phase }
            if let stamp { state.lastScrollTime = stamp }
        }
    }

    // MARK: Press, drag and release

    /// A primary press, drag or release on a scroller's thumb or track (`XS-W`, `XS-X`); claims the events it handles. See the call site.
    func dispatchScrollThumb(_ event: InputEvent) -> Bool {
        guard !testingDisablesScrollThumb else { return false }
        switch event {
        case .mouseDown(let mouse): return pressScrollThumb(mouse)
        case .mouseDragged(let mouse): return dragScrollThumb(mouse)
        case .mouseUp(let mouse): return releaseScrollThumb(mouse)
        default: return false
        }
    }

    private func pressScrollThumb(_ mouse: MouseEvent) -> Bool {
        let now = mouse.timestamp ?? lastTick
        endScrollThumbSession(at: now)   // a lost release, as `endSliderEdit` treats one
        guard let hit = scrollThumbTarget(at: mouse.position, now: now, requiringLive: true) else { return false }
        let region = lastHitboxes[hit.index]
        let geometry = hit.geometry
        var session = ScrollThumbSession(scroller: region.id, layer: region.layer, cross: hit.cross,
                                         mode: .drag(grab: 0), needsTicks: false)
        var offset: Double?
        var phase = ScrollThumbPhase.dragging(cross: hit.cross)
        if hit.onThumb {
            session.mode = .drag(grab: hit.along - geometry.thumbStart)   // `XS-W`: the thumb stays under the pointer where it was taken
        } else if scrollerJumpsOnTrackClick() != mouse.modifiers.contains(Self.thumbJumpModifier) {
            // `XS-X`: the thumb's centre goes to the pointer, and the press carries on as a drag.
            offset = hit.chrome.offset(forThumbStart: hit.along - geometry.thumbLength / 2, in: geometry)
            session.mode = .drag(grab: geometry.thumbLength / 2)
        } else {
            // `XS-X`: one page toward the pointer now, and again while the press is held until the thumb reaches it.
            let current = stateOffset(of: region.id, cross: hit.cross, now: now, scrollable: geometry.scrollable)
            let step = ScrollChrome.trackPageStep(viewport: hit.chrome.extent(hit.viewport.size))
            offset = min(max(current + (hit.along > geometry.thumbStart ? step : -step), 0), geometry.scrollable)
            session.mode = .page(pointer: hit.along, next: now + ScrollChrome.thumbFirstRepeat)
            session.needsTicks = true
            phase = .paging(cross: hit.cross)
        }
        scrollThumbSession = session
        thumbHover = (region.id, hit.cross)
        writeScrollThumb(region.id, cross: hit.cross, offset: offset, phase: phase, stamp: now)
        active = region.id   // the content under the thumb shows no pressed state
        return true
    }

    private func dragScrollThumb(_ mouse: MouseEvent) -> Bool {
        guard var session = scrollThumbSession else { return false }
        let now = mouse.timestamp ?? lastTick
        guard let located = scrollThumbSessionRegion(session, now: now) else {
            endScrollThumbSession(at: now)   // the scroller left the frame: claims nothing, writes nothing for it
            return false
        }
        let along = located.chrome.along(located.region.localPoint(mouse.position), in: located.viewport)
        switch session.mode {
        case .drag(let grab):
            // `XS-W`: absolute, through the NEWEST geometry (the content may have grown): pinned at an end until the pointer
            // passes the grab point back, no banking (probe `TH1`, `TH3`).
            let offset = located.chrome.offset(forThumbStart: along - grab, in: located.geometry)
            writeScrollThumb(session.scroller, cross: session.cross, offset: offset, stamp: now)
        case .page:
            if case .page(_, let next) = session.mode {
                session.mode = .page(pointer: along, next: next)   // AppKit pages toward the pointer as it moves
            }
            session.needsTicks = true
            scrollThumbSession = session
        }
        return true
    }

    private func releaseScrollThumb(_ mouse: MouseEvent) -> Bool {
        guard let session = scrollThumbSession else { return false }
        let now = mouse.timestamp ?? lastTick
        scrollThumbSession = nil
        // Still in the strip: the thumb stays shown and wide (`XS-Y`); out of it, it fades from now.
        var inside = false
        if let hit = scrollThumbTarget(at: mouse.position, now: now, requiringLive: false),
           lastHitboxes[hit.index].id == session.scroller, hit.cross == session.cross { inside = true }
        thumbHover = inside ? (session.scroller, session.cross) : nil
        writeScrollThumb(session.scroller, cross: session.cross, phase: inside ? .hovered(cross: session.cross) : .idle, stamp: now)
        return true
    }

    /// Ends an open drag or press without a release: the stamp starts the fade (`XS-W`). Safe to call with none open.
    func endScrollThumbSession(at now: Double? = nil) {
        guard let session = scrollThumbSession else { return }
        scrollThumbSession = nil
        thumbHover = nil
        writeScrollThumb(session.scroller, cross: session.cross, phase: .idle, stamp: now ?? lastTick)
        setNeedsRedraw()
    }

    /// The modifier that inverts the system's "jump to the spot" setting for one press: Option on the Mac (probe `TH5`), Shift elsewhere.
    private static var thumbJumpModifier: Modifiers {
        #if os(macOS)
        return .option
        #else
        return .shift
        #endif
    }

    /// The session's scroller in the last frame, with its axis' current geometry; `nil` when it is gone, or its thumb is.
    private func scrollThumbSessionRegion(_ session: ScrollThumbSession, now: Double)
        -> (region: Hitbox, chrome: ScrollChrome, viewport: Bounds<Pixels>, geometry: ScrollThumbGeometry)? {
        guard let region = lastHitboxes.last(where: { $0.id == session.scroller && $0.layer == session.layer
                                                        && $0.scrollContent != Size<Pixels>(width: Pixels(0), height: Pixels(0)) }),
              let state = stateTable.stored(region.id, as: ScrollState.self),
              let axis = scrollThumbAxis(of: region, state: state, cross: session.cross, now: now) else { return nil }
        return (region, axis.chrome, axis.viewport, axis.geometry)
    }

    /// A slot's current position along its axis, clamped to its range.
    private func stateOffset(of id: GlobalElementID, cross: Bool, now: Double, scrollable: Double) -> Double {
        guard let state = stateTable.stored(id, as: ScrollState.self) else { return 0 }
        let value = cross ? ScrollChrome.currentCrossOffset(state, now: now) : ScrollChrome.currentOffset(state, now: now)
        return min(max(value, 0), scrollable)
    }

    // MARK: A held track press

    /// The display link's turn for a held track press (`XS-X`): when its next page is due and the thumb has not reached the
    /// pointer, page again toward it; once it has, wait (a drag that moves the pointer wakes it).
    func advanceScrollThumb(to time: Double) {
        guard var session = scrollThumbSession, session.needsTicks, case .page(let pointer, let next) = session.mode,
              time >= next else { return }
        guard let located = scrollThumbSessionRegion(session, now: time) else {
            endScrollThumbSession(at: time)
            return
        }
        let geometry = located.geometry
        let end = geometry.thumbStart + geometry.thumbLength
        guard pointer < geometry.thumbStart || pointer > end else {   // the thumb covers the pointer
            session.needsTicks = false
            scrollThumbSession = session
            return
        }
        let current = stateOffset(of: session.scroller, cross: session.cross, now: time, scrollable: geometry.scrollable)
        let step = ScrollChrome.trackPageStep(viewport: located.chrome.extent(located.viewport.size))
        let target = min(max(current + (pointer > end ? step : -step), 0), geometry.scrollable)
        if target == current {   // at the end of the track: nothing more to page
            session.needsTicks = false
            scrollThumbSession = session
            return
        }
        session.mode = .page(pointer: pointer, next: time + ScrollChrome.thumbRepeat)
        scrollThumbSession = session
        writeScrollThumb(session.scroller, cross: session.cross, offset: target, stamp: time)
        setNeedsRedraw()
    }

    // MARK: Hover

    /// The pointer moved to `point` (`nil`: it left the window): a thumb strip entered is shown and widened, one left fades from now
    /// (`XS-Y`). **Transitions only**: a move that stays in the same strip writes nothing, so `FP-T` asks for no frame. Claims nothing.
    func updateThumbHover(at point: Point<Pixels>?, now: Double) {
        guard !testingDisablesScrollThumb, scrollThumbSession == nil else { return }
        var target: (id: GlobalElementID, cross: Bool)?
        if let point, let hit = scrollThumbTarget(at: point, now: now, requiringLive: false) {
            target = (lastHitboxes[hit.index].id, hit.cross)
        }
        guard target?.id != thumbHover?.id || target?.cross != thumbHover?.cross else { return }
        let old = thumbHover
        thumbHover = target
        if let old, let state = stateTable.stored(old.id, as: ScrollState.self), state.thumb == .hovered(cross: old.cross) {
            writeScrollThumb(old.id, cross: old.cross, phase: .idle, stamp: now)
        }
        if let target { writeScrollThumb(target.id, cross: target.cross, phase: .hovered(cross: target.cross)) }
    }
}
