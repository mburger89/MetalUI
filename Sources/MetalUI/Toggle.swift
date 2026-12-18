import MetalUICore
import MetalUILayout
import MetalUIPlatform

/// SwiftUI's `Toggle(isOn:)` in its macOS automatic style, the checkbox (ruling
/// `DD-S`; probe TG0 = TG1 `.checkbox`, 53×16 over a 32-point label).
///
/// **One look**: a 14×14 indicator `Box` (corner radius 3, `.accent` when on —
/// `.separator` when on outside the key window, `IX-H` item 1 —
/// `.surface` with a 1-point `.separator` border when off), 7 points, then the
/// label — `14 + 7 + textW` × `max(14, textH)`. Only the sum 21 is measured
/// (TG0: 53 − 32; the radio row's 21 agrees, PK2/PK3); the 14/7 split is
/// MetalUI's and moves no size. That is the `.checkbox` style, the macOS default;
/// `.toggleStyle(_:)` offers `.switch`, `.button` and the open ``ToggleStyle`` (`BY-H`).
///
/// **A click, a focused Space and an accessibility press each write `!isOn`
/// once** (TA0: `on set true`). Focusable, no click focus (`DD-T`); a caller's
/// `.onKey` runs first and a caller's `.onClick` replaces the write, as on
/// `Button`. Published as `.checkBox` with value `"1"`/`"0"`, labelled by its
/// label through the full fold (`DD-U` item 2); a caller's declared label or
/// value wins.
///
/// **The indicator is a `Box`**, so its fill animates under `withAnimation`
/// through `animatedBackground` with no new code, and a caller sees one
/// `$anim-color` slot under the indicator's id (positional 0 under the
/// toggle's); the label numbers from 1. The border appearing and vanishing
/// snaps (a paint-only `Decoration` field).
public struct Toggle<Label: ElementGroup>: Element, StyledElement {
    public var style: Style
    public var decoration: Decoration
    public var elementID: ElementID?
    public var handlers: Handlers = Handlers()
    var isOn: Binding<Bool>
    var box: Box<Pair<Box<EmptyGroup>, OptionalGroup<Label>>>
    /// The label as written; `box` holds it only while labels are shown (`LB-A`).
    let label: Label
    /// This toggle's own style (`.toggleStyle(_:)` directly on a `Toggle`), nearer than the environment's.
    var ownStyle: ResolvedToggleStyle?

    /// A checkbox bound to `isOn`, labelled by `label`; a click, Space when
    /// focused or an accessibility press flips it. SwiftUI's
    /// `Toggle(isOn:label:)` (`DD-S`).
    public init(isOn: Binding<Bool>, @ElementBuilder label labelContent: () -> Label) {
        let label = labelContent()
        var style = Style()
        style.flexDirection = .row
        style.alignItems = .center
        style.gap = Axes(both: .pixels(Pixels(7)))
        self.style = style
        self.decoration = Decoration()
        self.isOn = isOn
        self.label = label
        self.box = Box(style: style, content: Pair(Box(), OptionalGroup(label)))
    }

    /// The switch's track and knob metrics (`BY-I`; MetalUI's, unmeasured).
    static var switchTrack: (width: Float, height: Float) { (38, 22) }
    static var switchKnob: Float { 18 }
    static var switchInset: Float { 2 }

    /// What `requestLayout` hands the later phases: a built-in look's box layout, or a custom style's erased body.
    public struct Layout {
        enum Inner {
            /// A built-in look, with the environment its label is drawn in (`.button` while on: white), if any.
            case builtIn(Box<Pair<Box<EmptyGroup>, OptionalGroup<Label>>>.Layout, EnvironmentValues?, ToggleLook)
            /// A custom style's body: the erased element. `fades` is whether the whole control is drawn at half strength
            /// while disabled; an iOS style fades its switch alone (`UC-J`).
            case custom(AnyElement, fades: Bool)
        }
        var inner: Inner
    }

