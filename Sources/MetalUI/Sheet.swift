import MetalUICore
import MetalUILayout
import MetalUIPlatform

// Sheets: SwiftUI's `.sheet(isPresented:onDismiss:content:)` and `.sheet(item:onDismiss:content:)` (rulings `SV-AU`..`SV-BA`;
// SwiftUI's side is `docs/probes/swiftui-sheet.swift`, arms `P0`..`S9`). A sheet is drawn by the window as a presentation layer,
// the way a popover is (`PopoverModifier`, `AnchoredPresentation`) — not hosted in a second window — so it works on every
// platform, its content is an ordinary element tree (`@State`, focus, `onKeyPress`) and nothing about it is native.

/// The sheet's look and size rules, every constant here (`SV-AV`).
enum SheetChrome {
    /// The width a sheet's content is measured at: SwiftUI proposes 470 (probe `S1`: a flexible `Color` is 470 wide, a long
    /// `Text` wraps inside 470, a fixed or ideal content keeps its own size).
    static let proposedWidth: Double = 470
    /// The smallest a sheet is (probe `S1`: a `Text` with padding is 100 x 80, not its 73 x 56).
    static let minimumWidth: Double = 100
    static let minimumHeight: Double = 80
    /// The panel's corner radius, read off a capture of the probe's sheet (not an AppKit constant the probe could ask for).
    static let cornerRadius: Float = 14
    /// The wash over the window behind: black at 0.2 (probe `S9`: the parent's pixels read 0.8 of what they were).
    static let scrim = Hsla.rgb(0x000000, alpha: 0.2)

    /// The modal layer's hitbox id: a name under the declaring wrapper, never a state slot.
    static func scrimID(_ owner: GlobalElementID) -> GlobalElementID {
        GlobalElementID.child(of: owner, at: 0, name: ElementID("$sheet-scrim"))
    }
}

/// What `@Environment(\.dismiss)` reads: SwiftUI's `DismissAction`. Inside a sheet's content, calling it closes the sheet
/// the way the user would (probe `S7`: it writes the presenting binding `false`, then `onDismiss` runs). Outside any sheet
/// it does nothing.
public struct DismissAction: Equatable, @unchecked Sendable {   // main-actor closure only
    let action: (@MainActor () -> Void)?

    init(_ action: (@MainActor () -> Void)? = nil) { self.action = action }

    /// Closes the presentation this action belongs to; nothing outside a sheet.
    @MainActor public func callAsFunction() { action?() }

    /// All live actions compare equal (`SV-AY`): an action's effect is the presenting binding's write, which does not
    /// change from frame to frame, so a retained subtree that reads it stays retainable.
    public static func == (lhs: DismissAction, rhs: DismissAction) -> Bool {
        (lhs.action == nil) == (rhs.action == nil)
    }
}

struct DismissActionKey: EnvironmentKey { static let defaultValue = DismissAction() }

extension EnvironmentValues {
    /// The action that closes the sheet this content is presented in — SwiftUI's `EnvironmentValues.dismiss` (ruling
    /// `SV-AY`; probe `S7`). A no-op outside a sheet.
    public var dismiss: DismissAction {
        get { self[DismissActionKey.self] }
        set { self[DismissActionKey.self] = newValue }
    }
}

/// The sheet's own box (`SV-AV`): its content's size at the proposal, at least 100 x 80, the content centred in it. A smaller
/// fixed content sits in the middle of the minimum; a flexible one fills what it is proposed.
struct SheetFrame: ProposalLayout {
    func sizeThatFits(proposal: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        guard let child = subviews.first else {
            return LayoutMeasurement(size: SizeD(width: SheetChrome.minimumWidth, height: SheetChrome.minimumHeight))
        }
        let size = child.sizeThatFits(proposal).size
        return LayoutMeasurement(size: SizeD(width: max(size.width, SheetChrome.minimumWidth),
                                             height: max(size.height, SheetChrome.minimumHeight)))
    }

    func placeSubviews(in bounds: LayoutRect, proposal: ProposedSize, subviews: PlacementSubviews) {
        guard let child = subviews.first else { return }
        child.place(at: Point(x: bounds.x + bounds.width / 2, y: bounds.y + bounds.height / 2), anchor: .center,
                    proposal: ProposedSize(width: bounds.width, height: bounds.height))
    }
}

/// Where a sheet goes (`SV-AV`): its box measured at `SheetChrome.proposedWidth` (no height; capped at the window's width so
/// flexible content and wrapping text fit), centred in the window, never above or left of it.
struct SheetPlacement: ProposalLayout {
    let window: Size<Pixels>
    /// The keyboard's overlap: the sheet is centred above it and capped to the room (`UT-H`, probe `IOS-P9`).
    var keyboard: Float = 0

