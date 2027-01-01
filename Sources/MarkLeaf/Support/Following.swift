import Observation

/// Hands `subject` what `read` returns, now and again each time something observable that `read` used
/// has changed. What `apply` uses is not followed. `subject` is held weakly, and following ends with it.
@MainActor
func follow<Subject: AnyObject & Sendable, Value>(
    _ read: @escaping @MainActor () -> Value,
    for subject: Subject,
    apply: @escaping @MainActor (Subject, Value) -> Void
) {
    let value = withObservationTracking(read) { [weak subject] in
        Task { @MainActor in
            if let subject {
                follow(read, for: subject, apply: apply)
            }
        }
    }
    apply(subject, value)
}