    /// What `prepaint` hands `paint`.
    public struct PrepaintState {
        enum Inner {
            case builtIn(Pair<Box<EmptyGroup>, OptionalGroup<Label>>.Prepaint)
            case custom
        }
        var inner: Inner
    }

    /// Whether `labelsHidden()` removes the label in `look` (`LB-A` item 1): not the button look, whose label is the
    /// whole control.
    static func hidesLabel(_ look: ToggleLook, _ environment: EnvironmentValues) -> Bool {
        look != .button && environment.labelsHidden
    }

    /// The handlers a toggle registers (`DD-S`): a click, Space, and the check box's accessibility role and value.
    func composedHandlers(labelHidden: Bool = false) -> Handlers {
        let binding = isOn
        let on = binding.wrappedValue
        var composed = handlers
        let toggle = composed.onClick ?? { binding.wrappedValue = !binding.wrappedValue }
        composed.onClick = toggle
        composed.isFocusable = true
        let callerKey = handlers.onKey
        composed.onKey = { event in
            if let callerKey, callerKey(event) { return true }
            guard ControlKeys.togglesToggle(event) else { return false }
            toggle()
            return true
        }
        if composed.axNode.role == .generic { composed.axNode.role = .checkBox }
        if composed.axNode.value == nil { composed.axNode.value = on ? "1" : "0" }
        // A hidden label is still the accessibility label (`LB-A` item 3).
        if labelHidden, composed.axNode.label == nil { composed.axNode.label = labelPlainText(label) }
        return composed
    }

    public mutating func requestLayout(_ id: GlobalElementID, pass: inout LayoutPass)
        -> (LayoutNodeID, Layout) {
        let environment = pass.frame.environmentTop
        let resolved = ownStyle ?? environment.toggleStyle
        switch resolved.storage {
        case .look(let look):
            if environment.usesTouchStyles, look != .checkbox {   // `UC-J`: iOS's switch and button
                if look == .button {
                    return requestCustomLayout(id, style: TouchButtonToggleStyle(), environment: environment, pass: &pass,
                                               touch: true)
                }
                return requestCustomLayout(id, style: TouchSwitchStyle(), environment: environment, pass: &pass, touch: true)
            }
            return requestBuiltInLayout(id, look: look == .automatic ? .checkbox : look, environment: environment, pass: &pass)
        case .custom(let custom):
            return requestCustomLayout(id, style: custom, environment: environment, pass: &pass)
        }
    }

