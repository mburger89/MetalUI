import Foundation
import Testing
@testable import MetalUISDLGPU
@testable import MetalUISDL
import MetalUIScene

// Record 458 (ruling GA-T): on Windows every SDL_GPU device on the WARP adapter shares one ID3D12Device and one
// shader JIT cache, and two devices creating, submitting and destroying at once crashed WARP's JIT in two CI runs.
// A process-wide lock (C, in SDLBridge, so the window renderer's calls take the same one) now covers device make and
// destroy, shader and pipeline and resource create, release and submit of a `direct3d12` device while two such
// devices are live. The tests force it on for any driver, so they run on Metal and lavapipe too.

private final class Tally: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func add() { lock.lock(); value += 1; lock.unlock() }
    var total: Int { lock.lock(); defer { lock.unlock() }; return value }
}

/// One round of the work a device does that the lock covers: create and drop a buffer and a transfer buffer, and
/// submit a batch (the compute pipeline too when the compiled shaders are here).
private func work(on device: SDLGPUDevice, pipeline: Bool) {
    _ = device.makeBuffer(size: 4096, usage: [.computeStorageRead, .computeStorageWrite])
    _ = device.makeTransferBuffer(size: 4096, direction: .upload)
    _ = try? device.submitBatchSynchronously { _ in }
    if pipeline, let library = try? SDLGPUShaderLibrary(directory: GPUTestSupport.compiledShaders),
       let blob = try? library.compute("append", for: device) {
        _ = device.makeComputePipeline(blob)
    }
}

@Suite(.serialized)
struct SDLGPUProcessLockTests {
    /// **P1** (`GA-T`), deterministic. With the lock forced for every driver, four devices working at once and a
    /// fifth made and destroyed beside them are never inside a guarded region together (the highest count of
    /// threads inside one is 1), every kind of region was entered under the lock, and each device ends released.
    /// Each region sleeps 2 ms inside, so without the lock they overlap every run.
    /// Mutation (record 458): `lock_mutex` made a no-op in `SDLGPUProcessLock.c` reddens the maximum (4 or more).
    @Test(.enabled(if: GPUTestSupport.available, GPUTestSupport.skipReason))
    func guardedRegionsOfSeveralDevicesNeverOverlap() throws {
        SDLGPUProcessLock.testingBegin(forceAll: true, dwellMilliseconds: 2)
        defer { SDLGPUProcessLock.testingEnd() }
        var devices: [SDLGPUDevice] = []
        for _ in 0..<4 { devices.append(try GPUTestSupport.requireDevice()) }
        #expect(SDLGPUProcessLock.testingLive == 4)
        let group = DispatchGroup()
        for device in devices {
            group.enter()
            Thread { for _ in 0..<6 { work(on: device, pipeline: true) }; group.leave() }.start()
        }
        group.enter()
        Thread {
            for _ in 0..<3 { if let short = SDLGPUDevice.make() { work(on: short, pipeline: false) } }
            group.leave()
        }.start()
        #expect(group.wait(timeout: .now() + 120) == .success, "every thread finished")
        for device in devices { device.waitForIdle() }
        devices.removeAll()
        let released = Date().addingTimeInterval(5)
        while SDLGPUProcessLock.testingLive > 0, Date() < released { Thread.sleep(forTimeInterval: 0.01) }
        #expect(SDLGPUProcessLock.testingLive == 0, "every device was unregistered when destroyed")
        #expect(SDLGPUProcessLock.testingMaxInside == 1, "never two guarded regions at once")
        for kind in [SDLGPUProcessLock.Kind.create, .release, .submit, .make, .destroy] {
            #expect(SDLGPUProcessLock.testingCount(kind, locked: true) > 0, "\(kind) was entered under the lock")
        }
    }

