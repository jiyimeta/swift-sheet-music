import SheetMusicFoundation

/// Sets a stem direction — MuseScore's Properties ▸ Stem direction (`Auto | ↓ | ↑`), and the explicit value a Flip
/// writes — on what MuseScore sets it on (`Score::cmdFlip`, `editing/edit.cpp:2449`; `StemSettingsModel`):
///
/// - A chord in a beam group writes the BEAM, as `Beam::setDirection` does (`dom/beam.cpp:400-417`): the group
///   leader's `beamStemDirection` and every member's own `stemDirection` take the value, Auto (`nil`) included —
///   unless the beam already holds it, when nothing is written at all, members included. Grouping is `BeamGrouping`,
///   the rule the layout beams with. A `beamStemDirection` on a member other than the leader — a stray left when a
///   later edit merges two directed beams; a MuseScore file never has one — is part of the beam's direction, since
///   the layout reads the first member carrying one (`LayoutEngine.beamDirection`): the beam holds a value only when
///   the leader carries it and no other member carries one, and a write clears every stray.
/// - A chord of a two-note tremolo pair writes BOTH chords' own direction, as `TremoloTwoChord::setDirection` does
///   (`dom/tremolotwochord.cpp:193-210`), so a direction a file put on the second chord alone (MusicXML) goes when Auto
///   is written. The pair holds a value only when both chords carry it.
/// - Any other chord writes its own.
///
/// A rest is refused as `.wrongElementKind`, and a chord of a beam drawn across two staves as `.crossStaffBeam`: the
/// layout ignores a set direction there (`LayoutEngine.crossStaffBeamStems`), and `Beam::setDirection` skips such a
/// beam too (`m_cross`).
///
/// The inverse puts back each chord the write changed exactly as it was (`ReplaceVoiceElement`, identity kept), so
/// undoing a beam write restores every member's own value, not one value for all.
///
/// > Note: This command is sugar over `ReplaceVoiceElement`. It exists to give the operation a domain-meaningful
/// > name and to own the choice of target; callers can equally construct the primitive directly. See
/// > `docs/edit-commands.md`.
public struct SetStemDirection: EditCommand {
    public let location: VoiceElementID
    /// `nil` is Auto.
    public let direction: StemDirectionOverride?

    public init(at location: VoiceElementID, direction: StemDirectionOverride?) {
        self.location = location
        self.direction = direction
    }

    public var affectedLocation: VoiceElementID {
        location
    }

    @discardableResult
    public func apply(to score: inout Score, ids: inout EIDAllocator) throws -> any EditCommand {
        guard score[location] != nil else { throw Self.refused(.targetNotFound(location)) }
        guard let unit = Self.resolve(location, in: score) else {
            throw Self.refused(.wrongElementKind(at: location, expected: .chord))
        }
        if case .crossStaffBeam = unit { throw Self.refused(.crossStaffBeam(at: location)) }
        // `Beam::setDirection` / `TremoloTwoChord::setDirection`'s `if (direction() == d) return`: a unit that already
        // holds the value is not written at all — for a beam, its members' own values stay as they are.
        guard !Self.holds(direction, unit, in: score) else {
            return CompositeEditCommand(commands: [], location: location)
        }
        var restore: [any EditCommand] = []
        func write(_ id: VoiceElementID, _ change: (inout Chord) -> Void) {
            guard case var .chord(chord)? = score[id] else { return }
            let before = chord
            change(&chord)
            guard chord != before else { return }
            restore.append(ReplaceVoiceElement(at: id, with: .chord(before), identity: .same))
            score[id] = .chord(chord)
        }
        switch unit {
        case let .beam(members):
            for (position, member) in members.enumerated() {
                write(member) {
                    // The beam's direction lives on its leader; a stray on any other member is cleared.
                    $0.beamStemDirection = position == 0 ? direction : nil
                    $0.stemDirection = direction
                }
            }
        case let .tremoloPair(start, follower):
            for member in Self.pairChords(start: start, follower: follower, in: score) {
                write(member) { $0.stemDirection = direction }
            }
        case let .chord(id):
            write(id) { $0.stemDirection = direction }
        case .crossStaffBeam:
            break // refused above
        }
        return CompositeEditCommand(commands: restore, location: location)
    }

    // MARK: - Readers

    /// The chord whose write governs `location`: its beam group's leader, else its two-note tremolo pair's start
    /// chord, else the chord itself. `nil` for a rest, a chord with no notes, a missing slot, and a chord of a beam
    /// drawn across two staves — every place this command refuses.
    ///
    /// Two chords with the same unit are one write: a host acting on several chords (a range, a Flip of several
    /// notes) writes each unit once, as MuseScore's `flipOnce` does.
    public static func unit(of location: VoiceElementID, in score: Score) -> VoiceElementID? {
        resolve(location, in: score)?.target
    }

    /// The set direction that ranks first in layout for `location`'s unit, `nil` when nothing is set at that rank:
    /// for a beam, the first member carrying a `beamStemDirection` (`LayoutEngine.beamDirection` reads any member,
    /// since a regrouping can leave one on a non-leader); for a two-note tremolo pair, the start chord's own, else the
    /// follower's; for any other chord, its own. Where it is not `nil` it is the direction drawn, so a Flip can turn
    /// it without asking the page. `nil` too wherever `unit(of:in:)` is.
    public static func governing(at location: VoiceElementID, in score: Score) -> StemDirectionOverride? {
        switch resolve(location, in: score) {
        case let .beam(members)?:
            members.lazy.compactMap { chord(at: $0, in: score)?.beamStemDirection }.first
        case let .tremoloPair(start, follower)?:
            chord(at: start, in: score)?.stemDirection ?? follower.flatMap { chord(at: $0, in: score)?.stemDirection }
        case let .chord(id)?:
            chord(at: id, in: score)?.stemDirection
        case .crossStaffBeam?, nil:
            nil
        }
    }

