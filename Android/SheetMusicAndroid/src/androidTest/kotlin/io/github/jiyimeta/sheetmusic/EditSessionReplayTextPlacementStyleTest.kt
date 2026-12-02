package io.github.jiyimeta.sheetmusic

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Replays `ReplayChain.textPlacementStyle`: six steps covering `EditIntent` case 99, `setTextPlacementStyle`, through
 * JNI. Like [EditSessionReplayOrnamentsTest], this relays Swift-recorded opaque bytes into a separately linked engine
 * and compares every fingerprint with the host goldens. Kotlin does not construct the intents here.
 *
 * The script writes a score-wide text position, hides a chord, clears the position (undone), writes another role's
 * position below the staff, and clears that one too, the chord staying hidden. `Score.stableFingerprint` walks the
 * Style's text positions (since 4.48.0), so every style write and the chord's visibility move the fingerprints: a
 * separately linked engine that missed or misread a style write disagrees here.
 *
 * Assets are recorded by `EditReplayGoldenTests` under `editReplay-textPlacementStyle/`: `fixture.mscx`, `goldens.txt`,
 * and five `step-N.bin` files. Zero-based index 3 has no binary because it is an undo.
 */
@RunWith(AndroidJUnit4::class)
class EditSessionReplayTextPlacementStyleTest {
    companion object {
        /** Must track `EditReplayScript.textPlacementStyle(staff:).count` on the host exactly. */
        private const val EXPECTED_STEP_COUNT = 6

        private const val ASSET_DIR = "editReplay-textPlacementStyle"
    }

    @Test
    fun replayMatchesHostGoldens() {
        val context = InstrumentationRegistry.getInstrumentation().context
        val assetNames = context.assets.list(ASSET_DIR)!!.toSet()

        val goldensText = context.assets.open("$ASSET_DIR/goldens.txt").bufferedReader().use { it.readText() }
        val expected = goldensText.trim().split("\n").map { it.trim().toLong() }
        // Keep the expected count independent of the recording so a truncated golden fails explicitly.
        assertEquals(
            "goldens.txt should hold one fingerprint per step plus the initial one",
            EXPECTED_STEP_COUNT + 1,
            expected.size,
        )
        val stepCount = EXPECTED_STEP_COUNT

        val bytes = context.assets.open("$ASSET_DIR/fixture.mscx").use { it.readBytes() }
        val handle = SheetMusicJNI.nativeLoadScore(bytes)
        assertTrue("score failed to parse", handle != 0L)
        try {
            assertTrue(SheetMusicJNI.nativeBeginEditSession(handle))
            val actual = mutableListOf(SheetMusicJNI.nativeScoreFingerprint(handle))
            for (i in 0 until stepCount) {
                // No step-i.bin asset means step i was an undo on the host.
                val fileName = "step-$i.bin"
                if (assetNames.contains(fileName)) {
                    val intentBytes = context.assets.open("$ASSET_DIR/$fileName").use { it.readBytes() }
                    assertTrue(
                        "nativeApplyEditIntent refused step $i",
                        SheetMusicJNI.nativeApplyEditIntent(handle, intentBytes),
                    )
                } else {
                    assertTrue(
                        "nativeEditUndo failed at step $i (no $fileName asset)",
                        SheetMusicJNI.nativeEditUndo(handle),
                    )
                }
                actual.add(SheetMusicJNI.nativeScoreFingerprint(handle))
            }
            assertEquals(expected, actual)
        } finally {
            SheetMusicJNI.nativeEndEditSession(handle)
            SheetMusicJNI.nativeReleaseScore(handle)
        }
    }
}
