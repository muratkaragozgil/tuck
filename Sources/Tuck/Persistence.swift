import Foundation
import TuckCore

/// Runs every disk operation on one serial queue, off the main thread, in the order it was asked for.
final class Persistence: @unchecked Sendable {
    // Safe to share: `store` is immutable and only ever touched on `queue`.
    private let store: HistoryStore
    private let queue = DispatchQueue(label: "io.target1m.tuck.storage", qos: .utility)

    init(store: HistoryStore) {
        self.store = store
    }

    func loadIndex() throws -> [ClipItem]? {
        try queue.sync { try store.loadIndex() }
    }

    func saveIndex(_ items: [ClipItem]) {
        queue.async { [store] in try? store.saveIndex(items) }
    }

    func savePayload(_ payload: ClipPayload, id: UUID) {
        queue.async { [store] in try? store.savePayload(payload, id: id) }
    }

    func deletePayloads(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        queue.async { [store] in ids.forEach { store.deletePayload(id: $0) } }
    }

    func loadPayloadNow(id: UUID) -> ClipPayload? {
        queue.sync { try? store.loadPayload(id: id) }
    }

    func loadPayload(id: UUID, completion: @escaping @MainActor @Sendable (ClipPayload?) -> Void) {
        queue.async { [store] in
            let payload = try? store.loadPayload(id: id)
            Task { @MainActor in completion(payload) }
        }
    }

    func removeOrphans(keeping ids: Set<UUID>) {
        queue.async { [store] in store.removeOrphans(keeping: ids) }
    }

    func eraseAll() {
        queue.sync { store.deleteAll() }
    }

    /// Waits for every write asked for so far.
    func flush() {
        queue.sync {}
    }
}
