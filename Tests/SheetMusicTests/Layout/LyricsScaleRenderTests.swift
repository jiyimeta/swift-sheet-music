#if os(macOS)
    import CoreGraphics
    import QuartzCore
    @testable import SheetMusicCore
    @testable import SheetMusicLayout
    @testable import SheetMusicLayoutApple
    @testable import SheetMusicUI
    import Testing

    /// The Apple renderers draw `StaffMetrics.lyricsScale`: a lyric's font through `ResolvedTextStyle`, a melisma's
    /// and a hyphen's rule through `StaffMetrics.lyricsLineThickness` (the square root of the scale), and nothing
    /// else.
    @Suite("Apple renderers — lyrics scale")
    struct LyricsScaleRenderTests {
        private let _installApple = TestSupport.installApple

        private static func metrics(scale: CGFloat) -> StaffMetrics {
            var metrics = StaffMetrics(staffSize: 28)
            metrics.lyricsScale = scale
            return metrics
        }

        @available(macOS 15.0, *)
        @Test("a lyric role resolves at the scale, in both verse styles; any other role keeps its size")
        func resolvedSizeFollowsTheScale() {
            for style in [TextStyleType.lyricsOdd, .lyricsEven] {
                let base = ResolvedTextStyle.resolve(style, metrics: Self.metrics(scale: 1)).pointSize
                let scaled = ResolvedTextStyle.resolve(style, metrics: Self.metrics(scale: 1.5)).pointSize
                #expect(abs(scaled - 1.5 * base) <= 1e-9 * base, "\(style)")
            }
            for style in [TextStyleType.tempo, .staffText, .dynamics, .rehearsalMark] {
                let base = ResolvedTextStyle.resolve(style, metrics: Self.metrics(scale: 1)).pointSize
                let scaled = ResolvedTextStyle.resolve(style, metrics: Self.metrics(scale: 1.5)).pointSize
                #expect(scaled == base, "\(style)")
            }
        }

        @Test("the lyric rule is 0.1 sp at 100 % and thickens by the square root of the scale")
        func lineThickness() {
            let base = Self.metrics(scale: 1)
            #expect(base.lyricsLineThickness == base.sp * 0.1)
            let scaled = Self.metrics(scale: 1.5)
            #expect(abs(scaled.lyricsLineThickness - base.lyricsLineThickness * 1.5.squareRoot()) <= 1e-12)
            #expect(Self.metrics(scale: 2).lyricsLineThickness == base.sp * 0.1 * 2.0.squareRoot())
        }

        private static func score() -> Score {
            func chord(_ pitch: Int, _ lyric: Lyric) -> VoiceElement {
                .chord(Chord(duration: .quarter, notes: ChordNotes([Note(pitch: pitch, tpc: 14)]), lyrics: [lyric]))
            }
            let measure = Measure(voices: [Voice(elements: [
                chord(72, Lyric(text: "Glo", syllabic: .begin)),
                chord(74, Lyric(text: "ri", syllabic: .middle)),
                chord(76, Lyric(text: "a", syllabic: .end, ticks: 480)),
                chord(74, Lyric(text: "x")),
            ])])
            return Score(
                division: 480,
                parts: [Part(id: "P1", instrument: Instrument(id: "voice"), staves: [Staff(measures: [measure])])],
                systemMeasures: IdentifiedArray([SystemMeasure()]),
            )
        }

        private static func lineWidths(of layer: CALayer, into widths: inout Set<CGFloat>) {
            if let shape = layer as? CAShapeLayer, shape.strokeColor != nil { widths.insert(shape.lineWidth) }
            for child in layer.sublayers ?? [] {
                lineWidths(of: child, into: &widths)
            }
        }

        @available(macOS 15.0, *)
        private static func build(scale: CGFloat) throws -> (layers: ScoreLayerBuilder.SystemLayers, sp: CGFloat) {
            _ = BravuraFont.register
            var options = ScoreViewOptions()
            options.lyricsScale = scale
            let doc = LayoutEngine.layout(score: score(), options: options, availableWidth: 600)
            let system = try #require(doc.systems.first)
            return (ScoreLayerBuilder.buildSystemWithItems(system, metrics: doc.metrics), doc.metrics.sp)
        }

        @available(macOS 15.0, *)
        @Test("the melisma and hyphen layers are stroked at the thickened width, and no other stroke changes")
        func ruleLayersThicken() throws {
            let base = try Self.build(scale: 1)
            let scaled = try Self.build(scale: 1.5)
            var baseWidths = Set<CGFloat>()
            var scaledWidths = Set<CGFloat>()
            Self.lineWidths(of: base.layers.root, into: &baseWidths)
            Self.lineWidths(of: scaled.layers.root, into: &scaledWidths)
            #expect(baseWidths.contains(base.sp * 0.1))
            let added = scaledWidths.subtracting(baseWidths)
            #expect(added.count == 1)
            let width = try #require(added.first)
            #expect(abs(width - base.sp * 0.1 * 1.5.squareRoot()) <= 1e-9)
        }
    }
#endif
