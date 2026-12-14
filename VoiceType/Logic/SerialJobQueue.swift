/// Runs async jobs strictly one after another on the main actor, in the order they were added.
/// Used so two dictations finishing close together never paste at the same time
/// (which would mix up the clipboard snapshot and restore).
@MainActor
final class SerialJobQueue {
    private var tail: Task<Void, Never>?

    func enqueue(_ job: @escaping @MainActor () async -> Void) {
        let previous = tail
        tail = Task {
            await previous?.value
            await job()
        }
    }

    /// Waits until every job queued so far has finished.
    func drain() async {
        await tail?.value
    }
}
