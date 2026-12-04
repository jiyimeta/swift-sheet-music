import Foundation
@testable import SheetMusicCore
@testable import SheetMusicMSCX
import Testing

extension TransposingInstrumentRoundTripTests {
    /// A one-part document whose instrument holds the given raw `<transposeDiatonic>` / `<transposeChromatic>` text.
    private static func document(diatonic: String, chromatic: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <museScore version="3.02">
          <programVersion>3.6.2</programVersion>
          <Score>
            <Division>480</Division>
            <Part>
              <Staff id="1"/>
              <Instrument id="clarinet">
                <transposeDiatonic>\(diatonic)</transposeDiatonic>
                <transposeChromatic>\(chromatic)</transposeChromatic>
                <Channel/>
              </Instrument>
            </Part>
            <Staff id="1">
              <Measure><voice>
                <Chord><durationType>quarter</durationType><Note><pitch>60</pitch><tpc>14</tpc></Note></Chord>
              </voice></Measure>
            </Staff>
          </Score>
        </museScore>
        """
    }

    @Test(
        "a pair read from a file is kept in range, else it reads as no transposition",
        arguments: [
            (diatonic: "-2", chromatic: "-2", expected: (-2, -2)),
            (diatonic: "-1", chromatic: "-2", expected: (-1, -2)),
            (diatonic: "2147483647", chromatic: "0", expected: (0, 0)),
            (diatonic: "-1", chromatic: "49", expected: (0, 0)),
            (diatonic: "30", chromatic: "-2", expected: (0, 0)),
            (diatonic: "99999999999999999999", chromatic: "-2", expected: (0, 0)),
            (diatonic: "-1", chromatic: "abc", expected: (0, 0)),
        ],
    )
    func fileTranspositionIsBounded(diatonic: String, chromatic: String, expected: (Int, Int)) throws {
        let data = Data(Self.document(diatonic: diatonic, chromatic: chromatic).utf8)
        let instrument = try MSCXParser.parse(data).parts[0].instrument
        #expect(instrument.transposeDiatonic == expected.0)
        #expect(instrument.transposeChromatic == expected.1)
    }
}