    private mutating func requestBuiltInLayout(_ id: GlobalElementID, look: ToggleLook,
                                               environment: EnvironmentValues, pass: inout LayoutPass)
        -> (LayoutNodeID, Layout) {
        let on = isOn.wrappedValue
        var indicator = Style()
        var indicatorDecoration = Decoration()
        var rowStyle = style
        var decorated = decoration
        var labelEnvironment: EnvironmentValues?
        switch look {
        case .checkbox, .automatic:   // `.automatic` is resolved before this; read as the checkbox
            indicator.size = Size(width: .length(.pixels(Pixels(Self.checkboxSide))), height: .length(.pixels(Pixels(Self.checkboxSide))))
            // The on indicator's accent only in the key window (`IX-H` item 1).
            indicatorDecoration = Decoration(background: on ? (environment.isEnabled ? controlAccent(environment) : Color(.separator)) : .surface,
                                             cornerRadius: Pixels(3),
                                             border: on ? nil : BorderStyle(.separator, width: Pixels(1)))
        case .switch:
            indicator.size = Size(width: .length(.pixels(Pixels(Self.switchTrack.width))),
                                  height: .length(.pixels(Pixels(Self.switchTrack.height))))
            indicator.flexShrink = 0
            indicatorDecoration = Decoration(background: on ? controlAccent(environment) : .surfaceSecondary,
                                             cornerRadius: Pixels(Self.switchTrack.height / 2),
                                             border: on ? nil : BorderStyle(.separator, width: Pixels(1)))
        case .button:
            // The bordered button's metrics (`DD-R` item 4): the strut is the indicator, no gap.
            let metrics = Button<Label>.metrics(environment.controlSize)
            rowStyle.padding.left = .pixels(Pixels(metrics.padding))
            rowStyle.padding.right = .pixels(Pixels(metrics.padding))
            rowStyle.gap = Axes(both: .pixels(Pixels(0)))
            rowStyle.justifyContent = .center
            indicator.size = Size(width: .length(.pixels(Pixels(0))), height: .length(.pixels(Pixels(metrics.height))))
            if decorated.background == nil { decorated.background = on ? controlAccent(environment) : Color(.surfaceSecondary) }
            if decorated.cornerRadius == Pixels(0) { decorated.cornerRadius = Pixels(5) }
            if decorated.border == nil && !on { decorated.border = BorderStyle(.separator, width: Pixels(1)) }
            if on {
                var values = pass.frame.environmentSnapshot()
                values.foregroundStyle = .white
                labelEnvironment = values
            }
        }
        // `labelsHidden()` (`LB-A`): the checkbox and the switch take no label and no gap; the slot stays
        // reserved, so the label's identity is the same hidden or shown. The button look has no separate label.
        box.content.second.wrapped = Self.hidesLabel(look, environment) ? nil : label
        box.style = rowStyle
        box.decoration = decorated
        // The focus ring (`IX-H` item 2), unless the caller declared one.
        if box.decoration.focusBorder == nil { box.decoration.focusBorder = controlRing(environment) }
        box.content.first = Box(style: indicator, decoration: indicatorDecoration)
        let (node, layout) = Button<Label>.enteringLabel(labelEnvironment, pass.frame) {
            box.requestLayout(id, pass: &pass)
        }
        pass.frame.markControlSpacing(node)   // DS-H: a standard edge on every look (probe DS7; divergence 213)
        return (node, Layout(inner: .builtIn(layout, labelEnvironment, look)))
    }

