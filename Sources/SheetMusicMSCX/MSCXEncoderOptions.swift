import SheetMusicCore
import SheetMusicFoundation

/// Knobs for `MSCXEncoder.encode(_:options:)`.
///
/// `targetVersion` selects which MuseScore wire-form variant the
/// encoder produces. Defaults to `.v4` so existing call sites that
/// use the zero-arg `encode(_:)` overload retain MS4 output.
///
/// `.v2` is a detection-only marker on `MSCXVersion` (the decoder
/// uses it to report MuseScore 2 provenance via `ScoreSource`); the
/// encoder has no MS2 writer, so passing `.v2` here is normalized to
/// `.v3` at construction time. That keeps the per-element encoder
/// switches a tight `.v3` / `.v4` pair and prevents `.v2` from ever
/// reaching them.
public struct MSCXEncoderOptions: Sendable {
    public var targetVersion: MSCXVersion {
        didSet {
            if targetVersion == .v2 {
                targetVersion = .v3
            }
        }
    }

    /// Whether to write source XML that the model does not represent.
    ///
    /// Preserved markup provides source fidelity, not a semantic
    /// guarantee: editing a score can leave an unmodeled subtree such
    /// as `<Excerpt>` stale. Keeping it is normally safer than deleting
    /// it, but a host preparing an edited score for distribution can
    /// set this to `false` to omit all preserved markup.
    public var emitPreservedMarkup = true

    /// Whether a transposing staff whose first bar declares no key signature gets one written at its head: concert
    /// C, with its written key beside it (`<actualKey>`, or v3's `<accidental>`). MuseScore draws a staff with no
    /// `<KeySig>` in its written C, so without it a B♭ clarinet in concert C opens with no signature and an accidental
    /// on every F♯ rather than in D major. Off by default: it is for a file leaving the host for MuseScore (an export
    /// or a share), not for one the host saves and reads back itself. Read back, the added key becomes an element
    /// of the bar, and every element after it moves one place along — a host that names elements by their position,
    /// and syncs edits by those names between copies that read the file at different versions, would have them miss.
    ///
    /// The key it writes is concert C because that is the key a stored score's staff opens in when no element says
    /// otherwise (`Staff.openingKey`).
    public var writesTransposingOpeningKey = false

    /// Line-of-fifths shift from the concert notation to the written one for the part currently
    /// being encoded — `Instrument.writtenFifthsOffset`. `0` for a non-transposing part, which is
    /// what every element encoder outside the per-part measure loop sees; the Score encoder makes a
    /// per-part copy of the options before emitting that part's staff bodies.
    ///
    /// mscx stores the *concert* pitch/key in `<pitch>` / `<tpc>` / `<concertKey>` and the
    /// *written* one alongside it (`<tpc2>`, and `<actualKey>` / `<accidental>` on a `<KeySig>`),
    /// so the note and key-signature encoders need this to fill the written half in.
    ///
    /// `package`, not `public`: the Score encoder overwrites it once per part, so any value an
    /// external caller set would be discarded before it reached an element encoder.
    package var writtenFifthsOffset = 0

    /// The line-of-fifths shift from a note's concert tpc to its written `<tpc2>` in the measure being encoded.
    ///
    /// Equals `writtenFifthsOffset` wherever the written key is not respelled. Where it is (`Score.respelledKey`
    /// folds the written key back into −7…+7), the file's `<KeySig>` carries the respelled key and the notes follow
    /// it, as `Score.writtenPitchView()` draws them, so the shift is the respelled key minus the concert key and
    /// differs from the instrument's offset by a multiple of 12. The Score encoder sets it per measure of each staff
    /// (`MSCXEncoder+Score.swift`); `0` outside a Score encode, where `writtenFifthsOffset` is `0` too.
    package var writtenNoteFifthsShift = 0

    /// The score's `<Division>` — ticks per quarter note — for the element encoders that turn a tick count of the
    /// model into the fraction of a whole note MuseScore 4 writes (a lyric's melisma, `<ticks_f>`). MuseScore's own
    /// 480 outside a Score encode. `package` for the same reason as `writtenFifthsOffset`: the Score encoder
    /// overwrites it with the score's own.
    package var division = 480

    /// The score's `ScoreStyle.hideEmptyStaves`, for the 3.02 output's staff hide modes, which MuseScore resolves
    /// against it on reading (`HideWhenEmptyDecoding.legacyModes(of:globalHideEmptyStaves:)`). `package` for the same
    /// reason as `division`: the Score encoder overwrites it with the score's own.
    package var hideEmptyStaves = false

    public init(targetVersion: MSCXVersion = .v4) {
        self.targetVersion = targetVersion == .v2 ? .v3 : targetVersion
    }
}
