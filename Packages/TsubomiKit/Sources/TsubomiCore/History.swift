import Foundation

/// What to go back to, and forward.
public struct History<State: Equatable & Sendable>: Sendable {
    private var past: [State] = []
    private var future: [State] = []
    private var last: (touch: Item, time: Date)?
    /// A held arrow, or a few presses in a row, are one undo.
    private let sameTouch: TimeInterval

    public init(sameTouch: TimeInterval) { self.sameTouch = sameTouch }

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    /// Before a change, with things as they are. Changes to the same `touch`
    /// that follow closely are one.
    public mutating func note(_ state: State, touch: Item? = nil, at now: Date = .now) {
        let isSame = touch != nil && last?.touch == touch && now.timeIntervalSince(last!.time) < sameTouch
        last = touch.map { ($0, now) }
        guard !isSame, past.last != state else { return }
        past.append(state)
        future = []
    }

    public mutating func undo(from state: State) -> State? {
        last = nil
        // Something was picked up and put back where it was.
        while past.last == state { past.removeLast() }
        guard let before = past.popLast() else { return nil }
        future.append(state)
        return before
    }

    public mutating func redo(from state: State) -> State? {
        last = nil
        guard let after = future.popLast() else { return nil }
        past.append(state)
        return after
    }
}
