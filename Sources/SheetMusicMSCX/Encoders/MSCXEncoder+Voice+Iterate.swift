import SheetMusicCore
import SheetMusicFoundation
import SheetMusicXMLTools

extension Voice {
    /// Read-only bookkeeping shared across `iterate` calls. Bundled
    /// so the main encode function stays under the function-body-length
    /// limit after sys-element interleaving was added.
    struct IterationPlan {
        let startsByIndex: [Int: [TupletSpan]]
        let endCountByIndex: [Int: Int]
        let lastChordIndex: Int?
        let voiceBarLength: Fraction
        let effectiveDuration: Fraction
        let dropInitialZeroKeySig: Bool
        /// The element index the key `MSCXEncoderOptions.writesTransposingOpeningKey` adds is written before — the
        /// element count when it goes after them all — or `nil` when none is added. See
        /// `Voice.openingKeyInsertionIndex(in:writtenFifthsOffset:)`.
        let openingKeyIndex: Int?
        /// The element written with `<isHeader>1</isHeader>`, if any — see `Voice.headerClefIndex(in:)`.
        let headerClefIndex: Int?
        /// For each chord-bearing element index, the note list of the
        /// chord a forward tie there would land on — the next
        /// chord-bearing element in this voice, or the next measure's
        /// first one when this is the last. Feeds the `<notes>` half of
        /// the tie's `<location>`; see `TieEndpoint`. Absent where the
        /// partner is unknown (no following chord anywhere), in which
        /// case the delta stays `0`.
        let forwardTiePartnerNotes: [Int: ChordNotes]
        /// For each element index, the `<location>`s of its notes' ties into another voice, which take the place of
        /// the ones worked out from this voice's neighbours (`MSCXCrossVoiceTieEndpoints`).
        var crossVoiceTieEndpoints: [Int: [Int: MSCXCrossVoiceTieEndpoints.Ends]] = [:]
    }

    /// One iteration of the main encode loop: open any tuplets that
    /// start at this index, emit the voice element (unless it's a
    /// suppressed staff-head zero-keysig), then close any tuplets
    /// that end at this index. System-element interleaving is the
    /// caller's responsibility — it happens after `iterate` returns.
    func iterate(
        element: VoiceElement,
        index: Int,
        plan: IterationPlan,
        carryIn: VoiceTieCarry,
        state: inout EncodeState,
        options: MSCXEncoderOptions,
        staffGroup: String,
        voiceIndex: Int,
    ) throws {
        // Ahead of any tuplet opening here: a key signature is never inside one.
        if plan.openingKeyIndex == index {
            state.children.append(Self.encodeOpeningKey(options: options))
        }
        for opening in plan.startsByIndex[index] ?? [] {
            let activeWithOpening = state.stack + [opening]
            let base = tupletBaseDuration(
                opening: opening,
                activeTuplets: activeWithOpening,
            )
            state.children.append(opening.encode(eid: opening.eid, baseDuration: base, options: options))
            state.stack.append(opening)
        }
        if !(plan.dropInitialZeroKeySig && index == 0) {
            try emitElement(
                element: element,
                index: index,
                plan: plan,
                carryIn: carryIn,
                state: &state,
                options: options,
                staffGroup: staffGroup,
                voiceIndex: voiceIndex,
            )
        }
        for _ in 0 ..< (plan.endCountByIndex[index] ?? 0) {
            state.stack.removeLast()
            state.children.append(XMLTreeNode(name: "endTuplet"))
        }
    }

    /// The key `MSCXEncoderOptions.writesTransposingOpeningKey` adds: concert C, the key a stored staff opens in when
    /// no element says otherwise (`Staff.openingKey`), written with the part's written key beside it. It has no
    /// element behind it, so no `<eid>`.
    static func encodeOpeningKey(options: MSCXEncoderOptions) -> XMLTreeNode {
        KeySignature(concertKey: 0).encode(eid: .invalid, options: options)
    }

    /// Of a staff's first bar, voice 0: where `MSCXEncoderOptions.writesTransposingOpeningKey` puts the key — after the
    /// clefs the bar opens with, before the first other element — or `nil` when it adds none: the part is not
    /// transposing (its written C is concert C), or the bar's leading run, everything before the first element that
    /// moves the cursor, already declares a key, which is then the one the staff opens in. The element count when the
    /// voice holds only clefs. A tuplet that opens on one of those clefs moves it ahead of them: written there, the key
    /// would sit inside the tuplet (`tupletStarts` are the voice's `TupletSpan.startIndex`es).
    static func openingKeyInsertionIndex(
        in elements: [VoiceElement], writtenFifthsOffset: Int, tupletStarts: [Int] = [],
    ) -> Int? {
        guard Score.respelledKey(writtenFifthsOffset) != 0 else { return nil }
        var insertion: Int?
        leadingRun: for (index, element) in elements.enumerated() {
            switch element {
            case .keySignature:
                return nil
            case .chord, .measureRepeat, .locationShift:
                if insertion == nil { insertion = index }
                break leadingRun
            case .clef:
                continue
            default:
                if insertion == nil { insertion = index }
            }
        }
        let index = insertion ?? elements.count
        return tupletStarts.filter { $0 >= 0 && $0 < index }.min() ?? index
    }
}
