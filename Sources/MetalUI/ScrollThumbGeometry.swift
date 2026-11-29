import MetalUICore
import MetalUILayout

// The thumb of a `ScrollView` or `ProposalScrollView` as geometry (record 455, `XS-W`..`XS-Z`): the one copy of the numbers that
// paint fills and a press reads. `ScrollChrome.paintIndicator` and the window's thumb input both call `thumbGeometry`, so a
// press finds the thumb that is painted (`LR-BD`: a copy of a pinned implementation is unpinned).

/// What the pointer is doing to a scroller's thumb (`XS-Y`), stored in `ScrollState.thumb` and written only at input time, on a
/// transition. `cross` is the horizontal thumb of a two-axis scroller.
enum ScrollThumbPhase: Sendable, Equatable {
    case idle
    /// The pointer is over the thumb's strip: the thumb is shown and widened, and nothing fades.
    case hovered(cross: Bool)
    /// The thumb is held and follows the pointer.
    case dragging(cross: Bool)
    /// The track is pressed and pages toward the pointer.
    case paging(cross: Bool)

    /// Whether this phase holds the thumb of the axis (`cross`: the horizontal thumb of a two-axis scroller) shown and wide.
    func holds(cross axis: Bool) -> Bool {
        switch self {
        case .idle: return false
        case .hovered(let cross), .dragging(let cross), .paging(let cross): return cross == axis
        }
    }
}

/// What a press reads of a scroller's indicator at input time (`XS-Z`): whether it is hidden and each axis' margins along and
/// across it, as the last prepaint resolved them from the environment. Written by prepaint's compared write, so it changes
/// only when a modifier or a margin does.
struct ScrollIndicatorFacts: Sendable, Equatable {
    var hidden = false
    var start = 0.0, end = 0.0, across = 0.0
    var crossStart = 0.0, crossEnd = 0.0, crossAcross = 0.0
}

/// The thumb, its track and the numbers a press maps through (`XS-W`), in the viewport's space.
struct ScrollThumbGeometry: Equatable {
    /// What paint fills: `width` across, `thumbLength` along.
    var rect: Bounds<Pixels>
    /// The press and hover strip: `ScrollChrome.thumbZone` across, the whole track along.
    var zone: Bounds<Pixels>
    /// The track's start from the viewport's leading edge along the axis (logical: from the right when mirrored), and its length.
    var trackStart: Double
    var trackLength: Double
    /// The thumb's start from the same edge, and its length.
    var thumbStart: Double
    var thumbLength: Double
    /// `content - viewport`: what the track maps onto.
    var scrollable: Double
}

extension ScrollChrome {
    /// The thumb's across extent while the pointer is not on it (`paintIndicator`'s 3 points).
    static let thumbWidth: Float = 3
    /// The thumb's across extent while it is hovered, held or paging: the overlay knob's 6-point slot (probe `TH9`, `N0`).
    static let wideThumbWidth: Float = 6
    /// The strip along the track that takes a press and a hover, flush to the viewport's trailing edge less the indicator margin: the
    /// width of AppKit's scroller (probe `TH9`: 17 points in both styles).
    static let thumbZone: Float = 17
    /// How long a thumb stays live for a press after the wheel last moved it, in seconds (the overlay's visible span, `TH8`).
    static let thumbLiveSpan = 1.0
    /// A track press that is held pages again after this long, then every `thumbRepeat` seconds (AppKit's key-repeat shape; the
    /// cadence is not measurable headless, probe `TH6`: human check `SCRT3`).
    static let thumbFirstRepeat = 0.35
    static let thumbRepeat = 0.05

    /// The distance one press on the track pages (probe `TH4`: a click moved 190 points in a 200-point viewport, again and again,
    /// both ways; AppKit's page overlap is 10). A floor of half the viewport keeps a viewport under 20 points moving.
    static func pageStep(viewport: Double) -> Double { max(viewport - 10, viewport / 2) }