    private mutating func requestCustomLayout<S: ToggleStyle>(_ id: GlobalElementID, style custom: S,
                                                              environment: EnvironmentValues,
                                                              pass: inout LayoutPass,
                                                              touch: Bool = false) -> (LayoutNodeID, Layout) {
        StateBinder.bind(custom, in: pass.frame, id: id)   // `@State`/`@Environment` on the style struct (`BY-K`)
        let configuration = ToggleStyleConfiguration(label: StyleLabel(label), isOn: isOn)
        var decorated = decoration
        if decorated.focusBorder == nil { decorated.focusBorder = controlRing(environment) }
        var rowStyle = style
        rowStyle.gap = Axes(both: .pixels(Pixels(0)))
        // An iOS style keeps a hidden label as the accessibility label (`UC-J`); its row is as wide as the offer through the
        // `Spacer` of its body.
        var outer = Box(style: rowStyle, decoration: decorated, content: custom.makeBody(configuration: configuration))
        outer.handlers = composedHandlers(labelHidden: touch && environment.labelsHidden)
        var element = AnyElement(outer)
        let node = element.requestLayout(id, pass: &pass)
        return (node, Layout(inner: .custom(element, fades: !touch)))
    }

    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                                  layout: inout Layout, pass: inout PrepaintPass) -> PrepaintState {
        switch layout.inner {
        case .builtIn(var builtIn, let labelEnvironment, let look):
            box.handlers = composedHandlers(labelHidden: Self.hidesLabel(look, pass.frame.environmentTop))
            let result = Button<Label>.enteringLabel(labelEnvironment, pass.frame) {
                box.prepaint(id, bounds: bounds, layout: &builtIn, pass: &pass)
            }
            layout.inner = .builtIn(builtIn, labelEnvironment, look)
            return PrepaintState(inner: .builtIn(result))
        case .custom(var element, let fades):
            element.prepaint(id, bounds: bounds, pass: &pass)
            layout.inner = .custom(element, fades: fades)
            return PrepaintState(inner: .custom)
        }
    }

    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                               layout: inout Layout, prepaint: inout PrepaintState,
                               pass: inout PaintPass) {
        // The disabled look (`IX-G` item 2): the whole subtree in one 0.5 scope.
        switch layout.inner {
        case .builtIn(var builtIn, let labelEnvironment, let look):
            guard case .builtIn(var builtInPrepaint) = prepaint.inner else { return }
            let on = isOn.wrappedValue
            pass.paintControl(disabled: !pass.frame.environmentTop.isEnabled) {
                Button<Label>.enteringLabel(labelEnvironment, pass.frame) {
                    box.paint(id, bounds: bounds, layout: &builtIn, prepaint: &builtInPrepaint, pass: &pass)
                }
                if look == .switch { paintKnob(id, bounds: bounds, on: on, pass: &pass) }
                if look == .checkbox, on { paintCheckmark(bounds: bounds, pass: &pass) }
            }
            layout.inner = .builtIn(builtIn, labelEnvironment, look)
        case .custom(var element, let fades):
            pass.paintControl(disabled: fades && !pass.frame.environmentTop.isEnabled) {
                element.paint(id, bounds: bounds, pass: &pass)
            }
            layout.inner = .custom(element, fades: fades)
        }
    }

    /// The switch's knob (`BY-I`, `SR-D`): a white circle inset 2 in the track, at the leading end off and the trailing
    /// end on. The track is the row's first child, vertically centred, so its origin is computed from the row's bounds.
    ///
    /// **It slides on every change of `on`** (divergence 885 retired; probe `swiftui-switch-knob.swift` K1-K3): one
    /// fixed spring, `knobSpring`, on an `AnimationStore` track beside the track's other numbers
    /// (`animatedNumbers`, the `TrimmedShape` precedent), **the transaction not consulted** — SwiftUI's knob ignores a
    /// `.linear(duration: 1)` write (K3) and slides on an un-animated one (K2) — except `disablesAnimations`, which snaps
    /// it (K5). A first sighting snaps (nothing to slide from). The curve is an approximation of the control's own
    /// (divergence 886).
    ///
    /// **Right-to-left** (`LD-A`): the row's children are reflected about the row's bounds, so the track sits at the
    /// row's right end and the leading end is the right one; the knob is reflected with it (`SR-D`, found by reading
    /// and pinned by `aSwitchKnobSitsOnItsTrackUnderRightToLeft`: unmirrored it landed 37 points left of the track).
    private func paintKnob(_ id: GlobalElementID, bounds: Bounds<Pixels>, on: Bool, pass: inout PaintPass) {
        let track = Self.switchTrack
        let knob = Self.switchKnob, inset = Self.switchInset
        let rightToLeft = pass.frame.environmentTop.layoutDirection == .rightToLeft
        let snaps = pass.frame.transactionTop.disablesAnimations
        let fraction = animatedNumbers([on ? 1 : 0], at: layerAnimationKey(id, "switch-knob"),
                                       frame: pass.frame, transaction: snaps ? nil : Self.knobSpring,
                                       range: -1...2)[0] ?? (on ? 1 : 0)
        let travel = track.width - knob - 2 * inset
        let leading = inset + Float(fraction) * travel        // from the leading edge
        let trackX = rightToLeft ? bounds.origin.x.value + bounds.size.width.value - track.width : bounds.origin.x.value
        let trackY = bounds.origin.y.value + (bounds.size.height.value - track.height) / 2
        let x = rightToLeft ? trackX + track.width - knob - leading : trackX + leading
        let rect = Bounds(origin: Point(x: Pixels(x), y: Pixels(trackY + inset)),
                          size: Size(width: Pixels(knob), height: Pixels(knob)))
        pass.fill(rect, color: Hsla(h: 0, s: 0, l: 1, a: 1), cornerRadii: Corners(all: Pixels(knob / 2)))
    }

    /// The checkbox's checkmark (`BY-Q`, probe `swiftui-checkbox-checkmark.swift` C3/C4): a round-capped stroke measured
    /// on SwiftUI's 16-point box and scaled to this box's 14 (``CheckmarkImage``). White on the accent while the window is
    /// key (SwiftUI: `#FFFFFF` on `#008EFB`); in a window that is not key the box is the grey `controlAccent` falls back
    /// to, and SwiftUI's mark is then the primary text colour (probe `#2C2C2C` light, `#E8E7E7` dark); a disabled box is
    /// the separator grey and its mark the text colour at 0.6, so that inside the control's 0.5 scope it reads 0.3 (the
    /// probe's `#BDBDBD` on `#F0F0F0` is 0.26 of the way to the label, `#757575` on `#3E3C3C` 0.32). Placed as the
    /// indicator is: the row's leading edge (its trailing edge right-to-left, `LD-A`), vertically centred, on a device
    /// pixel. **One cached image quad per checked box** and no per-frame path work: the stroke is rasterized once per
    /// scale, colour and direction (`CheckmarkImage`), so a rebuilt frame costs a dictionary probe and one quad.
    private func paintCheckmark(bounds: Bounds<Pixels>, pass: inout PaintPass) {
        let side = Self.checkboxSide
        let environment = pass.frame.environmentTop
        let rightToLeft = environment.layoutDirection == .rightToLeft
        let color: Hsla
        if !environment.isEnabled {
            var dim = pass.theme[.textPrimary]
            dim.a *= 0.6
            color = dim
        } else {
            color = environment.controlActiveState == .key ? Hsla(h: 0, s: 0, l: 1, a: 1) : pass.theme[.textPrimary]
        }
        let scale = pass.frame.scaleFactor
        guard let mark = CheckmarkImage.entry(side: side, scale: scale, color: color, mirrored: rightToLeft) else { return }
        let originX = rightToLeft ? bounds.origin.x.value + bounds.size.width.value - side : bounds.origin.x.value
        let originY = bounds.origin.y.value + (bounds.size.height.value - side) / 2
        let snappedX = (originX * scale).rounded() / scale, snappedY = (originY * scale).rounded() / scale
        let rect = Bounds(origin: Point(x: Pixels(snappedX + Float(mark.x) / scale), y: Pixels(snappedY + Float(mark.y) / scale)),
                          size: Size(width: Pixels(Float(mark.width) / scale), height: Pixels(Float(mark.height) / scale)))
        pass.drawImage(mark.texture, in: rect)
    }

    /// The checkbox's box side and the box the checkmark was measured on (`BY-Q`).
    static var checkboxSide: Float { 14 }
    static var checkmarkBox: Float { 16 }

    /// The knob's one curve: a 0.25 s spring with bounce 0.25 (zeta 0.75), which settles within 0.3% by 0.3 s and
    /// overshoots 2.8%. SwiftUI's switch settles in 0.27-0.31 s with a 3% overshoot (probe K1-K3); the shape in between
    /// is not matched.
    static var knobSpring: Animation { .spring(duration: 0.25, bounce: 0.25) }
}

extension Toggle {
    /// This toggle drawn in `style` — SwiftUI's `.toggleStyle(_:)` (`BY-H`). The nearest writer: it outranks a style
    /// inherited through the environment.
    public func toggleStyle<S: ToggleStyle>(_ style: S) -> Self {
        var copy = self
        copy.ownStyle = ResolvedToggleStyle(style)
        return copy
    }
}

extension Toggle where Label == Text {
    /// A toggle labelled by `titleKey` (SwiftUI's `Toggle(_:isOn:)`): a string **literal** is parsed as inline
    /// Markdown, as `Text`'s is (`SR-C`, divergence 154).
    public init(_ titleKey: LocalizedStringKey, isOn: Binding<Bool>) {
        self.init(isOn: isOn) { Text(titleKey) }
    }

    /// A toggle labelled by the `StringProtocol` value `title`, shown verbatim (`SR-C`). Disfavoured, so a literal
    /// reaches the `LocalizedStringKey` overload.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, isOn: Binding<Bool>) {
        self.init(isOn: isOn) { Text(verbatim: String(title)) }
    }
}
