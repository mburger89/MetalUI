// Compiled only under the `SDL` trait (ruling PX-H item 2; GA-T).
#if SDL
import SDLBridge

/// The process-wide SDL_GPU lock's Swift face (ruling `GA-T`). The lock itself
/// is C, in `SDLBridge`, so the window renderer's own calls and this layer's take
/// the same one. It is taken for a `direct3d12` device only, and then only while
/// two such devices are live; one device pays two atomic operations a region.
///
/// **Lock order, everywhere: this lock, then the device's `lock`, then SDL's own
/// `submitLock`.** A region is one bare SDL call: never a fence wait, never
/// another region.
enum SDLGPUProcessLock {
    enum Kind: Int32 { case create = 0, release = 1, submit = 2, make = 3, destroy = 4 }

    /// Test hook: the Swift layer's regions do nothing (master's calls); `false` in production.
    nonisolated(unsafe) static var testingBypass = false

    @inline(__always)
    static func enter(_ device: OpaquePointer, _ kind: Kind) -> Int32 {
        if testingBypass { return 0 }
        return mui_gpu_enter(UnsafeMutableRawPointer(device), kind.rawValue)
    }

    @inline(__always)
    static func exit(_ token: Int32) { mui_gpu_exit(token) }

    // Test hooks.
    static func testingBegin(dwellMilliseconds: Int32) { mui_gpu_testing_begin(dwellMilliseconds) }
    static func testingForceNextMake(_ force: Bool) { mui_gpu_testing_force_next_make(force) }
    static func testingEnd() { mui_gpu_testing_end() }
    static var testingMaxInside: Int { Int(mui_gpu_testing_max_inside()) }
    static var testingLive: Int { Int(mui_gpu_testing_live()) }
    static func testingCount(_ kind: Kind, locked: Bool) -> Int { Int(mui_gpu_testing_count(kind.rawValue, locked)) }
}
#endif
