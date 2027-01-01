/// Runs asynchronous operations one after another, in the order they were asked for.
///
/// Without it, an operation that waits part-way lets the next one start and finish in the gap, and
/// then carries on from a state that is no longer there.
@MainActor
final class OneAtATime {
    private var isRunning = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func run<Result>(_ operation: () async -> Result) async -> Result {
        if isRunning {
            await withCheckedContinuation { waiting.append($0) }
        } else {
            isRunning = true
        }
        defer {
            if waiting.isEmpty {
                isRunning = false
            } else {
                waiting.removeFirst().resume()
            }
        }
        return await operation()
    }
}
