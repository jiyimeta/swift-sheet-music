#if os(macOS)
    import AppKit
    import SheetMusic
    import SheetMusicAudio
    import SwiftUI

    /// macOS sidebar: file picker, playback transport, mixer, layout
    /// mode picker, paged-mode page nav, zoom reset, and a status panel
    /// for the loaded score / last error. Lives outside `ContentViewMac`
    /// so the host body is just a `NavigationSplitView` skeleton.
    @available(macOS 15.0, *)
    struct ContentSidebar: View {
        let playbackEngine: PlaybackEngine
        let sourceName: String
        let score: Score?
        let errorMessage: String?
        @Binding var layoutMode: MacLayoutMode
        /// Whether an original PDF has been imported (enables the
        /// `.originalPDF` mode tag).
        let originalPDFAvailable: Bool
        @Binding var pageIndex: Int
        let totalPages: Int
        @Binding var magnification: CGFloat
        @Binding var isMarqueeMode: Bool
        @Binding var collapseMultiMeasureRests: Bool
        /// Prepends a metronome pre-roll before playback starts. Verification
        /// toggle for `PlaybackEngine.play(from:in:countIn:)`.
        @Binding var isCountInEnabled: Bool
        /// Whether the metronome sounds during the count-in AND the body of
        /// playback. Defaults to `false` in `ContentViewMac` so the count-in
        /// can be verified in isolation, with the body metronome off.
        @Binding var isMetronomeEnabled: Bool
        /// Playback speed multiplier wired to `PlaybackEngine.setRate(_:)`.
        /// `1.0` is the score's native tempo; the slider spans `0.5…2.0×`.
        @Binding var playbackRate: Double
        @Binding var showsInvisibleElements: Bool
        @Binding var lyricsScale: Double
        @Binding var useFixedLayoutWidth: Bool
        @Binding var honorAuthoredHiding: Bool
        @Binding var transposeSemitones: Int
        let soundfontChoices: [SoundfontChoice]
        @Binding var selectedSoundfontID: String

        let onLoadBundled: () -> Void
        let onLoadHarmonyBasic: () -> Void
        let onLoadLyricsBasic: () -> Void
        let onLoadEditingDemo: () -> Void
        let onOpenFile: () -> Void
        let onImportPDF: () -> Void
        let onTogglePlayback: () -> Void
        let isRepeating: Bool
        let onToggleRepeat: () -> Void
        let onExportPDF: () -> Void
        let onExportMSCX: () -> Void
        let onExportMSCXv3: () -> Void
        let onExportMSCZv3: () -> Void
        let onExportMIDI: () -> Void
        let onExportAudio: () -> Void
        /// Shows the audio-track inspector (recordings, grid alignment, export with tracks).
        @Binding var showsAudioTracks: Bool
        /// Read by `LyricInputSession.rests` under the same key.
        @AppStorage(LyricInputSession.stopsOnEveryRestKey)
        private var lyricEntryStopsOnEveryRest = false

        var body: some View {
            List {
                Section("Bundled") {
                    Button("Load editing-demo.mscx", action: onLoadEditingDemo)
                    Button("Load test.mscx", action: onLoadBundled)
                    Button(
                        "Load harmony-basic.mscx",
                        action: onLoadHarmonyBasic,
                    )
                    Button(
                        "Load lyrics-basic.mscx",
                        action: onLoadLyricsBasic,
                    )
                }
                Section("Open") {
                    Button("Open File…", action: onOpenFile)
                    Button("Import Music PDF…", action: onImportPDF)
                    Text(sourceName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Section("Playback") {
                    HStack {
                        Button(action: onTogglePlayback) {
                            Image(
                                systemName: playbackEngine.state == .playing
                                    ? "pause.fill" : "play.fill",
                            )
                        }
                        .disabled(score == nil)

                        Button {
                            playbackEngine.stop()
                        } label: {
                            Image(systemName: "stop.fill")
                        }
                        .disabled(playbackEngine.state == .stopped)

                        Button(action: onToggleRepeat) {
                            Image(systemName: "repeat")
                                .foregroundStyle(
                                    isRepeating ? Color.accentColor : .primary,
                                )
                        }
                        .disabled(score == nil)
                        .help("Repeat the whole score (loop to start at the end).")

                        Spacer()

                        Text(playbackStateLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Text("Space = play / pause")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Toggle(isOn: $isCountInEnabled) {
                        Label("Count-in", systemImage: "timer")
                    }
                    Toggle(isOn: $isMetronomeEnabled) {
                        Label("Metronome", systemImage: "metronome")
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Label("Speed", systemImage: "speedometer")
                            Spacer()
                            Text(String(format: "%.2f×", playbackRate))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Button("1×") { playbackRate = 1.0 }
                                .buttonStyle(.borderless)
                                .font(.caption2)
                                .disabled(abs(playbackRate - 1.0) < 0.001)
                        }
                        Slider(value: $playbackRate, in: 0.5 ... 2.0, step: 0.05)
                    }
                    .disabled(score == nil)
                }
                Section("Audio tracks") {
                    Toggle(isOn: $showsAudioTracks) {
                        Label("Audio tracks", systemImage: "waveform")
                    }
                    .accessibilityLabel("Audio tracks panel")
                }
                if soundfontChoices.count > 1 {
                    Section("SoundFont") {
                        Picker("SoundFont", selection: $selectedSoundfontID) {
                            ForEach(soundfontChoices) { choice in
                                Text(choice.displayName).tag(choice.id)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                }
                Section("Export") {
                    Button("Save as PDF…", action: onExportPDF)
                        .disabled(score == nil)
                    Button("Save as MSCX (MS4)…", action: onExportMSCX)
                        .disabled(score == nil)
                    Button("Save as MSCX (MS3)…", action: onExportMSCXv3)
                        .disabled(score == nil)
                    Button("Save as MSCZ (MS3)…", action: onExportMSCZv3)
                        .disabled(score == nil)
                    Button("Save as MIDI…", action: onExportMIDI)
                        .disabled(score == nil)
                    Button("Export Audio…", action: onExportAudio)
                        .disabled(score == nil)
                }
                if !playbackEngine.mixerChannels.isEmpty {
                    Section("Mixer") {
                        MixerView(engine: playbackEngine)
                    }
                }
                Section("Layout") {
                    Picker("Mode", selection: $layoutMode) {
                        Label("Horizontal", systemImage: "arrow.left.and.right")
                            .tag(MacLayoutMode.horizontal)
                        Label("Vertical", systemImage: "arrow.up.and.down")
                            .tag(MacLayoutMode.vertical)
                        Label("Page", systemImage: "book.pages")
                            .tag(MacLayoutMode.paged)
                        Label("PDF", systemImage: "doc.text")
                            .tag(MacLayoutMode.pdf)
                        if originalPDFAvailable {
                            Label("Original PDF", systemImage: "doc.richtext")
                                .tag(MacLayoutMode.originalPDF)
                        }
                    }
                    .pickerStyle(.inline)
                }
                Section("Selection") {
                    Toggle(isOn: $isMarqueeMode) {
                        Label("Marquee Drag", systemImage: "rectangle.dashed")
                    }
                    .disabled(
                        score == nil
                            || (
                                layoutMode != .vertical
                                    && layoutMode != .horizontal
                            ),
                    )
                }
                Section("Lyric Entry") {
                    Toggle(isOn: $lyricEntryStopsOnEveryRest) {
                        Label("Stop on every rest", systemImage: "text.cursor")
                    }
                    Text(
                        """
                        Space, hyphen, underscore, → and ⇧Space stop on \
                        rests without a syllable too \
                        (`LyricInputPlanner.RestStops.every`).
                        """,
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                Section("Display") {
                    Toggle(isOn: $collapseMultiMeasureRests) {
                        Label(
                            "Collapse rest measures",
                            systemImage: "rectangle.compress.vertical",
                        )
                    }
                    .disabled(score == nil)
                    Text(
                        "Folds runs of ≥2 consecutive whole rests into a single H-bar with a count.",
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    Toggle(isOn: $showsInvisibleElements) {
                        Label(
                            "Show invisible elements",
                            systemImage: "eye.trianglebadge.exclamationmark",
                        )
                    }
                    .disabled(score == nil)
                    Text(
                        """
                        Draws elements with `visible == false` at 50 % \
                        opacity (MuseScore #808080 on white). \
                        Off = print behaviour (hidden entirely).
                        """,
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Lyrics size: \(Int((lyricsScale * 100).rounded())) %")
                        Slider(value: $lyricsScale, in: 1 ... 2, step: 0.05)
                    }
                    .disabled(score == nil)
                    Text("Engraves lyrics larger and lays the score out again (`ScoreViewOptions.lyricsScale`).")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Toggle(isOn: $honorAuthoredHiding) {
                        Label(
                            "Honor authored <show>",
                            systemImage: "eye.slash",
                        )
                    }
                    .disabled(score == nil)
                    Text(
                        """
                        Hides parts the file marked `<Part><show>0</show>` \
                        (MuseScore's "hide instrument in score"). \
                        Off = draw every staff. This mirrors how a host \
                        filters authored-hidden staves.
                        """,
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    Toggle(isOn: $useFixedLayoutWidth) {
                        Label(
                            "Fixed width (page)",
                            systemImage: "arrow.left.and.right.square",
                        )
                    }
                    .disabled(score == nil || layoutMode != .vertical)
                    Text(
                        """
                        Wraps vertical mode to the score's page content \
                        width instead of the window width, so resizing the \
                        window scrolls the engraving instead of re-flowing \
                        it (`ScoreViewOptions.fixedLayoutWidth`).
                        """,
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    Stepper(
                        "Transpose: \(transposeSemitones > 0 ? "+" : "")\(transposeSemitones)",
                        value: $transposeSemitones,
                        in: -7 ... 7,
                    )
                    .disabled(score == nil)
                }
                if layoutMode == .paged {
                    Section("Page") {
                        Text("\(min(pageIndex, totalPages - 1) + 1) / \(totalPages)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        HStack {
                            Button("Prev") {
                                if pageIndex > 0 { pageIndex -= 1 }
                            }
                            .disabled(pageIndex <= 0)
                            Button("Next") {
                                if pageIndex < totalPages - 1 {
                                    pageIndex += 1
                                }
                            }
                            .disabled(pageIndex >= totalPages - 1)
                        }
                    }
                }
                Section("Zoom") {
                    Text("\(Int(magnification * 100))%")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Reset (100%)") {
                        magnification = 1.0
                    }
                    .disabled(abs(magnification - 1.0) < 0.001)
                }
                Section("State") {
                    Text(sourceName)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if let message = errorMessage {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(message)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .textSelection(.enabled)
                            Button {
                                let pb = NSPasteboard.general
                                pb.clearContents()
                                pb.setString(message, forType: .string)
                            } label: {
                                Label("Copy", systemImage: "doc.on.doc")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240)
        }

        private var playbackStateLabel: String {
            switch playbackEngine.state {
            case .stopped: "stopped"
            case .playing: "playing"
            case .paused: "paused"
            case .exporting: "exporting"
            }
        }
    }
#endif
