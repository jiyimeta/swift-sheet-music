import SheetMusicFoundation

extension FNV1a {
    /// Hidden visibility, explicit color and placement are occupants; default properties feed nothing.
    mutating func combineOccupied(
        _ properties: ElementProperties, visibleTag: Int, colorTag: Int, placementTag: Int,
    ) {
        if !properties.visible { combine(visibleTag) }
        combineOccupied(properties, colorTag: colorTag, placementTag: placementTag)
    }

    /// Harmony already feeds visibility unconditionally; preserve that byte and append only occupants.
    mutating func combineOccupied(_ properties: ElementProperties, colorTag: Int, placementTag: Int) {
        if let color = properties.color {
            combine(colorTag)
            combine(color.red)
            combine(color.green)
            combine(color.blue)
            combine(color.alpha)
        }
        combineOccupied(properties.placement, tag: placementTag)
    }

    /// No presence byte for nil: existing default-score fingerprints must not move.
    /// Spanners retain their older unconditional placement path and never call this helper.
    mutating func combineOccupied(_ placement: Placement?, tag: Int) {
        guard let placement else { return }
        combine(tag)
        combine(placement.rawValue)
    }

    /// A stem direction a file set (`Chord.stemDirection`, `.beamStemDirection`), BY OCCUPANTS: an automatic one
    /// feeds no bytes, so every score without one keeps its committed replay fingerprint.
    mutating func combineOccupied(_ direction: StemDirectionOverride?, tag: Int) {
        guard let direction else { return }
        combine(tag)
        combine(direction.rawValue)
    }

    /// Chord-anchored spanner begins (`Chord.spanners` — slurs, in practice), BY OCCUPANTS: an empty array feeds
    /// nothing, so every chord in a score without slurs hashes exactly as it did before this walk existed, which
    /// is what keeps the committed replay goldens byte-identical (`ScoreFingerprintTests
    /// .defaultsHashUnchanged`). A count byte would have been the obvious spelling and would have moved them all.
    ///
    /// Closes the blind spot `ScoreFingerprint.swift` names and spec §2.5's group-1 amendment assigns to group 6:
    /// without it a `SetSlur` / `RemoveSpanner` pair is invisible to every golden.
    mutating func combineOccupied(_ spanners: [Spanner], tag: Int) {
        guard !spanners.isEmpty else { return }
        combine(tag)
        combine(spanners.count)
        for spanner in spanners {
            combine(spanner)
        }
    }

    /// A slur ending on a grace chord (`Spanner.nextGraceIndex`), BY OCCUPANTS: a spanner ending on a chord feeds
    /// nothing, so it hashes as it always did.
    mutating func combineOccupied(endGraceIndex: Int?) {
        guard let endGraceIndex else { return }
        combine(124)
        combine(endGraceIndex)
    }

    /// A vibrato's user-set playback values, BY OCCUPANTS: `.unset` (every value nil, plays) feeds nothing, so each
    /// committed fingerprint stays put. A line takes tags 125 width, 126 speed, 127 silent; a one-note mark 128, 129,
    /// 130. The values are normalized before they are stored, so "set to the default" is already `nil` here.
    mutating func combineOccupied(_ playback: VibratoPlayback, widthTag: Int, speedTag: Int, silentTag: Int) {
        if let width = playback.widthCents {
            combine(widthTag)
            combine(width)
        }
        if let speed = playback.cyclesPerQuarter {
            combine(speedTag)
            combine(speed)
        }
        if !playback.plays { combine(silentTag) }
    }

    /// A vibrato line's type, then its playback values by occupants (kept here so the Parity file stays in budget).
    mutating func combine(vibrato: Spanner.VibratoPayload?) {
        combine(vibrato?.type.rawValue)
        if let playback = vibrato?.playback {
            combineOccupied(playback, widthTag: 125, speedTag: 126, silentTag: 127)
        }
    }

    /// A chord line's user-set depth (tag 131) and length (132), BY OCCUPANTS. Its on/off switch is
    /// `ChordLine.plays`, which the chord-line walk already hashes.
    mutating func combineOccupied(_ playback: ChordLinePlayback) {
        if let depth = playback.depthSemitones {
            combine(131)
            combine(depth)
        }
        if let length = playback.lengthFraction {
            combine(132)
            combine(length)
        }
    }

    /// Chord ornaments (`Chord.ornaments`), BY OCCUPANTS for the same reason
    /// `combineOccupied(_ spanners:tag:)` is: a chord that carries none must
    /// feed no bytes, or every committed replay golden moves.
    mutating func combineOccupied(_ ornaments: [ChordOrnament], tag: Int) {
        guard !ornaments.isEmpty else { return }
        combine(tag)
        combine(ornaments.count)
        for ornament in ornaments {
            combine(ornament)
        }
    }

    /// Note fingerings, BY OCCUPANTS — same rule, same reason, as
    /// `combineOccupied(_ ornaments:tag:)`.
    mutating func combineOccupied(_ fingerings: [Fingering], tag: Int) {
        guard !fingerings.isEmpty else { return }
        combine(tag)
        combine(fingerings.count)
        for fingering in fingerings {
            combine(fingering)
        }
    }

    /// Note-attached engraving symbols, BY OCCUPANTS: an empty array feeds no
    /// bytes, so scores without them retain their committed replay fingerprint.
    mutating func combineOccupied(_ symbols: [EngravingSymbol], tag: Int) {
        guard !symbols.isEmpty else { return }
        combine(tag)
        combine(symbols.count)
        for symbol in symbols {
            combine(symbol)
        }
    }

    /// A chord bracket, BY OCCUPANTS: an absent bracket feeds no bytes, so
    /// every score without one keeps its committed replay fingerprint.
    mutating func combineOccupied(_ bracket: ChordBracket?, tag: Int) {
        guard let bracket else { return }
        combine(tag)
        combinePresence(bracket.hookLength)
        combine(bracket.hookPosition?.rawValue)
        combineTristate(bracket.isRightSide)
        combineOccupied(bracket.elementProperties, visibleTag: 44, colorTag: 45, placementTag: 73)
    }

    /// Figured-bass items, BY OCCUPANTS: an empty item representation feeds
    /// nothing, keeping it distinct from the raw-text payload by the parent
    /// fingerprint fields without introducing an empty-list marker.
    mutating func combineOccupied(_ items: [FiguredBassItem], tag: Int) {
        guard !items.isEmpty else { return }
        combine(tag)
        combine(items.count)
        for item in items {
            combine(item)
        }
    }

    /// A time signature's symbol (`TimeSignature.symbol`), BY OCCUPANTS for the same reason
    /// `combineOccupied(_ spanners:tag:)` is: `.numeric` feeds no bytes, so every score whose signatures are
    /// drawn as numbers — which is every committed golden — hashes exactly as it did before the symbol
    /// existed.
    ///
    /// It has to be here at all because `.setTimeSignature` writes the symbol: without it, a mirror that
    /// applied the meter but not the C would agree with one that applied both.
    mutating func combineOccupied(_ symbol: TimeSignatureSymbol, tag: Int) {
        guard symbol != .numeric else { return }
        combine(tag)
        combine(symbol.rawValue)
    }
}
