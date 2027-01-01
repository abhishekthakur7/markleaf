import Foundation
import os

/// Asks the file system off the main thread, as a volume that has stopped answering holds whoever
/// asks it anything. What a disk answers at once is still used at once.
@MainActor
enum FileRead {
    /// How long the main thread waits for an answer before it goes on without one.
    nonisolated static let patience = DispatchTimeInterval.milliseconds(200)

    private nonisolated static let queue = DispatchQueue(
        label: "FileRead", qos: .userInteractive, attributes: .concurrent
    )
    /// How many answers are overdue from each folder. One that has any is not waited for again.
    private static var overdue: [String: Int] = [:]

    /// Calls `receive` with what `read` makes of the file, before returning if that takes no longer
    /// than `patience`.
    static func start<Value: Sendable>(
        of url: URL, patience: DispatchTimeInterval = patience,
        _ read: @escaping @Sendable (URL) -> Value, then receive: @escaping @MainActor (Value) -> Void
    ) {
        guard url.isFileURL else { return receive(read(url)) }
        let folder = url.deletingLastPathComponent().path
        let isWaiting = patience != .nanoseconds(0) && overdue[folder] == nil
        let answer = OSAllocatedUnfairLock(initialState: (value: Value?.none, isWaitedFor: isWaiting))
        let arrival = DispatchSemaphore(value: 0)
        queue.async {
            let value = read(url)
            let isWaitedFor = answer.withLock {
                $0.value = value
                return $0.isWaitedFor
            }
            arrival.signal()
            guard !isWaitedFor else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    overdue[folder] = overdue[folder].flatMap { $0 > 1 ? $0 - 1 : nil }
                    receive(value)
                }
            }
        }
        if isWaiting {
            _ = arrival.wait(timeout: .now() + patience)
        }
        let value: Value? = answer.withLock {
            guard $0.isWaitedFor else { return nil }
            $0.isWaitedFor = false
            return $0.value
        }
        if let value {
            receive(value)
        } else {
            overdue[folder, default: 0] += 1
        }
    }

    nonisolated static func value<Value: Sendable>(
        of url: URL, _ read: @escaping @Sendable (URL) -> Value
    ) async -> Value {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: read(url)) }
        }
    }
}
