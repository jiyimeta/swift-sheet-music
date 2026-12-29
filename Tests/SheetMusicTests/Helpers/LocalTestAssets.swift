import Foundation

/// Test inputs that cannot be committed (copyrighted scores, a large SoundFont). Each is named by an environment
/// variable holding an absolute path; the tests that need one are skipped when it is unset or names nothing.
///
/// - `SSM_TEST_SF2`: a General MIDI SoundFont. The tests are tuned on GeneralUser GS.
/// - `SM_TEST_SCORE`: an `.mscz` with a dense texture, enough simultaneous notes to stress a synth's voice pool.
/// - `SM_TEST_PDF`: a PDF exported by MuseScore with the Leland font embedded and Japanese lyrics.
/// - `SM_TEST_PDF_DIR`: a directory of score PDFs of any origin.
enum LocalTestAssets {
    static let soundfontPath = existingPath("SSM_TEST_SF2")
    static let scorePath = existingPath("SM_TEST_SCORE")
    static let pdfPath = existingPath("SM_TEST_PDF")
    static let pdfDirectoryPath = existingPath("SM_TEST_PDF_DIR")

    private static func existingPath(_ variable: String) -> String? {
        guard let path = ProcessInfo.processInfo.environment[variable],
              FileManager.default.fileExists(atPath: path)
        else { return nil }
        return path
    }
}
