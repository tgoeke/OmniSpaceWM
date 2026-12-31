import Foundation
import OmniSpaceParkSettings
import Synchronization

typealias Instant = ContinuousClock.Instant

final class Shared<Value: Sendable>: Sendable {
    let value: Mutex<Value>
    init(_ value: Value) { self.value = Mutex(value) }
}

/// How much longer than usual a run takes, because a slow application still answers. All later limits move by the same time.
public final class ExtraTime: Sendable {
    private let most: Duration
    private let taken = Mutex(Duration.zero)

    public init(_ limits: Limits) { most = limits.extraTime }

    public var used: Duration { taken.withLock { $0 } }

    /// Waits until `usual`, and then for as long as is used until then.
    public func wait(until usual: ContinuousClock.Instant) {
        while case let rest = usual + used - .now, rest > .zero { Thread.sleep(forTimeInterval: rest.inSeconds) }
    }

    /// Takes as much as is needed to go on until `wanted`, and gives the new end. That is an earlier one if there is not enough
    /// left. `usual` is the end without any extra time.
    func extend(_ usual: Instant, to wanted: Instant) -> Instant {
        taken.withLock {
            $0 = max($0, min(most, wanted - usual))
            return min(wanted, usual + $0)
        }
    }
}

/// Runs every job on its own thread, and returns the results that are ready at the deadline.
/// A job that never ends is left behind, and a late result is dropped. After the deadline, none is started.
/// `meanwhile` runs on this thread, and must end at the deadline by itself. `extend` is asked at the deadline, and from then on
/// also each time that a job ends. It gets those that are left and gives a later deadline, or nil to stop.
func runTogether<Key: Hashable & Sendable, Value: Sendable>(
    _ keys: [Key], until deadline: Instant, meanwhile: () -> Void = {},
    extend: (Set<Key>) -> Instant? = { _ in nil }, _ job: @escaping @Sendable (Key) -> Value
) -> [Key: Value] {
    guard .now < deadline else { return [:] }
    let results = Shared<[Key: Value]>([:])
    let finished = DispatchSemaphore(value: 0)
    for key in keys {
        Thread.detachNewThread {
            let result = job(key)
            results.value.withLock { $0[key] = result }
            finished.signal()
        }
    }
    meanwhile()
    var (deadline, isExtended, left) = (deadline, false, keys.count)
    while left > 0 {
        let isTooLate = finished.wait(timeout: .now() + max(0, (deadline - .now).inSeconds)) == .timedOut
        if !isTooLate { left -= 1 }
        guard left > 0, isTooLate || isExtended else { continue }
        let done = results.value.withLock { Set($0.keys) }
        guard let later = extend(Set(keys).subtracting(done)) else { break }
        (deadline, isExtended) = (later, true)
    }
    return results.value.withLock { $0 }
}
