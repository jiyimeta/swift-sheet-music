import SheetMusicFoundation

#if DEBUG
    /// Debug-only identity gates for the structural spine, voice contents, and system-lane occupants.
    enum EditingIdentityInvariants {
        /// A chord's own note identifiers, plus each grace chord's note identifiers. Shared so the
        /// production gate and test fixtures that need "every note in this chord" (e.g. copy/paste
        /// disjointness checks) cannot drift on what counts as a note.
        ///
        /// Because `GraceTransportFixtures.allNoteIDs` delegates here (see its doc comment), this
        /// function and that test helper now share fate on traversal-completeness bugs: a future
        /// site that mints note identifiers without going through here (a new nested-note slot, a
        /// third grace list, …) is invisible to both at once. Extending what this function walks
        /// must come with a hardcoded-count regression test — the pattern in
        /// `identifierTraversalCountsTupletSlotsNotEndpointReferences` and
        /// `traversalCountsGraceSlotsAndRejectsCrossCollectionDuplicates` — rather than relying on
        /// the delegation to catch the gap. Built from `forEachNoteIdentifier(of:_:)`, the walk the gate takes.
        static func noteIdentifiers(of chord: Chord) -> [EID] {
            var result: [EID] = []
            forEachNoteIdentifier(of: chord) { result.append($0) }
            return result
        }

        static func identifiers(in score: Score) -> [EID] {
            var result: [EID] = []
            forEachIdentifier(in: score) { result.append($0) }
            return result
        }

        /// Visits every structural identifier `identifiers(in:)` returns, in the same order, without building the
        /// intermediate arrays: the gates run at every seam of a debug build, and on a 127-bar, 6-staff score the
        /// array-building walk alone took 7.8 ms a call. Both entry points share this walk, so what counts as an
        /// identifier cannot drift between the gates and the tests that read `identifiers(in:)`.
        static func forEachIdentifier(in score: Score, _ visit: (EID) -> Void) {
            for index in score.parts.indices {
                visit(score.parts.eid(at: index))
            }
            for part in score.parts {
                for index in part.staves.indices {
                    visit(part.staves.eid(at: index))
                }
                for staff in part.staves {
                    for measure in staff.measures {
                        for voice in measure.voices {
                            for index in voice.elements.indices {
                                visit(voice.elements.eid(at: index))
                            }
                            for element in voice.elements {
                                guard case let .chord(chord) = element else { continue }
                                for index in chord.graceNotesBefore.indices {
                                    visit(chord.graceNotesBefore.eid(at: index))
                                }
                                for index in chord.graceNotesAfter.indices {
                                    visit(chord.graceNotesAfter.eid(at: index))
                                }
                                forEachNoteIdentifier(of: chord, visit)
                            }
                            for index in voice.tuplets.indices {
                                visit(voice.tuplets.eid(at: index))
                            }
                        }
                    }
                }
            }
            for index in score.systemMeasures.indices {
                visit(score.systemMeasures.eid(at: index))
            }
            for column in score.systemMeasures {
                for index in column.elements.indices {
                    visit(column.elements.eid(at: index))
                }
            }
        }

        /// Visits a chord's own note identifiers, then each grace chord's (before, then after): what
        /// `noteIdentifiers(of:)` lists, which is built from this.
        static func forEachNoteIdentifier(of chord: Chord, _ visit: (EID) -> Void) {
            for index in chord.notes.indices {
                visit(chord.notes.eid(at: index))
            }
            for grace in chord.graceNotesBefore.values {
                for index in grace.notes.indices {
                    visit(grace.notes.eid(at: index))
                }
            }
            for grace in chord.graceNotesAfter.values {
                for index in grace.notes.indices {
                    visit(grace.notes.eid(at: index))
                }
            }
        }

        /// What one walk of the score tells the two identifier gates, and the set it collected on the way.
        struct Walk {
            var identifiers = Set<EID>()
            var unique = true
            var covered = true
        }

        /// The walk `check` runs, and the one `hasUniqueIDs` / `allocatorCovers` answer from, so the collision tests
        /// below them exercise the very decisions the gate makes. With no allocator, coverage is not asked.
        static func walk(_ score: Score, ids: EIDAllocator?) -> Walk {
            var result = Walk()
            forEachIdentifier(in: score) { id in
                if !result.identifiers.insert(id).inserted { result.unique = false }
                if let ids, id.first == ids.actor, id.second > ids.counter { result.covered = false }
            }
            return result
        }

        static func hasUniqueIDs(_ score: Score) -> Bool {
            walk(score, ids: nil).unique
        }

        /// Mark endpoints are legal; every endpoint must name an ordered member of its owning voice.
        static func hasValidTupletEndpoints(in score: Score) -> Bool {
            for part in score.parts {
                for staff in part.staves {
                    for measure in staff.measures {
                        for voice in measure.voices {
                            for tuplet in voice.tuplets {
                                guard case let .element(first) = tuplet.first,
                                      case let .element(last) = tuplet.last,
                                      let start = voice.elements.index(of: first),
                                      let end = voice.elements.index(of: last), start <= end
                                else { return false }
                            }
                        }
                    }
                }
            }
            return true
        }

        /// Catches a command payload carrying an identifier minted from an allocator copy, such as
        /// a planner's scratch value, that the live apply never advanced past. The next edit would
        /// reissue that counter; this catches it where it lands, before a duplicate exists.
        /// Uses `identifiers(in:)`, so coverage widens automatically when that traversal expands.
        static func allocatorCovers(_ score: Score, _ ids: EIDAllocator) -> Bool {
            walk(score, ids: ids).covered
        }

        static func restoresIDs(_ before: Set<EID>, after: Set<EID>) -> Bool {
            before == after
        }

        enum Seam {
            case apply, undo, redo, bare
        }

        struct Counts: Sendable {
            var apply = 0
            var undo = 0
            var redo = 0
            var bare = 0
        }

        /// All access to mutable counter state is serialized, including reads from parallel tests.
        private final class CounterStorage: @unchecked Sendable {
            private let lock = SerialLock(label: "SheetMusicCore.EditingIdentityInvariants")
            private var value = Counts()

            func record(_ seam: Seam) {
                lock.withLock {
                    switch seam {
                    case .apply: value.apply += 1
                    case .undo: value.undo += 1
                    case .redo: value.redo += 1
                    case .bare: value.bare += 1
                    }
                }
            }

            func snapshot() -> Counts {
                lock.withLock { value }
            }
        }

        private static let storage = CounterStorage()

        static var counts: Counts {
            storage.snapshot()
        }

        /// Gate 5 covers every apply that reaches the score through `ScoreEditor` (apply / undo /
        /// redo) or the bare `apply(to:)` convenience — the whole production editing surface, and
        /// every test that drives a command either of those ways.
        ///
        /// It does NOT cover a direct call to the low-level `apply(to:ids:)`, which bypasses all
        /// four seams. Today every such call sits in a test that asserts identity explicitly, so the
        /// gap is covered by construction rather than left open — but a new direct call inherits the
        /// gap silently, and nothing recomputes that. `EditingIdentityInvariantTests` is where to add
        /// a guard if that stops being true.
        ///
        /// One test bypasses the seam **deliberately**:
        /// `MeasureColumnIdentityTests.aLaneRebuiltFromALiteralIsDetectableBeforeTheOutAssert`
        /// observes the state the out-assert traps on, so routing it through a covered entry point
        /// would crash instead of testing. Do not "close the coverage gap" by moving it.
        ///
        /// Deliberately no counts here: a tally in a doc comment is a claim nothing recomputes, and
        /// this file's own guard test is what measures the reach.
        ///
        /// Called beside the out-assert at each of the four seams; no checks or counters exist in release.
        ///
        /// One walk answers both identifier gates and yields the score's identifier set, which `ScoreEditor` keeps as
        /// the next seam's "before" set instead of walking the unchanged score again. That walk is most of a debug
        /// build's edit cost on a large score: measured 12-24 on a 6-staff, 127-bar score (9157 identifiers), the
        /// three walks and two sets this replaced took 27 ms an apply and 37 ms an undo.
        @discardableResult
        static func check(_ score: Score, ids: EIDAllocator, at seam: Seam) -> Set<EID> {
            let walk = walk(score, ids: ids)
            check(walk, of: score, at: seam)
            return walk.identifiers
        }

        /// The gate over a walk already taken: undo and redo take the walk first, so their restore assertion still
        /// runs before the gate, and the gate counts only seams whose restore held.
        static func check(_ walk: Walk, of score: Score, at seam: Seam) {
            assert(walk.unique, "duplicate structural element identifiers")
            assert(walk.covered, "an identifier was minted outside the live allocator")
            assert(hasValidTupletEndpoints(in: score), "tuplet endpoints must name ordered members of their voice")
            storage.record(seam)
        }
    }
#endif
