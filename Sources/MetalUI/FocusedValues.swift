import MetalUICore

// Focused values (Foil phase 2 task 7, rulings `FCV-A`..`FCV-G`; probe
// `docs/probes/swiftui-focused-value.swift`): what an app-level command reads
// to act on the key window. `.focusedValue`/`.focusedSceneValue` write a value
// on an element; `@FocusedValue` reads it where `commands(content:)`'s content
// is built.

/// SwiftUI's `FocusedValueKey`: the key a `FocusedValues` entry is stored under.
/// ```swift
/// struct VaultKey: FocusedValueKey { typealias Value = VaultModel }
/// extension FocusedValues {
///     var vault: VaultModel? {
///         get { self[VaultKey.self] }
///         set { self[VaultKey.self] = newValue }
///     }
/// }
/// ```
public protocol FocusedValueKey {
    /// The type of value stored under this key.
    associatedtype Value
}

/// SwiftUI's `FocusedValues`: the values the key window publishes through
/// `.focusedValue(_:_:)` and `.focusedSceneValue(_:_:)`, read with a key-path
/// subscript on an extension as `FocusedValueKey` shows. A value this type
/// holds is the one `@FocusedValue` read at that moment; it is not a store an
/// app writes into.
public struct FocusedValues {
    var storage: [ObjectIdentifier: Any] = [:]

    /// An empty set of focused values.
    public init() {}

    /// The value stored under `key`, or `nil`; setting `nil` removes it.
    public subscript<Key: FocusedValueKey>(key: Key.Type) -> Key.Value? {
        get { storage[ObjectIdentifier(key)] as? Key.Value }
        set { storage[ObjectIdentifier(key)] = newValue }
    }
}

/// One value an element wrote (`FCV-C`). A class-free value type: a handlers
/// array holds these, empty for every element that wrote none.
struct FocusedValueEntry {
    let key: ObjectIdentifier
    let value: Any
    /// `focusedSceneValue` (`true`) or `focusedValue` (`false`).
    let isScene: Bool

    /// A stable text for the retained fingerprint (verify mode): a class instance by identity.
    var identity: String {
        if let object = value as? AnyObject { return "\(ObjectIdentifier(object))" }
        return String(describing: value)
    }

    /// The entries `keyPath = value` writes, none for `nil`.
    static func entries<Value>(_ keyPath: WritableKeyPath<FocusedValues, Value?>, _ value: Value?,
                               isScene: Bool) -> [FocusedValueEntry] {
        guard let value else { return [] }
        var values = FocusedValues()
        values[keyPath: keyPath] = value
        return values.storage.map { FocusedValueEntry(key: $0.key, value: $0.value, isScene: isScene) }
    }
}

/// The evaluation a `@FocusedValue` read belongs to (`FCV-E`): set by `App` for the length of
/// one menu-bar evaluation and resolved when the first `@FocusedValue` is made, so a bar that
/// declares none asks the key window nothing.
@MainActor
final class FocusedValuesScope {
    private let resolve: @MainActor () -> FocusedValues
    private var cached: FocusedValues?

    init(resolve: @escaping @MainActor () -> FocusedValues) { self.resolve = resolve }

    func values() -> FocusedValues {
        if let cached { return cached }
        let values = resolve()
        cached = values
        return values
    }

    func reset() { cached = nil }

    /// The scope reads are answered by, `nil` outside a menu-bar evaluation.
    static var current: FocusedValuesScope?

    /// Runs `body` with `self` current, restoring the previous scope after.
    func run<T>(_ body: () -> T) -> T {
        let previous = FocusedValuesScope.current
        reset()
        FocusedValuesScope.current = self
        defer { FocusedValuesScope.current = previous }
        return body()
    }
}