    /// The window: a presentation root is window-sized.
    func sizeThatFits(proposal: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        LayoutMeasurement(size: SizeD(width: Double(window.width.value), height: Double(window.height.value)))
    }

    func placeSubviews(in bounds: LayoutRect, proposal: ProposedSize, subviews: PlacementSubviews) {
        guard let child = subviews.first else { return }
        let usable = window.lessKeyboard(keyboard)
        var proposed = ProposedSize(width: min(SheetChrome.proposedWidth, Double(window.width.value)), height: nil)
        var measured = child.sizeThatFits(proposed).size
        if keyboard > 0, measured.height > Double(usable.height.value) {
            proposed.height = Double(usable.height.value)
            measured = child.sizeThatFits(proposed).size
        }
        let size = Size(width: Pixels(Float(measured.width)), height: Pixels(Float(measured.height)))
        let origin = Self.origin(size: size, window: usable)
        child.place(at: Point(x: bounds.x + Double(origin.x.value), y: bounds.y + Double(origin.y.value)),
                    anchor: .topLeading, proposal: ProposedSize(width: measured.width, height: measured.height))
    }

    /// The origin of a sheet of `size`: centred in the window, and no further out than its top-left corner when it is larger
    /// (`SV-AV`).
    static func origin(size: Size<Pixels>, window: Size<Pixels>) -> Point<Pixels> {
        Point(x: Pixels(max(0, (window.width.value - size.width.value) / 2)),
              y: Pixels(max(0, (window.height.value - size.height.value) / 2)))
    }
}

/// `isPresented:`'s sheet content: the builder's content with `dismiss` written for it.
func sheetContent<P: ElementGroup>(_ dismiss: @escaping @MainActor () -> Void,
                                   _ content: @escaping @MainActor () -> P) -> @MainActor () -> EnvironmentScope<P> {
    { content().environment(\.dismiss, DismissAction(dismiss)) }
}

extension StyledElement {
    /// Presents `content` in a sheet over this element's window while `isPresented` is `true` — SwiftUI's
    /// `sheet(isPresented:onDismiss:content:)` (rulings `SV-AU`..`SV-BA`; probe `swiftui-sheet.swift`).
    ///
    /// **A drawn presentation layer, on every platform** (`SV-AU`): the window draws the sheet over a dimmed copy of itself,
    /// centred, at its content's size (`SV-AV`). **Modal**: while it is up, a press, wheel or drop outside it reaches nothing
    /// beneath, and the keyboard is the sheet's — focus starts on the first text field inside it, Tab stays inside it, and
    /// the shortcuts, key handlers and keymap of the content behind do not run (`SV-AU`; probe `S2`, `S6`).
    ///
    /// **Dismissal** (`SV-AW`, `SV-AX`): writing `isPresented` `false`, `@Environment(\.dismiss)` and Escape close it, and
    /// `onDismiss` runs once afterwards — whichever of them closed it, the binding already `false` (probe `S4`, `S7`).
    /// Escape runs the sheet's `.cancelAction` button when it has one and otherwise closes the sheet; a click outside does
    /// nothing. Sheets nest: a sheet declared in a sheet's content presents over it (probe `S8`).
    ///
    /// The sheet is published as a `.sheet` accessibility node that isolates the tree to itself while it is up. Its content's
    /// `@State` starts fresh at each presentation. One identity level, for its caller only (`PopoverModifier`).
    public func sheet<P: ElementGroup>(isPresented: Binding<Bool>, onDismiss: (@MainActor () -> Void)? = nil,
                                       @ElementBuilder content: @escaping @MainActor () -> P)
        -> PopoverModifier<Self, EnvironmentScope<P>> {
        let dismiss: @MainActor () -> Void = { isPresented.wrappedValue = false }
        return PopoverModifier(content: self, kind: .sheet(onDismiss: onDismiss),
                               presented: presenting(isPresented, sheetContent(dismiss, content)), dismiss: dismiss)
    }

    /// Presents a sheet built from `item` while it is non-`nil` — SwiftUI's `sheet(item:onDismiss:content:)` (`SV-AZ`; probe
    /// `S5`). **Another item while the sheet is up swaps the content in place**: the sheet stays, its `@State` and focus
    /// are kept and no `onDismiss` runs (SwiftUI keeps the view identity, unlike a popover's `item:`). Setting `nil`
    /// closes it. Everything else is `sheet(isPresented:onDismiss:content:)`'s.
    public func sheet<Item: Identifiable, P: ElementGroup>(item: Binding<Item?>,
                                                           onDismiss: (@MainActor () -> Void)? = nil,
                                                           @ElementBuilder content: @escaping @MainActor (Item) -> P)
        -> PopoverModifier<Self, EnvironmentScope<P>> {
        let dismiss: @MainActor () -> Void = { item.wrappedValue = nil }
        return PopoverModifier(content: self, kind: .sheet(onDismiss: onDismiss),
                               presented: presentingSheet(item, dismiss, content), dismiss: dismiss)
    }
}