    /// **P2** (`GA-T`). With one device the lock is never taken on create, release or submit: they count as
    /// lock-free entries, and only the device's own make and destroy lock. Mutation: `mui_gpu_enter` always
    /// locking reddens the three locked counts.
    @Test(.enabled(if: GPUTestSupport.available, GPUTestSupport.skipReason))
    func oneDeviceTakesNoLockOnTheCallsAFrameMakes() throws {
        SDLGPUProcessLock.testingBegin(forceAll: true, dwellMilliseconds: 0)
        defer { SDLGPUProcessLock.testingEnd() }
        var device: SDLGPUDevice? = try GPUTestSupport.requireDevice()
        for _ in 0..<5 { work(on: try #require(device), pipeline: false) }
        device = nil
        // A batch's fence thread may hold the device a moment longer.
        let deadline = Date().addingTimeInterval(5)
        while SDLGPUProcessLock.testingLive > 0, Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
        for kind in [SDLGPUProcessLock.Kind.create, .release, .submit] {
            #expect(SDLGPUProcessLock.testingCount(kind, locked: true) == 0, "\(kind) took no lock")
            #expect(SDLGPUProcessLock.testingCount(kind, locked: false) > 0, "\(kind) was counted on the lock-free path")
        }
        #expect(SDLGPUProcessLock.testingCount(.make, locked: true) == 1)
        #expect(SDLGPUProcessLock.testingCount(.destroy, locked: true) == 1)
    }

    /// **P5** (`GA-T`). The window renderer's own SDL_GPU calls (C, in `SDLBridge.c`) take the same lock: an
    /// offscreen renderer's make, its frames' creates, releases and submits, and its destroy all pass through it.
    /// Mutation: `guarded_SubmitGPUCommandBuffer...` calling SDL directly reddens the submit count, the same for the
    /// releases and `mui_gpu_device_destroy_begin` (record 458).
    @MainActor
    @Test(.enabled(if: GPUTestSupport.available, GPUTestSupport.skipReason))
    func theWindowRenderersCallsPassThroughTheSameLock() throws {
        SDLGPUProcessLock.testingBegin(forceAll: true, dwellMilliseconds: 0)
        defer { SDLGPUProcessLock.testingEnd() }
        var renderer: SDLWindowRenderer? = try SDLWindowRenderer(offscreenWidth: 64, height: 64)
        let atlas = GlyphAtlas(width: 64, height: 64)
        var scene = Scene()
        scene.finalize()
        for _ in 0..<3 {
            let drawing = try #require(renderer)
            try #require(drawing.beginFrame() != nil && drawing.finishFrame(scene: scene, atlas: atlas))
        }
        _ = try renderer?.readPixels(width: 64, height: 64)
        renderer = nil
        #expect(SDLGPUProcessLock.testingLive == 0, "the renderer's device was registered and unregistered")
        #expect(SDLGPUProcessLock.testingCount(.make, locked: true) >= 1)
        #expect(SDLGPUProcessLock.testingCount(.destroy, locked: true) >= 1)
        for kind in [SDLGPUProcessLock.Kind.create, .release, .submit] {
            #expect(SDLGPUProcessLock.testingCount(kind, locked: false) > 0, "\(kind) passed through the lock")
        }
    }

    /// **P3** (`GA-T`), a pin on the cost: a lock-free or a locked region allocates nothing, so a loop of
    /// create-and-release calls on the calling thread makes the same allocations (SDL's own growth moves the count by one or two
    /// in 600; a guard that allocated once a call would add 50) as the same loop with the Swift regions bypassed
    /// (`testingBypass`, master's calls), with the lock forced and one device, forced and two devices, and not
    /// forced at all. A same-process comparison, no literal; Darwin only, the libmalloc counter.
    /// Mutation: an array allocated in `SDLGPUProcessLock.enter` (after the bypass) reddens all three; one in the C fast path reddens the lock-free and locked arms.
    #if canImport(Darwin)
    @Test(.enabled(if: GPUTestSupport.available, GPUTestSupport.skipReason))
    func theLockAddsNoAllocationToACreateAndReleaseLoop() throws {
        // One device throughout, so SDL's own growth is the same in all three arms; each arm is the least of three runs.
        func loop(_ device: SDLGPUDevice) throws -> Int {
            try (0..<3).map { _ in
                try #require(ThreadAllocations.count {
                    for _ in 0..<50 { _ = device.makeBuffer(size: 4096, usage: [.computeStorageRead]) }
                })
            }.min() ?? 0
        }
        SDLGPUProcessLock.testingBegin(forceAll: true, dwellMilliseconds: 0)
        defer { SDLGPUProcessLock.testingBypass = false; SDLGPUProcessLock.testingEnd() }
        let device = try GPUTestSupport.requireDevice()
        _ = try loop(device)                                    // warm up
        SDLGPUProcessLock.testingBypass = true
        let regionsOff = try loop(device)                       // master's calls: no region at all
        SDLGPUProcessLock.testingBypass = false
        let single = try loop(device)                           // forced, one device live: the lock-free path
        SDLGPUProcessLock.testingBegin(forceAll: false, dwellMilliseconds: 0)
        let unforced = try loop(device)                         // not applicable: a single atomic load
        SDLGPUProcessLock.testingBegin(forceAll: true, dwellMilliseconds: 0)
        let other = try GPUTestSupport.requireDevice()
        let shared = try loop(device)                           // two devices live: the locked path
        _ = other
        for (name, count) in [("lock-free", single), ("not applicable", unforced), ("locked", shared)] {
            #expect(abs(count - regionsOff) <= 2, "a \(name) region allocates nothing (\(count) against \(regionsOff) with no region)")
        }
    }
    #endif