    /// The direction the chord at `location` carries itself — what MuseScore's inspector shows
    /// (`Stem::getProperty(STEM_DIRECTION)` → `chord()->stemDirection()`, `dom/stem.cpp:153`), for an unbeamed chord,
    /// a beamed one and a pair member alike. `nil` for Auto, and for a rest or a missing slot.
    public static func current(at location: VoiceElementID, in score: Score) -> StemDirectionOverride? {
        guard let chord = Self.chord(at: location, in: score), !chord.notes.isEmpty else { return nil }
        return chord.stemDirection
    }

    /// Whether writing `direction` at `location` would change nothing, because its unit already holds it (`holds`).
    /// `false` wherever the command refuses, so the planner hands those to `apply`.
    static func restates(_ direction: StemDirectionOverride?, at location: VoiceElementID, in score: Score) -> Bool {
        guard let unit = resolve(location, in: score) else { return false }
        return holds(direction, unit, in: score)
    }

    /// Whether `unit` already holds `direction` — MuseScore's `direction() == d`, the test that makes a write do
    /// nothing at all: a beam whose leader carries it as `beamStemDirection` and whose other members carry none
    /// (whatever their own values), a pair whose chords both carry it as their own, a chord that carries it. One rule
    /// for `apply` and the planner alike.
    private static func holds(_ direction: StemDirectionOverride?, _ unit: Unit, in score: Score) -> Bool {
        switch unit {
        case let .beam(members):
            guard let leader = members.first, chord(at: leader, in: score)?.beamStemDirection == direction else {
                return false
            }
            return members.dropFirst().allSatisfy { chord(at: $0, in: score)?.beamStemDirection == nil }
        case let .tremoloPair(start, follower):
            return pairChords(start: start, follower: follower, in: score).allSatisfy {
                chord(at: $0, in: score)?.stemDirection == direction
            }
        case let .chord(id):
            return chord(at: id, in: score)?.stemDirection == direction
        case .crossStaffBeam:
            return false
        }
    }

    /// The chords of a two-note tremolo pair a write reaches: the start, and the follower when it is a chord with
    /// notes (`TremoloTwoChord`'s `m_chord1` and `m_chord2`; the layout's follower can be a rest a later edit left).
    private static func pairChords(
        start: VoiceElementID, follower: VoiceElementID?, in score: Score,
    ) -> [VoiceElementID] {
        guard let follower, let chord = Self.chord(at: follower, in: score), !chord.notes.isEmpty else {
            return [start]
        }
        return [start, follower]
    }

    // MARK: - Resolution

    /// What a write at a chord lands on.
    private enum Unit {
        /// A beam group's chords, leader first.
        case beam([VoiceElementID])
        /// A two-note tremolo pair; `follower` is the chord element after the start, when there is one.
        case tremoloPair(start: VoiceElementID, follower: VoiceElementID?)
        /// A chord in neither.
        case chord(VoiceElementID)
        /// A chord of a beam whose members are drawn on different staves.
        case crossStaffBeam

        /// The chord that names the unit, `unit(of:in:)`'s answer — a beam's leader, whose `beamStemDirection` is the
        /// beam's; a pair's start; `nil` for a beam across staves, which takes no write.
        var target: VoiceElementID? {
            switch self {
            case let .beam(members): members.first
            case let .tremoloPair(start, _): start
            case let .chord(id): id
            case .crossStaffBeam: nil
            }
        }
    }

    /// The unit of the chord at `location`; `nil` when there is no chord with notes there.
    private static func resolve(_ location: VoiceElementID, in score: Score) -> Unit? {
        guard let chord = Self.chord(at: location, in: score), !chord.notes.isEmpty,
              let elements = score[voice: VoiceRef(location)]?.elements.values
        else { return nil }
        if let members = BeamGrouping.members(ofGroupContaining: location, in: score) {
            // The layout's own test for a beam across staves: its members' effective moves differ.
            let moves = Set(members.map { member in
                Self.chord(at: member, in: score).map { score.effectiveStaffMove(of: $0, at: location.staff) } ?? 0
            })
            return moves.count > 1 ? .crossStaffBeam : .beam(members)
        }
        if let pair = tremoloPair(at: location.elementIndex, in: elements) {
            return .tremoloPair(
                start: location.withElementIndex(pair.start), follower: pair.follower.map(location.withElementIndex),
            )
        }
        return .chord(location)
    }

    /// The two-note tremolo pair the element at `index` belongs to, paired as the layout pairs it
    /// (`LayoutEngine.stemOverride(ofChordAt:in:)`): a chord carrying a `.between` tremolo starts one, followed by
    /// the next chord element; a chord whose nearest chord element before it carries one follows it.
    private static func tremoloPair(at index: Int, in elements: [VoiceElement]) -> (start: Int, follower: Int?)? {
        let isChord: (VoiceElement) -> Bool = { if case .chord = $0 { true } else { false } }
        if case let .chord(chord) = elements[index], chord.tremolo?.span == .between {
            return (index, elements[(index + 1)...].firstIndex(where: isChord))
        }
        if let previous = elements[..<index].lastIndex(where: isChord),
           case let .chord(start) = elements[previous], start.tremolo?.span == .between
        {
            return (previous, index)
        }
        return nil
    }

    private static func chord(at location: VoiceElementID, in score: Score) -> Chord? {
        guard case let .chord(chord)? = score[location] else { return nil }
        return chord
    }
}
