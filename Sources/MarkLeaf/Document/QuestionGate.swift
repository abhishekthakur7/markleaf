/// Lets one question be up at a time among the documents that share it, as those of a window do.
@MainActor
final class QuestionGate {
    private(set) var isAsking = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    /// Refuses while a question is up already.
    func askingAlone<Answer>(otherwise refusal: Answer, _ ask: () -> Answer) -> Answer {
        guard !isAsking else { return refusal }
        isAsking = true
        defer {
            isAsking = false
            waiting.forEach { $0.resume() }
            waiting = []
        }
        return ask()
    }

    /// Returns once no question is up.
    func answered() async {
        while isAsking {
            await withCheckedContinuation { waiting.append($0) }
        }
    }
}