extension ProposalElementGroup {
    /// `StyledElement.sheet(isPresented:onDismiss:content:)` on the proposal path: the same wrapper, one identity level.
    public func sheet<P: ElementGroup>(isPresented: Binding<Bool>, onDismiss: (@MainActor () -> Void)? = nil,
                                       @ElementBuilder content: @escaping @MainActor () -> P)
        -> PopoverModifier<Self, EnvironmentScope<P>> {
        let dismiss: @MainActor () -> Void = { isPresented.wrappedValue = false }
        return PopoverModifier(content: self, kind: .sheet(onDismiss: onDismiss),
                               presented: presenting(isPresented, sheetContent(dismiss, content)), dismiss: dismiss)
    }

    /// `StyledElement.sheet(item:onDismiss:content:)` on the proposal path.
    public func sheet<Item: Identifiable, P: ElementGroup>(item: Binding<Item?>,
                                                           onDismiss: (@MainActor () -> Void)? = nil,
                                                           @ElementBuilder content: @escaping @MainActor (Item) -> P)
        -> PopoverModifier<Self, EnvironmentScope<P>> {
        let dismiss: @MainActor () -> Void = { item.wrappedValue = nil }
        return PopoverModifier(content: self, kind: .sheet(onDismiss: onDismiss),
                               presented: presentingSheet(item, dismiss, content), dismiss: dismiss)
    }
}

/// `item:`'s sheet presentation: the item's content with `dismiss` written, **not named by the item's id** (`SV-AZ`: SwiftUI
/// keeps the content's identity across items, probe `S5`).
func presentingSheet<Item: Identifiable, P: ElementGroup>(
    _ item: Binding<Item?>, _ dismiss: @escaping @MainActor () -> Void,
    _ content: @escaping @MainActor (Item) -> P) -> @MainActor () -> (name: String?, content: EnvironmentScope<P>)? {
    { item.wrappedValue.map { (nil, content($0).environment(\.dismiss, DismissAction(dismiss))) } }
}

// MARK: - The sheets a window has open

/// What a sheet that was open owes after it closed or arrived: its `onDismiss`, and where focus starts.
struct OpenSheet {
    let id: GlobalElementID
    let contentRoot: GlobalElementID
    let onDismiss: (@MainActor () -> Void)?
    /// The element focused when the sheet presented (`SV-BC`): where focus returns when it closes.
    let restoreTo: GlobalElementID?
}

extension Window {
    /// The topmost open sheet's content root, `nil` with none: a plain loop, so a window with popovers and no sheet allocates
    /// nothing asking (`SV-BB`).
    var topSheetContentRoot: GlobalElementID? {
        var index = lastOpenPopovers.count - 1
        while index >= 0 {
            if lastOpenPopovers[index].isModal { return lastOpenPopovers[index].contentRoot }
            index -= 1
        }
        return nil
    }

    /// After the frame (`SV-AW`, `LC-E`'s place — outside every phase): a sheet that was open the frame before and is not now
    /// has been dismissed and runs its `onDismiss`; one that is new seats focus inside it. Costs one `isEmpty` check
    /// when no sheet is or was open.
    func reconcileSheets() {
        guard !openSheets.isEmpty || topSheetContentRoot != nil else { return }
        let now = lastOpenPopovers.filter { $0.isModal }
        let before = openSheets
        let focusWas = focusedElement
        openSheets = now.compactMap { entry in
            entry.contentRoot.map { root in
                OpenSheet(id: entry.id, contentRoot: root, onDismiss: entry.onDismiss,
                          restoreTo: before.first(where: { $0.id == entry.id })?.restoreTo ?? focusWas)
            }
        }
        for sheet in before.reversed() where !now.contains(where: { $0.id == sheet.id }) {
            if let onDismiss = sheet.onDismiss { StateDispatch.dispatching(to: sheet.id) { onDismiss() } }
            // The sheet was its own window: the one under it still has the first responder it had (`SV-BC`). Restored only
            // while nothing holds focus (a restoring scope or the user may have moved it already) and the element is still there.
            if focusedElement == nil, let target = sheet.restoreTo, lastFocusRegistry.isFocusable(target) { focus(target) }
        }
        if let opened = openSheets.last(where: { new in !before.contains(where: { $0.id == new.id }) }) {
            seatFocus(inSheet: opened)
        }
    }

    /// Focus starts on the first text field inside a newly presented sheet; with none, the window's focus is dropped so a
    /// field behind the sheet cannot take the typing (probe `S6`: the first text field is the first responder). Either way the
    /// element focused before is given back when the sheet closes (`SV-BC`).
    private func seatFocus(inSheet sheet: OpenSheet) {
        let seat = lastFocusRegistry.firstTextInput(within: sheet.contentRoot)
        focus(seat)
    }
}
