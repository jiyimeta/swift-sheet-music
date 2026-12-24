import SheetMusicFoundation

/// Owns a mutable `Score` plus undo/redo stacks of inverse commands.
///
/// All mutations to the score must go through `apply(_:)`. Each apply
/// pushes the inverse onto the undo stack; `undo()` pops it, applies
/// it, and moves the *new* inverse onto the redo stack; `redo()` does
/// the symmetric move back.
///
/// `ScoreEditor` is a `final class` so a host app can keep a stable reference to register with `UndoManager`.
///
/// Deliberately NOT `@MainActor`. The Android JNI process pumps no main runloop, so a main-actor hop from an entry
/// point is scheduled and never resumed; the editor has to be drivable synchronously from whatever thread calls in.
/// It is not `Sendable` — hold one per isolation domain, which is what both hosts do.
public final class ScoreEditor {
    public private(set) var score: Score
    private var ids = EIDAllocator()

    /// A value snapshot for planning; undo and redo never roll back the live allocator.
    public var idAllocator: EIDAllocator {
        ids
    }

    private var undoStack: [any EditCommand] = []
    private var redoStack: [any EditCommand] = []
    #if DEBUG
        private var undoIdentityStack: [Set<EID>] = []
        private var redoIdentityStack: [Set<EID>] = []
        /// The identifier set the last completed seam's gate saw, kept as the next seam's "before" set. `score`
        /// changes only through `init` and the three seams. A set is kept only once a seam has completed, and that
        /// seam's out-assert proved every identifier assigned, so the next seam's `assignMissingIDs` changes nothing
        /// — it neither mints nor resolves a tuplet endpoint. Each seam clears the set before its command runs, so a
        /// command that throws after moving the score leaves nothing to trust.
        private var checkedIDs: Set<EID>?

        /// What the last completed gate saw, for the tests that pin when it is kept and when it is dropped.
        var checkedIdentifiersForTesting: Set<EID>? {
            checkedIDs
        }
    #endif
    /// Voice-element slot most recently touched (by `apply`,
    /// `undo`, or `redo`). Hosts use this to scroll the affected
    /// measure into view, position a cursor, etc. `nil` until the
    /// first edit lands.
    public private(set) var lastAffectedLocation: VoiceElementID?

    /// Identifies the adopted score with this editor's live allocator, without adding an undo step.
    /// This also covers the spec's ScoreEditSession.init chokepoint: the session constructs an editor,
    /// while hosts constructing an editor directly receive the same fully identified initial state.
    public init(score: Score) {
        self.score = score
        self.score.assignMissingIDs(using: &ids)
    }

    public var canUndo: Bool {
        !undoStack.isEmpty
    }

    public var canRedo: Bool {
        !redoStack.isEmpty
    }

    /// Applies `command`, pushes its inverse onto the undo stack,
    /// and clears the redo stack (a fresh edit invalidates redo).
    public func apply(_ command: any EditCommand) throws {
        score.assignMissingIDs(using: &ids)
        #if DEBUG
            let previousIDs = identifiersAtSeamStart()
        #endif
        let inverse = try command.apply(to: &score, ids: &ids)
        assert(!score.hasUnassignedIDs, "command dropped element identifiers")
        #if DEBUG
            // Gate 5's reach and low-level bypass are documented at check(_:ids:at:).
            checkedIDs = EditingIdentityInvariants.check(score, ids: ids, at: .apply)
            undoIdentityStack.append(previousIDs)
            redoIdentityStack.removeAll()
        #endif
        undoStack.append(inverse)
        redoStack.removeAll()
        lastAffectedLocation = command.affectedLocation
    }

    /// Applies the most recent inverse off the undo stack, pushing
    /// *its* inverse onto the redo stack.
    ///
    /// The entry is only removed from `undoStack` once `apply`
    /// succeeds — peek, then pop on success — so a throwing inverse
    /// (a precondition of its own that no longer holds) leaves the
    /// stack exactly as it was rather than losing the entry while
    /// the score stays unmoved.
    ///
    /// Debug gate 7a compares the structural identifier set with the corresponding pre-apply snapshot.
    /// It covers editor/session undo only: a bare command followed by manually applying its returned
    /// inverse is invisible to this stack and is not checked. Gate 5 still checks each covered entry point.
    public func undo() throws {
        guard let inverse = undoStack.last else {
            throw SheetMusicError.invalidEdit(EditRefusal(
                operation: "undo",
                reason: .nothingToUndo,
            ))
        }
        score.assignMissingIDs(using: &ids)
        #if DEBUG
            let postApplyIDs = identifiersAtSeamStart()
        #endif
        let redo = try inverse.apply(to: &score, ids: &ids)
        assert(!score.hasUnassignedIDs, "command dropped element identifiers")
        #if DEBUG
            // Gate 7a's bare-inverse blind spot is documented on undo(); count only completed checks.
            let walk = EditingIdentityInvariants.walk(score, ids: ids)
            assert(EditingIdentityInvariants.restoresIDs(
                undoIdentityStack[undoIdentityStack.count - 1],
                after: walk.identifiers,
            ), "undo changed the structural identifier set")
            EditingIdentityInvariants.check(walk, of: score, at: .undo)
            checkedIDs = walk.identifiers
            undoIdentityStack.removeLast()
            redoIdentityStack.append(postApplyIDs)
        #endif
        undoStack.removeLast()
        redoStack.append(redo)
        lastAffectedLocation = inverse.affectedLocation
    }

    /// Symmetric counterpart of `undo()`; see its doc comment for
    /// why the pop is deferred until after a successful `apply`.
    ///
    /// Debug gate 7b catches an inverse-of-an-inverse that re-mints identifiers instead of restoring
    /// the undone edit's identifier set. Like gate 7a, it cannot see a bare inverse applied by hand.
    public func redo() throws {
        guard let command = redoStack.last else {
            throw SheetMusicError.invalidEdit(EditRefusal(
                operation: "redo",
                reason: .nothingToRedo,
            ))
        }
        score.assignMissingIDs(using: &ids)
        #if DEBUG
            let previousIDs = identifiersAtSeamStart()
        #endif
        let inverse = try command.apply(to: &score, ids: &ids)
        assert(!score.hasUnassignedIDs, "command dropped element identifiers")
        #if DEBUG
            let walk = EditingIdentityInvariants.walk(score, ids: ids)
            assert(EditingIdentityInvariants.restoresIDs(
                redoIdentityStack[redoIdentityStack.count - 1],
                after: walk.identifiers,
            ), "redo changed the identifier set the undone edit produced")
            EditingIdentityInvariants.check(walk, of: score, at: .redo)
            checkedIDs = walk.identifiers
            redoIdentityStack.removeLast()
            undoIdentityStack.append(previousIDs)
        #endif
        redoStack.removeLast()
        undoStack.append(inverse)
        lastAffectedLocation = command.affectedLocation
    }

    #if DEBUG
        /// The score's identifier set as a seam starts: the kept set when the last seam completed (see `checkedIDs`
        /// for why it is still the score's), else a fresh walk. Clears the kept set either way, so a command that
        /// throws after moving the score leaves nothing stale for the next seam to trust.
        private func identifiersAtSeamStart() -> Set<EID> {
            defer { checkedIDs = nil }
            return checkedIDs ?? Set(EditingIdentityInvariants.identifiers(in: score))
        }
    #endif
}
