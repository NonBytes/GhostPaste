// A bounded undo/redo history of whole-value snapshots: each entry is "what the value was before
// one edit." Shared by ImageSession (RedactionBox arrays) and AppPreferences (the custom masking
// words string) so both don't keep separate copies of the same push/cap/undo/redo logic.
struct UndoRedoStack<Snapshot: Equatable> {
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []
    private let limit: Int

    init(limit: Int = 60) {
        self.limit = limit
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// Records `previous` as what the current value replaced, and drops any redo history.
    mutating func push(_ previous: Snapshot) {
        undoStack.append(previous)
        if undoStack.count > limit { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    /// Pops the value to restore, filing `current` away so `redo` can get back to it.
    mutating func undo(current: Snapshot) -> Snapshot? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        return previous
    }

    /// Pops the value to restore, filing `current` away so `undo` can get back to it.
    mutating func redo(current: Snapshot) -> Snapshot? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        return next
    }

    mutating func reset() {
        undoStack.removeAll()
        redoStack.removeAll()
    }
}