    /// The thumb of this axis: its rect, its strip and the numbers the pointer maps through, or `nil` when nothing scrolls.
    /// `bounds` is the viewport in the space the thumb is drawn in, `offset` the position along the axis (clamped), `trackInset` how
    /// far the track stops short of the corner a second thumb shares (`XS-D`). **The one copy of the formula**: paint fills
    /// `rect`, and a press tests `zone` and maps through `thumbStart`, `thumbLength` and `trackLength`.
    func thumbGeometry(bounds: Bounds<Pixels>, offset: Double, content: Double, viewport: Double, trackInset: Double = 0,
                       width: Float = ScrollChrome.thumbWidth) -> ScrollThumbGeometry? {
        let scrollable = max(0, content - viewport)
        guard scrollable > 0 else { return nil }
        // `XS-D`: shorter by the corner it shares with the other axis's thumb; `CMG-C`: and by the indicator margins
        let track = max(0, viewport - trackInset - indicatorInset.start - indicatorInset.end)
        let thumb = max(20, track * (viewport / content))
        let travel = (offset / scrollable) * (track - thumb) + indicatorInset.start
        let rect = indicatorBounds(bounds: bounds, thumb: thumb, travel: travel, width: width)
        let across = Float(indicatorAcross), zoneWidth = Self.thumbZone
        let zone: Bounds<Pixels>
        switch axis {
        case .vertical:
            zone = Bounds(origin: Point(x: Pixels(bounds.origin.x.value + bounds.size.width.value - across - zoneWidth),
                                        y: Pixels(bounds.origin.y.value + Float(indicatorInset.start))),
                          size: Size(width: Pixels(zoneWidth), height: Pixels(Float(track))))
        case .horizontal:
            let startX = mirrored
                ? bounds.origin.x.value + bounds.size.width.value - Float(indicatorInset.start) - Float(track)
                : bounds.origin.x.value + Float(indicatorInset.start)
            zone = Bounds(origin: Point(x: Pixels(startX),
                                        y: Pixels(bounds.origin.y.value + bounds.size.height.value - across - zoneWidth)),
                          size: Size(width: Pixels(Float(track)), height: Pixels(zoneWidth)))
        }
        return ScrollThumbGeometry(rect: rect, zone: zone, trackStart: indicatorInset.start, trackLength: track,
                                   thumbStart: travel, thumbLength: thumb, scrollable: scrollable)
    }

    /// The offset that puts the thumb's leading edge at `start` (logical, from the viewport's leading edge), clamped to the track:
    /// the inverse of `thumbGeometry`'s `travel`, so a drag maps the pointer to an absolute position (`XS-W`, probe `TH1`: the
    /// content moves `scrollable / (track - thumb)` points for each point the knob does).
    func offset(forThumbStart start: Double, in geometry: ScrollThumbGeometry) -> Double {
        let travelRange = geometry.trackLength - geometry.thumbLength
        guard travelRange > 0 else { return 0 }
        let fraction = min(1, max(0, (start - geometry.trackStart) / travelRange))
        return fraction * geometry.scrollable
    }

    /// A window-space point's position along the axis from the viewport's leading edge (logical: from the right when mirrored).
    func along(_ point: Point<Pixels>, in bounds: Bounds<Pixels>) -> Double {
        switch axis {
        case .vertical: return Double(point.y.value - bounds.origin.y.value)
        case .horizontal:
            return mirrored ? Double(bounds.origin.x.value + bounds.size.width.value - point.x.value)
                            : Double(point.x.value - bounds.origin.x.value)
        }
    }

    /// What the last prepaint resolved of this scroller's indicator, for the press that reads it (`XS-Z`).
    var indicatorFacts: ScrollIndicatorFacts {
        var hidden = false
        switch indicatorVisibility {
        case .hidden, .never: hidden = true
        case .automatic, .visible: break
        }
        return ScrollIndicatorFacts(hidden: hidden, start: indicatorInset.start, end: indicatorInset.end, across: indicatorAcross,
                                    crossStart: crossIndicatorInset.start, crossEnd: crossIndicatorInset.end,
                                    crossAcross: crossIndicatorAcross)
    }

    /// The chrome of a registered scroll region and its stored facts: what a press needs to find the thumb the last frame painted.
    /// A two-axis scroller's primary is vertical and its horizontal axis is `crossChrome`.
    static func forThumb(of region: Hitbox, facts: ScrollIndicatorFacts) -> ScrollChrome {
        var chrome = ScrollChrome(axis: region.scroll ?? .vertical, cornerRadius: Pixels(0),
                                  indicatorVisibility: facts.hidden ? .hidden : .automatic)
        chrome.crossAxis = region.scrollAxes == [.horizontal, .vertical]
        chrome.mirrored = !chrome.crossAxis && chrome.axis == .horizontal && region.scrollMirrored
        chrome.crossMirrored = chrome.crossAxis && region.scrollMirrored
        chrome.indicatorInset = (facts.start, facts.end)
        chrome.indicatorAcross = facts.across
        chrome.crossIndicatorInset = (facts.crossStart, facts.crossEnd)
        chrome.crossIndicatorAcross = facts.crossAcross
        return chrome
    }
}