/// SwiftUI's `@FocusedValue`: the value the key window publishes for a key path, or `nil`.
///
/// ```swift
/// app.commands {
///     CommandMenu("Page") {
///         @FocusedValue(\.vault) var vault
///         Button("New Page") { vault?.newPage() }
///             .keyboardShortcut("n")
///             .disabled(vault == nil)
///     }
/// }
/// ```
///
/// Read where `commands(content:)`'s content is built, which `App` evaluates when a menu opens
/// and when a key reaches the command stage (`FCV-E`). **Read anywhere else it is `nil`**
/// (divergence 258): a view body does not see focused values.
@propertyWrapper
@MainActor
public struct FocusedValue<Value> {
    private let keyPath: KeyPath<FocusedValues, Value?>
    private let values: FocusedValues

    /// A focused value read through `keyPath`, as `@FocusedValue(\.vault)`. The key window's values are taken
    /// when the wrapper is made, so an action that reads it later (a `Button`'s) sees the values of the
    /// evaluation that built it, as SwiftUI's action does (probe: the action saw its evaluation's values).
    public init(_ keyPath: KeyPath<FocusedValues, Value?>) {
        self.keyPath = keyPath
        self.values = FocusedValuesScope.current?.values() ?? FocusedValues()
    }

    /// The key window's value for the key path, or `nil` when the window has none (or no window is key).
    public var wrappedValue: Value? { values[keyPath: keyPath] }
}

extension StyledElement {
    /// SwiftUI's `focusedValue(_:_:)`: publishes `value` while this element, or an element inside it,
    /// holds focus (`FCV-A`). The innermost writer on the focused chain wins; `nil` publishes nothing.
    /// It does not make the element focusable.
    public func focusedValue<Value>(_ keyPath: WritableKeyPath<FocusedValues, Value?>, _ value: Value?) -> Self {
        handling {
            $0.focusBinding = .adding(FocusedValueEntry.entries(keyPath, value, isScene: false), to: $0.focusBinding)
        }
    }

    /// SwiftUI's `focusedSceneValue(_:_:)`: publishes `value` while this element's window is key, wherever
    /// focus is inside it (`FCV-B`). A focused view's `focusedValue` for the same key wins over it.
    public func focusedSceneValue<Value>(_ keyPath: WritableKeyPath<FocusedValues, Value?>, _ value: Value?) -> Self {
        handling {
            $0.focusBinding = .adding(FocusedValueEntry.entries(keyPath, value, isScene: true), to: $0.focusBinding)
        }
    }
}

extension ProposalElementGroup {
    /// `StyledElement.focusedValue(_:_:)` on the proposal path: wraps once in a `KeyboardModifier`.
    public func focusedValue<Value>(_ keyPath: WritableKeyPath<FocusedValues, Value?>,
                                    _ value: Value?) -> KeyboardModifier<Self> {
        keyboardLayer { _ in }.focusedValue(keyPath, value)
    }

    /// `StyledElement.focusedSceneValue(_:_:)` on the proposal path: wraps once in a `KeyboardModifier`.
    public func focusedSceneValue<Value>(_ keyPath: WritableKeyPath<FocusedValues, Value?>,
                                         _ value: Value?) -> KeyboardModifier<Self> {
        keyboardLayer { _ in }.focusedSceneValue(keyPath, value)
    }
}

extension KeyboardModifier {
    /// `StyledElement.focusedValue(_:_:)` on a keyboard layer: joins the layer, `Self`.
    public func focusedValue<Value>(_ keyPath: WritableKeyPath<FocusedValues, Value?>, _ value: Value?) -> Self {
        withHandlers {
            $0.focusBinding = .adding(FocusedValueEntry.entries(keyPath, value, isScene: false), to: $0.focusBinding)
        }
    }

    /// `StyledElement.focusedSceneValue(_:_:)` on a keyboard layer: joins the layer, `Self`.
    public func focusedSceneValue<Value>(_ keyPath: WritableKeyPath<FocusedValues, Value?>, _ value: Value?) -> Self {
        withHandlers {
            $0.focusBinding = .adding(FocusedValueEntry.entries(keyPath, value, isScene: true), to: $0.focusBinding)
        }
    }
}
