import Foundation
import OmniSpaceParkSettings
import Synchronization

typealias Instant = ContinuousClock.Instant

final class Shared<Value: Sendable>: Sendable {
    let value: Mutex<Value>
    init(_ value: Value) { self.value = Mutex(value) }
}

/// Runs every job on its own thread, and returns the results that are ready at the deadline.
/// A job that never ends is left behind, and a late result is dropped. After the deadline, none is started.
/// `meanwhile` runs on this thread, and must end at the deadline by itself.
func runTogether<Key: Hashable & Sendable, Value: Sendable>(
    _ keys: [Key], until deadline: Instant, meanwhile: () -> Void = {}, _ job: @escaping @Sendable (Key) -> Value
) -> [Key: Value] {
    guard .now < deadline else { return [:] }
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
    meanwhile()
    _ = group.wait(timeout: .now() + max(0, (deadline - .now).inSeconds))
    return results.value.withLock { $0 }
}
