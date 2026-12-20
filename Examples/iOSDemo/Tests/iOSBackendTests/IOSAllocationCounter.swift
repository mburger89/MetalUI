#if os(iOS)
import Darwin

// A copy of `Tests/MetalUITestSupport/AllocationCounter.swift`'s `countAllocations` (`MetalUITestSupport` is no product, so the
// iOS test target carries its own, ruling `UR-J`). PA-J: the one thread-filtered allocation counter of the test targets that count a kernel's heap work.
// libmalloc's `malloc_logger` is process-wide, so it counts only allocations made on the thread that asked
// (Swift Testing runs a main-actor test on a pool thread, and the runtime's own threads allocate too).
// Pins built on it are differential (N elements against 5N), never absolute numbers.

private typealias MallocLogger = @convention(c) (UInt32, UInt, UInt, UInt, UInt, UInt32) -> Void

/// `MALLOC_LOG_TYPE_ALLOCATE` from libmalloc.
private let mallocLogTypeAllocate: UInt32 = 2
/// `MALLOC_LOG_TYPE_DEALLOCATE`: set with `ALLOCATE` on a realloc.
private let mallocLogTypeDeallocate: UInt32 = 4

/// The size from which the profile counts an allocation as large: libmalloc's cut between its small and large zones is
/// 128 KiB on Apple silicon, and a large block freed is one the allocator keeps (`Malloc Large (empty)`, record 420).
let largeAllocationBytes = 131_072

nonisolated(unsafe) private var allocationsSeen = 0
nonisolated(unsafe) private var bytesSeen = 0
nonisolated(unsafe) private var largeSeen = 0
nonisolated(unsafe) private var largeBytesSeen = 0
nonisolated(unsafe) private var profiledBytesSeen = 0
nonisolated(unsafe) private var countedThread: pthread_t?
nonisolated(unsafe) private var chainedLogger: MallocLogger?

/// Runs inside malloc on every thread; must not allocate.
nonisolated(unsafe) private let countingLogger: MallocLogger = { type, a1, a2, a3, result, skip in
    if type & mallocLogTypeAllocate != 0,
       let thread = countedThread, pthread_equal(thread, pthread_self()) != 0 {
        allocationsSeen += 1
        bytesSeen += Int(a2)
        // A realloc (allocate and deallocate set) carries the new size in `a3`; `a2` is the old pointer (`G51`).
        let size = Int(type & mallocLogTypeDeallocate != 0 ? a3 : a2)
        profiledBytesSeen += size
        if size >= largeAllocationBytes { largeSeen += 1; largeBytesSeen += size }
    }
    chainedLogger?(type, a1, a2, a3, result, skip)
}

/// The heap allocations `body` makes on the calling thread, or `nil` when libmalloc no longer exports its logger
/// (a caller `#require`s a value: replace the instrument, do not skip it). Not re-entrant, and no test may run
/// another counter at once (`--no-parallel`).
func countAllocations(_ body: () -> Void) -> Int? {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "malloc_logger") else { return nil }
    let slot = symbol.assumingMemoryBound(to: MallocLogger?.self)
    _ = countingLogger
    _ = mallocLogTypeAllocate
    chainedLogger = slot.pointee
    allocationsSeen = 0
    countedThread = pthread_self()
    slot.pointee = countingLogger
    body()
    slot.pointee = chainedLogger
    countedThread = nil
    return allocationsSeen
}

#endif
