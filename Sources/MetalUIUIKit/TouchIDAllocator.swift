#if canImport(UIKit)

/// Gives each finger on the screen a small id that is stable from its first touch to its last and is reused once free (ruling
/// `UK-D`): two fingers get 0 and 1, and after both lift the next finger gets 0 again. `TouchEvent.id` is this id, so the
/// core never holds a `UITouch`.
struct TouchIDAllocator {
    private var ids: [ObjectIdentifier: Int] = [:]

    /// The id of the touch `key` names: the one it already has, or else the lowest id no live touch holds.
    mutating func id(for key: ObjectIdentifier) -> Int {
        if let known = ids[key] { return known }
        let held = Set(ids.values)
        var next = 0
        while held.contains(next) { next += 1 }
        ids[key] = next
        return next
    }

    /// Frees the id of the touch `key` names, once it has ended or been cancelled.
    mutating func release(_ key: ObjectIdentifier) {
        ids[key] = nil
    }
}
#endif
