/// Reusable working buffers for `CoverageRasterizer.rasterize` and `BoxBlur.blur` (P4 lane 2, rulings
/// `OS-H`, `OS-L`): the winding cells (`Double`) and the blur's two `Int32` planes and column sums, which a
/// rasterization used to allocate and zero per call. A value type, so it is `Sendable` and bit-identical on
/// every platform (`GX-B`); this target still imports nothing.
///
/// **Borrow rule (`OS-L`).** A scratch is passed `inout` into one call and is not held across a closure or a
/// nested leaf. Each buffer is *taken out* of the scratch (the slot is left empty) and *returned* after use,
/// so even a re-entrant caller sees an empty slot and allocates its own: it can never alias a live buffer.
/// **Zero-filled on every take**: a stale cell would change bytes. **Capped**: a returned buffer longer than
/// `capacityLimit` elements is dropped, so one huge raster does not pin memory.
package struct RasterScratch: Sendable {
    /// The largest buffer (in elements) the scratch keeps.
    package static let capacityLimit = 1 << 22

    /// The three `Int32` buffers of a blur.
    package enum Slot: Int, CaseIterable, Sendable { case a, b, sums }

    private var cells: [Double] = []
    private var ints: [[Int32]] = [[], [], []]

    package init() {}

    /// Elements currently held across all slots (a read-back for tests).
    package var heldElements: Int { cells.count + ints.reduce(0) { $0 + $1.count } }

    /// `count` zeros, reusing the held buffer's storage when it has any.
    package mutating func takeCells(count: Int) -> [Double] {
        var buffer = cells
        cells = []
        RasterScratch.zero(&buffer, count: count)
        return buffer
    }

    /// Hands `buffer` back; it is dropped when longer than `capacityLimit`.
    package mutating func returnCells(_ buffer: [Double]) {
        cells = buffer.count <= RasterScratch.capacityLimit ? buffer : []
    }

    /// `count` zeros for `slot`.
    package mutating func takeInts(_ slot: Slot, count: Int) -> [Int32] {
        var buffer = ints[slot.rawValue]
        ints[slot.rawValue] = []
        RasterScratch.zero(&buffer, count: count)
        return buffer
    }

    /// Hands `buffer` back to `slot`; it is dropped when longer than `capacityLimit`.
    package mutating func returnInts(_ slot: Slot, _ buffer: [Int32]) {
        ints[slot.rawValue] = buffer.count <= RasterScratch.capacityLimit ? buffer : []
    }

    /// `buffer` as exactly `count` zeros, its storage kept when it is big enough. The held prefix is cleared by a plain
    /// pointer loop and a missing tail is appended without an iterator: `append(contentsOf: repeatElement(…))` walks a
    /// generic iterator and allocates as it goes in an unoptimized build, which made this the largest cost of a blur in
    /// a test (record 513).
    private static func zero(_ buffer: inout [Double], count: Int) {
        if buffer.count > count { buffer.removeSubrange(count...) }
        let held = buffer.count
        buffer.withUnsafeMutableBufferPointer { p in
            guard let base = p.baseAddress else { return }
            var i = 0
            while i < held { base[i] = 0; i += 1 }
        }
        guard held < count else { return }
        if buffer.capacity < count {
            // A new allocation either way: fill it where it is made.
            buffer = [Double](unsafeUninitializedCapacity: count) { p, initialized in
                guard let base = p.baseAddress else { return }
                var i = 0
                while i < count { base[i] = 0; i += 1 }
                initialized = count
            }
        } else {
            // Room already held: no allocation, one element at a time (the iterator form allocated per element).
            while buffer.count < count { buffer.append(0) }
        }
    }

    /// As above for the blur's `Int32` planes.
    private static func zero(_ buffer: inout [Int32], count: Int) {
        if buffer.count > count { buffer.removeSubrange(count...) }
        let held = buffer.count
        buffer.withUnsafeMutableBufferPointer { p in
            guard let base = p.baseAddress else { return }
            var i = 0
            while i < held { base[i] = 0; i += 1 }
        }
        guard held < count else { return }
        if buffer.capacity < count {
            // A new allocation either way: fill it where it is made.
            buffer = [Int32](unsafeUninitializedCapacity: count) { p, initialized in
                guard let base = p.baseAddress else { return }
                var i = 0
                while i < count { base[i] = 0; i += 1 }
                initialized = count
            }
        } else {
            // Room already held: no allocation, one element at a time (the iterator form allocated per element).
            while buffer.count < count { buffer.append(0) }
        }
    }
}
