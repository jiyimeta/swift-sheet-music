package io.github.jiyimeta.sheetmusic.audio.model

/** Mirrors SheetMusicCore.ScoreElementID. */
sealed class ScoreElementID {
    data class Dynamic(val arg0: VoiceElementID) : ScoreElementID()
    data class Fermata(val arg0: VoiceElementID) : ScoreElementID()
    data class Breath(val arg0: VoiceElementID) : ScoreElementID()
    data class Tempo(val arg0: VoiceElementID) : ScoreElementID()
    data class Spanner(val anchor: VoiceElementID, val kind: String) : ScoreElementID()
    data class KeySignature(val measureIndex: Int, val staff: StaffAddress) : ScoreElementID()
    data class TimeSignature(val measureIndex: Int, val staff: StaffAddress) : ScoreElementID()
    data class BarLine(val measureIndex: Int, val role: BarLineRole) : ScoreElementID()
    data class Articulation(val anchor: VoiceElementID, val kind: ScoreArticulationKind) : ScoreElementID()
    data class Tie(val start: NoteID, val end: NoteID) : ScoreElementID()
    data class Slur(val arg0: SlurID) : ScoreElementID()
    data class Jump(val staff: StaffAddress, val measureIndex: Int, val index: Int) : ScoreElementID()
    data class Marker(val staff: StaffAddress, val measureIndex: Int, val index: Int) : ScoreElementID()
    data class Glissando(val start: NoteID) : ScoreElementID()
    data class Swing(val anchor: VoiceElementID) : ScoreElementID()
    data class PartName(val partIndex: Int, val form: PartNameForm) : ScoreElementID()
    data class Arpeggio(val anchor: VoiceElementID) : ScoreElementID()
    /** [side] is the wire's `u8`: 1 entry (plop, scoop), 2 exit (fall, doit). */
    data class ChordLine(val anchor: VoiceElementID, val side: UByte) : ScoreElementID()
    data class Tremolo(val anchor: VoiceElementID) : ScoreElementID()
}
