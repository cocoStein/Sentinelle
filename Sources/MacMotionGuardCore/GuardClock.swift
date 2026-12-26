import Foundation

public final class SystemGuardClock: GuardClock {
    public init() {}

    public var now: Date { Date() }

    public func schedule(after interval: TimeInterval, execute: @escaping () -> Void) -> GuardTimerToken {
        let token = DispatchTimerToken()
        let work = DispatchWorkItem {
            guard !token.isCancelled else { return }
            execute()
        }
        token.work = work
        DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: work)
        return token
    }
}

private final class DispatchTimerToken: GuardTimerToken {
    var work: DispatchWorkItem?
    private(set) var isCancelled = false

    func cancel() {
        isCancelled = true
        work?.cancel()
        work = nil
    }
}

/// Deterministic clock for state-machine tests. Advance time to fire due timers.
public final class ManualGuardClock: GuardClock {
    public private(set) var now: Date
    private var nextID = 0
    private var pending: [ManualTimerToken] = []

    public init(now: Date = Date(timeIntervalSince1970: 1_700_000_000)) {
        self.now = now
    }

    public func schedule(after interval: TimeInterval, execute: @escaping () -> Void) -> GuardTimerToken {
        nextID += 1
        let token = ManualTimerToken(id: nextID, fireDate: now.addingTimeInterval(interval), execute: execute)
        pending.append(token)
        return token
    }

    public func advance(by interval: TimeInterval) {
        let target = now.addingTimeInterval(interval)
        while true {
            let due = pending
                .filter { !$0.isCancelled && $0.fireDate <= target }
                .sorted { lhs, rhs in
                    if lhs.fireDate != rhs.fireDate { return lhs.fireDate < rhs.fireDate }
                    return lhs.id < rhs.id
                }
            guard let next = due.first else { break }
            now = next.fireDate
            pending.removeAll { $0.id == next.id }
            if !next.isCancelled {
                next.execute()
            }
        }
        now = target
        pending.removeAll { $0.isCancelled }
    }

    public var pendingCount: Int {
        pending.filter { !$0.isCancelled }.count
    }
}

private final class ManualTimerToken: GuardTimerToken {
    let id: Int
    let fireDate: Date
    let execute: () -> Void
    private(set) var isCancelled = false

    init(id: Int, fireDate: Date, execute: @escaping () -> Void) {
        self.id = id
        self.fireDate = fireDate
        self.execute = execute
    }

    func cancel() {
        isCancelled = true
    }
}
