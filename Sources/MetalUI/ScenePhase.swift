import MetalUICore
import MetalUIPlatform

/// Where the window's scene is in its life: SwiftUI's `ScenePhase` (ruling `UK-C`). Ordered as SwiftUI orders it,
/// `.background` below `.inactive` below `.active`, so `phase >= .inactive` reads "on screen".
public enum ScenePhase: Comparable, Hashable, Sendable {
    /// Not on screen: the window draws no frame.
    case background
    /// On screen and not taking input (an incoming call, the app switcher).
    case inactive
    /// On screen and taking input.
    case active

    init(_ phase: PlatformScenePhase) {
        switch phase {
        case .active: self = .active
        case .inactive: self = .inactive
        case .background: self = .background
        }
    }
}

/// The environment key behind ``EnvironmentValues/scenePhase`` (ruling `UK-C`). A custom key, so the retained
/// fingerprint gains no field and a frame no stored property; the window stamps it only off `.active`.
struct ScenePhaseKey: EnvironmentKey { static let defaultValue = ScenePhase.active }

extension EnvironmentValues {
    /// The phase of the window's scene (ruling `UK-C`): `.active` on a desktop window and in a bare value; on iOS it
    /// follows the scene's activation state. Read it with `@Environment(\.scenePhase)`.
    public var scenePhase: ScenePhase {
        get { self[ScenePhaseKey.self] }
        set { self[ScenePhaseKey.self] = newValue }
    }
}
