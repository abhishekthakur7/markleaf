import Foundation

/// Runs an action on the next turn of the main queue, once however often it is asked for until then.
/// What is asked for while the action runs is done on the turn after.
@MainActor
final class OncePerTurn {
    private var isScheduled = false

    /// While one is scheduled, `action` is dropped.
    func schedule(_ action: @escaping @MainActor () -> Void) {
        guard !isScheduled else { return }
        isScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.isScheduled = false
            action()
        }
    }
}