    /// **P4** (`GA-T`), a stress run, probabilistic: four devices create shaders and compute pipelines, submit and
    /// drop buffers in a loop while short-lived devices are made and destroyed, on the driver the machine has
    /// (D3D12 on WARP in the Windows job, where it crashed before the lock; lavapipe on Linux; Metal on macOS,
    /// where it cannot fail either way). `METALUI_SUBMIT_STRESS_SECONDS` sets the time (default 3).
    @Test(.enabled(if: GPUTestSupport.available, GPUTestSupport.skipReason))
    func severalDevicesCreatingSubmittingAndDestroyingDoNotCrash() throws {
        let seconds = Double(ProcessInfo.processInfo.environment["METALUI_SUBMIT_STRESS_SECONDS"] ?? "") ?? 3
        let deadline = Date().addingTimeInterval(seconds)
        let rounds = Tally()
        let group = DispatchGroup()
        for _ in 0..<4 {
            let device = try GPUTestSupport.requireDevice()
            group.enter()
            Thread {
                while Date() < deadline { work(on: device, pipeline: true); rounds.add() }
                device.waitForIdle()
                group.leave()
            }.start()
        }
        group.enter()
        Thread {
            while Date() < deadline, let short = SDLGPUDevice.make() { work(on: short, pipeline: true); rounds.add() }
            group.leave()
        }.start()
        #expect(group.wait(timeout: .now() + seconds + 120) == .success, "every thread finished")
        #expect(rounds.total > 0, "the loops ran")
    }
}

#if canImport(Darwin)
import Darwin

/// The allocations a body makes on the calling thread (libmalloc's `malloc_logger`, as the root package's
/// `MetalUITestSupport.countAllocations`, which this package cannot import).
private enum ThreadAllocations {
    private typealias Logger = @convention(c) (UInt32, UInt, UInt, UInt, UInt, UInt32) -> Void
    nonisolated(unsafe) private static var seen = 0
    nonisolated(unsafe) private static var thread: pthread_t?
    nonisolated(unsafe) private static var chained: Logger?
    nonisolated(unsafe) private static let logger: Logger = { type, a1, a2, a3, result, skip in
        if type & 2 != 0, let thread = ThreadAllocations.thread, pthread_equal(thread, pthread_self()) != 0 { ThreadAllocations.seen += 1 }
        ThreadAllocations.chained?(type, a1, a2, a3, result, skip)
    }

    static func count(_ body: () -> Void) -> Int? {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "malloc_logger") else { return nil }
        let slot = symbol.assumingMemoryBound(to: Logger?.self)
        chained = slot.pointee
        seen = 0
        thread = pthread_self()
        slot.pointee = logger
        body()
        slot.pointee = chained
        thread = nil
        return seen
    }
}
#endif
