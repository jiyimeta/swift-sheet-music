import SheetMusicCore

@available(macOS 15.0, *)
extension LayoutDocument {
    /// The stem each requested chord is drawn with, found by reading the document as laid out — no relayout.
    ///
    /// A chord is matched by the address its first note carries (staff, measure, voice, element), so a cross-staff
    /// chord is found in the buffer of the staff it is drawn on, as `LayoutEngine.layOutCrossStaffBeams` finds it.
    /// A hidden chord drawn grey (`ScoreViewOptions.showsInvisibleElements`) is found among the measure's invisible
    /// elements, where the layout parks it (`LayoutMeasure.drawnElements`). A chord that is not laid out, and a rest,
    /// are absent from the result; so is a grace chord, which no `VoiceElementID` addresses. Addresses are this
    /// document's own: a host that hides staves re-stamps them before asking.
    public func drawnStemDirections(of chords: Set<VoiceElementID>) -> [VoiceElementID: StemDirection] {
        guard !chords.isEmpty else { return [:] }
        var drawn: [VoiceElementID: StemDirection] = [:]
        for system in systems {
            for measure in system.measures {
                for element in measure.drawnElements {
                    guard case let .chord(notes, _, stem, _, _, _, _, _, _, _, _) = element,
                          let id = notes.first?.noteID
                    else { continue }
                    let address = VoiceElementID(
                        staff: id.staff, measureIndex: id.measureIndex,
                        voiceIndex: id.voiceIndex, elementIndex: id.elementIndex,
                    )
                    if chords.contains(address) { drawn[address] = stem }
                }
            }
        }
        return drawn
    }
}
