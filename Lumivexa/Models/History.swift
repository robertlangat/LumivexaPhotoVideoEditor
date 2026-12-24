import Foundation

/// Value-type undo/redo. The limit only guards memory; edit states are a few KB each.
struct History<State: Equatable> {
    private(set) var current: State
    private var past: [State] = []
    private var future: [State] = []
    let limit: Int

    init(_ initial: State, limit: Int = 500) { current = initial; self.limit = limit }

    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    mutating func commit(_ state: State) {
        guard state != current else { return }
        past.append(current)
        if past.count > limit { past.removeFirst(past.count - limit) }
        current = state
        future.removeAll()
    }

    mutating func undo() { guard let last = past.popLast() else { return }; future.append(current); current = last }
    mutating func redo() { guard let next = future.popLast() else { return }; past.append(current); current = next }
}
