#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import CoreGraphics
    import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    /// A system that hides the staves of parts resting through it hands each part it shows to the slot of the part it
    /// is, and the hidden parts rest through it.
    @Suite("PDF import hidden staves")
    struct PDFImporterHiddenStavesTests {
        /// One single-staff part per entry, top to bottom: the clef its first measure opens with and the name printed
        /// in the margin beside it.
        struct PartSpec {
            var clef: SMuFLSemantic?
            var name: String?
        }

        private static let staffGap: CGFloat = 60
        private static let staffLeft: CGFloat = 50

        /// The top line of part `index`'s staff; lines 10pt apart, y up.
        private static func staffTop(_ index: Int) -> CGFloat {
            700 - staffGap * CGFloat(index)
        }

        private static func system(_ specs: [PartSpec], pageIndex: Int) -> ImportSystem {
            let parts = specs.indices.map { index in
                let top = staffTop(index)
                let lines = (0 ..< 5).map { top - 40 + 10 * CGFloat($0) }
                let staff = SheetMusicPDF.Staff(
                    pageIndex: pageIndex, yLines: lines, xRange: staffLeft ... 550, barlineCandidates: [],
                )
                let clef = specs[index].clef.map { semantic in
                    ClassifiedGlyph(
                        geometry: GlyphGeometry(
                            origin: CGPoint(x: staffLeft + 5, y: top - 30), advance: 20,
                            renderedSize: 28, pageIndex: pageIndex, fontSize: 0,
                        ),
                        semantic: semantic,
                    )
                }
                let measure = ImportMeasure(
                    xRange: staffLeft ... 550, glyphs: clef.map { [$0] } ?? [], leadingBarline: nil,
                    trailingBarline: nil, staffYLines: lines,
                )
                return ImportPart(staves: [ImportStaff(staff: staff, measures: [measure])])
            }
            return ImportSystem(pageIndex: pageIndex, yRange: (staffTop(specs.count - 1) - 40) ... 700, parts: parts)
        }

        /// The names in `specs` as margin text beside their staves, at `x`.
        private static func names(_ specs: [PartSpec], pageIndex: Int, x: CGFloat = 10) -> [TextGlyph] {
            specs.indices.compactMap { index in
                specs[index].name.map { name in
                    TextGlyph(
                        text: name, fontName: "Edwin", fontSize: 10, renderedSize: 10,
                        origin: CGPoint(x: x, y: staffTop(index) - 23), bbox: .zero, pageIndex: pageIndex,
                    )
                }
            }
        }

        /// The names in `specs` drawn as MuseScore draws them, one glyph to a text, 7pt apart from `x`.
        private static func glyphNames(_ specs: [PartSpec], pageIndex: Int, x: CGFloat = 10) -> [TextGlyph] {
            specs.indices.flatMap { index in
                Array(specs[index].name ?? "").enumerated().map { offset, character in
                    TextGlyph(
                        text: String(character), fontName: "Edwin", fontSize: 10, renderedSize: 10,
                        origin: CGPoint(x: x + 7 * CGFloat(offset), y: staffTop(index) - 23), bbox: .zero,
                        pageIndex: pageIndex,
                    )
                }
            }
        }

        private static func mappings(reference: [PartSpec], shown: [PartSpec]) -> [[Int]] {
            let systems = [system(reference, pageIndex: 0), system(shown, pageIndex: 1)]
            return PDFImporter.systemPartMappings(
                systems: systems, reference: systems[0],
                texts: names(reference, pageIndex: 0) + names(shown, pageIndex: 1),
            )
        }

        private static let ensemble = [
            PartSpec(clef: .clefG, name: "Vo.1"), PartSpec(clef: .clefG, name: "Vo.2"),
            PartSpec(clef: .clefG, name: "Gt."), PartSpec(clef: .clefF, name: "Ba."),
            PartSpec(clef: .clefPercussion, name: "Dr."),
        ]

        @Test func theNamesPrintedBesideTheStavesSayWhichPartsAreShown() {
            let shown = [Self.ensemble[1], Self.ensemble[3]].map { PartSpec(clef: nil, name: $0.name) }
            let found = Self.mappings(reference: Self.ensemble, shown: shown)
            #expect(found == [[0, 1, 2, 3, 4], [1, 3]])
        }

        @Test func withoutNamesTheClefsSayIt() {
            let shown = [Self.ensemble[0], Self.ensemble[3], Self.ensemble[4]].map { PartSpec(clef: $0.clef) }
            let found = Self.mappings(reference: Self.ensemble.map { PartSpec(clef: $0.clef) }, shown: shown)
            #expect(found.last == [0, 3, 4])
        }

        @Test func aDrumStaffDoesNotTakeAPitchedPartsSlot() {
            let shown = [Self.ensemble[0], Self.ensemble[4]].map { PartSpec(clef: $0.clef) }
            let found = Self.mappings(reference: Self.ensemble.map { PartSpec(clef: $0.clef) }, shown: shown)
            #expect(found.last == [0, 4])
        }

        @Test func partsThatSayNothingStayTopAligned() {
            let found = Self.mappings(reference: Self.ensemble, shown: [PartSpec(), PartSpec()])
            #expect(found.last == [0, 1])
        }

        /// MuseScore prints the long names on the first system and the short ones after it; a later full system
        /// teaches the short ones.
        @Test func theShortNamesComeFromAnyFullSystem() {
            let long = Self.ensemble.map { PartSpec(clef: nil, name: "Long " + ($0.name ?? "")) }
            let short = Self.ensemble.map { PartSpec(clef: nil, name: $0.name) }
            let shown = [short[2], short[4]]
            let systems = [
                Self.system(long, pageIndex: 0), Self.system(short, pageIndex: 1), Self.system(shown, pageIndex: 2),
            ]
            let found = PDFImporter.systemPartMappings(
                systems: systems, reference: systems[0],
                texts: Self.names(long, pageIndex: 0) + Self.names(short, pageIndex: 1)
                    + Self.names(shown, pageIndex: 2),
            )
            #expect(found.last == [2, 4])
        }

        /// With no names, a part that turned to an octave clef stays in its slot when the system before showed it: the
        /// clefs alone would read the octave-clef part below it as playing instead.
        @Test func aPartThatTurnedToAnOctaveClefKeepsItsSlot() {
            let reference = [
                PartSpec(clef: .clefG), PartSpec(clef: .clefG), PartSpec(clef: .clefG8vb),
                PartSpec(clef: .clefG8vb), PartSpec(clef: .clefF), PartSpec(clef: .clefPercussion),
            ]
            let before = [reference[0], reference[1], reference[2], reference[4], reference[5]]
            let after = [reference[0], PartSpec(clef: .clefG8vb), reference[2], reference[4], reference[5]]
            let systems = [reference, before, after].enumerated().map { Self.system($1, pageIndex: $0) }
            let found = PDFImporter.systemPartMappings(systems: systems, reference: systems[0], texts: [])
            #expect(found.dropFirst() == [[0, 1, 2, 4, 5], [0, 1, 2, 4, 5]])
        }

        /// Two parts open the song alike; the upper one, resting through the next systems, comes back with another
        /// clef while the lower one keeps its own. A system between them that shows one of the two shows the lower
        /// one, whose clef it has on both sides — though the upper part once opened with that clef too.
        @Test func theFullSystemsAroundAHiddenPartSayWhichOneRests() {
            let first = [
                PartSpec(clef: .clefG), PartSpec(clef: .clefG), PartSpec(clef: .clefG8vb),
                PartSpec(clef: .clefG8vb), PartSpec(clef: .clefF), PartSpec(clef: .clefPercussion),
            ]
            let hiding = [first[0], first[1], first[3], first[4], first[5]]
            var back = first
            back[2] = PartSpec(clef: .clefF)
            let systems = [first, hiding, hiding, back].enumerated().map { Self.system($1, pageIndex: $0) }
            let found = PDFImporter.systemPartMappings(systems: systems, reference: systems[0], texts: [])
            #expect(found[1 ... 2] == [[0, 1, 3, 4, 5], [0, 1, 3, 4, 5]])
        }

        /// A G clef where the slot showed G8vb weighs less than showing a slot the system before hid and hiding one
        /// it showed.
        @Test func anOctaveMarkWeighsLessThanAPartComingAndGoing() {
            let slots = [
                PDFImporter.SlotProfile(clefs: [["G"]], spatium: 10, names: []),
                PDFImporter.SlotProfile(clefs: [["G"]], spatium: 10, names: []),
                PDFImporter.SlotProfile(clefs: [["G8vb"]], spatium: 10, names: []),
                PDFImporter.SlotProfile(clefs: [["F"]], spatium: 10, names: []),
            ]
            let parts = ["G", "G", "F"].map { PDFImporter.PartSignature(clefs: [$0], spatium: 10, name: nil) }
            let found = PDFImporter.alignedParts(parts, to: slots, previouslyShown: [0, 2, 3])
            #expect(found == [0, 2, 3])
        }

        /// `公私混同`'s raster page: five G parts and no names. After a system showing them all, where the second and
        /// third rest through the last measure, a system showing three of them shows the ones still playing.
        @Test func thePartsStillPlayingIntoTheLineBreakStayShown() {
            let reference = [
                PartSpec(clef: .clefG), PartSpec(clef: .clefG), PartSpec(clef: .clefG), PartSpec(clef: .clefG),
                PartSpec(clef: .clefG), PartSpec(clef: .clefF),
            ]
            var full = Self.system(reference, pageIndex: 0)
            for index in [0, 3, 4, 5] {
                let lines = full.parts[index].staves[0].measures[0].staffYLines
                full.parts[index].staves[0].measures[0].glyphs.append(ClassifiedGlyph(
                    geometry: GlyphGeometry(
                        origin: CGPoint(x: 300, y: lines[2]), advance: 12, renderedSize: 40, pageIndex: 0, fontSize: 0,
                    ),
                    semantic: .noteheadBlack,
                ))
            }
            let shown = Self.system([reference[0], reference[1], reference[2], reference[5]], pageIndex: 1)
            let found = PDFImporter.systemPartMappings(systems: [full, shown], reference: full, texts: [])
            #expect(found.last == [0, 3, 4, 5])
        }

        /// A measure number beside the first staff is not a name, and neither is text past the staff's start.
        @Test func onlyMarginTextWithALetterIsAName() {
            let system = Self.system([PartSpec(), PartSpec()], pageIndex: 0)
            let texts = Self.names([PartSpec(name: "12"), PartSpec(name: "Ba.")], pageIndex: 0)
                + Self.names([PartSpec(name: "rit.")], pageIndex: 0, x: Self.staffLeft + 30)
            let signatures = PDFImporter.partSignatures(system, texts: texts)
            #expect(signatures.map(\.name) == [nil, "Ba."])
        }

        /// MuseScore draws a name one glyph to a text: a number in it holds no letter but is still the name's, its
        /// second digit included. A measure number above the first staff, off the names' baseline, is not.
        @Test func aNamesDigitsDrawnAsTheirOwnGlyphsStayInTheName() {
            let system = Self.system([PartSpec(), PartSpec()], pageIndex: 0)
            let measureNumber = TextGlyph(
                text: "5", fontName: "Edwin", fontSize: 8, renderedSize: 8,
                origin: CGPoint(x: 45, y: Self.staffTop(0) + 20), bbox: .zero, pageIndex: 0,
            )
            let names = Self.glyphNames([PartSpec(name: "Tn.12"), PartSpec(name: "Tn.2")], pageIndex: 0)
            let signatures = PDFImporter.partSignatures(system, texts: names + [measureNumber])
            #expect(signatures.map(\.name) == ["Tn.12", "Tn.2"])
        }

        /// Two parts named alike but for their number: the number tells a system showing one of them which it is.
        @Test func aNumberDrawnApartTellsTwoLikeNamedPartsApart() {
            let reference = [PartSpec(name: "Vo.1"), PartSpec(name: "Vo.2"), PartSpec(name: "Ba.")]
            let shown = [reference[1], reference[2]]
            let systems = [Self.system(reference, pageIndex: 0), Self.system(shown, pageIndex: 1)]
            let found = PDFImporter.systemPartMappings(
                systems: systems, reference: systems[0],
                texts: Self.glyphNames(reference, pageIndex: 0) + Self.glyphNames(shown, pageIndex: 1),
            )
            #expect(found.last == [1, 2])
        }

        @Test func aHiddenPartRestsThroughTheSystem() {
            let reference = Self.ensemble.map { PartSpec(clef: $0.clef) }
            let shown = [reference[0], reference[3], reference[4]]
            let score = PDFImporter.assembleScore(
                firstPageSize: nil, documentAttributes: nil,
                systems: [Self.system(reference, pageIndex: 0), Self.system(shown, pageIndex: 1)],
                texts: [], classified: [], paths: [], options: PDFImportOptions(),
            )
            #expect(score.parts.flatMap { $0.staves.map(\.measures.count) } == [2, 2, 2, 2, 2])
            let hidden = score.parts[1].staves[0].measures.dropFirst().first?.voices.flatMap(\.elements.values) ?? []
            let restsThrough = hidden.count == 1 && hidden.allSatisfy { element in
                if case let .chord(chord) = element { chord.notes.isEmpty && chord.duration == .measure } else { false }
            }
            #expect(restsThrough)
            let drumKit = score.parts.map { $0.staves[0].staffType }
            #expect(drumKit.firstIndex { $0 != "stdNormal" } == 4)
        }
    }
#endif
