import Foundation
import OmniSpaceParkSettings
import Synchronization

typealias Instant = ContinuousClock.Instant

private final class Shared<Value: Sendable>: Sendable {
    let value: Mutex<Value>
    init(_ value: Value) { self.value = Mutex(value) }
}

/// Runs every job on its own thread, and returns the results that are ready at the deadline.
/// A job that never ends is left behind, and a late result is dropped.
func runTogether<Key: Hashable & Sendable, Value: Sendable>(
    _ keys: [Key], until deadline: Instant, _ job: @escaping @Sendable (Key) -> Value
) -> [Key: Value] {
    let results = Shared<[Key: Value]>([:])
    let group = DispatchGroup()
    for key in keys {
        group.enter()
        Thread.detachNewThread {
            let result = job(key)
            results.value.withLock { $0[key] = result }
            group.leave()
        }
    }
    _ = group.wait(timeout: .now() + max(0, (deadline - .now).inSeconds))
    return results.value.withLock { $0 }
}
