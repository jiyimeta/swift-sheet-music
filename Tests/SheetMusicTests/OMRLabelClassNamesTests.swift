#if SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT
    import Foundation
    @testable import SheetMusicCore
    @testable import SheetMusicPDF
    import Testing

    struct OMRLabelClassNamesTests {
        @Test func detectorVocabularyHas84UniqueClasses() {
            let v = OMRLabelClassNames.detectorVocabulary
            #expect(v.count == 84)
            #expect(Set(v).count == 84)
            // Reserved names must not leak into the detector vocabulary.
            for reserved in ["stem", "staff5Lines", "rest128th", "rest256th", "restOther"] {
                #expect(!v.contains(reserved))
            }
        }

        /// The vocabulary is append-only: the 64 rows every model before 2026-12 was trained on keep their place.
        @Test func theFirst64RowsAreUnchanged() {
            let v = OMRLabelClassNames.detectorVocabulary
            #expect(v[0] == "brace")
            #expect(v[61] == "dynamic")
            #expect(v[62] == "articulation")
            #expect(v[63] == "ornament")
            #expect(v[64] == "metNoteQuarterUp")
            #expect(OMRGlyphVocabulary.trainable[61] == "ornament")
            #expect(OMRGlyphVocabulary.trainable.count == 82)
        }

        /// Every class has a semantic. A class that is not a split one round-trips through its semantic; a split
        /// one round-trips only with its codepoint, and its semantic names the older class.
        @Test func roundTripsEveryDetectorClass() {
            let splitClasses = Set(OMRGlyphVocabulary.splitClassByCodepoint.values)
            for name in OMRLabelClassNames.detectorVocabulary {
                let semantic = OMRGlyphVocabulary.semantic(forClassName: name)
                #expect(semantic != nil, "no semantic for \(name)")
                guard let semantic else { continue }
                if splitClasses.contains(name) {
                    #expect(OMRLabelClassNames.className(for: semantic) != name)
                    let codepoints = OMRGlyphVocabulary.splitClassByCodepoint.filter { $0.value == name }.keys
                    #expect(!codepoints.isEmpty)
                    for cp in codepoints {
                        #expect(OMRLabelClassNames.className(for: semantic, codepoint: cp) == name)
                    }
                } else {
                    #expect(OMRLabelClassNames.className(for: semantic) == name)
                }
            }
        }

        @Test func splitClassesFallBackToTheOlderClass() {
            #expect(OMRLabelClassNames.className(for: .dynamic, codepoint: 0xE520) == "dynamicPiano")
            #expect(OMRLabelClassNames.className(for: .dynamic, codepoint: 0xE526) == "dynamic") // niente
            #expect(OMRLabelClassNames.className(for: .articulation, codepoint: 0xE4A3) == "articStaccato")
            #expect(OMRLabelClassNames.className(for: .articulation, codepoint: 0xE4AC) == "articulation") // marcato
            #expect(OMRLabelClassNames.className(for: .noteheadBlack, codepoint: 0xE0A4) == "noteheadBlack")
            #expect(OMRLabelClassNames.className(for: .noteheadBlack, codepoint: 0xE0DB) == "noteheadDiamondBlack")
            #expect(OMRLabelClassNames.className(for: .noteheadBlack, codepoint: nil) == "noteheadBlack")
            #expect(OMRLabelClassNames.className(for: .unknown(0xECA5)) == "metNoteQuarterUp")
            #expect(OMRLabelClassNames.className(for: .unknown(0xECA4)) == "unknownECA4")
            #expect(OMRLabelClassNames.className(for: .measureRepeat) == "repeat1Bar")
            #expect(OMRLabelClassNames.className(for: .tupletDigit(3)) == "tuplet3")
        }

        /// Every split class shares its semantic with a class that is not split, so a reading needs no change to
        /// treat a split detection as the older class did.
        @Test func everySplitClassSharesAnOlderClassSemantic() {
            let table = OMRGlyphVocabulary.detectorTable
            for (cp, name) in OMRGlyphVocabulary.splitClassByCodepoint {
                let row = table.firstIndex { $0.className == name }
                #expect(row != nil, "split class \(name) (\(String(cp, radix: 16))) is not in the table")
                guard let row else { continue }
                let older = table.firstIndex { $0.semantic == table[row].semantic }
                #expect(older.map { $0 < row } == true, "\(name) has no older class with its semantic")
            }
        }

        @Test func spotChecksMatchSpecExamples() {
            #expect(OMRLabelClassNames.className(for: .rest(.eighth)) == "rest8th")
            #expect(OMRLabelClassNames.className(for: .timeSignatureDigit(4)) == "timeSig4")
            #expect(OMRLabelClassNames.className(for: .noteheadBlack) == "noteheadBlack")
            #expect(OMRLabelClassNames.className(for: .clefG8vb) == "clefG8vb")
            #expect(OMRGlyphVocabulary.semantic(forClassName: "timeSig9") == .timeSignatureDigit(9))
        }

        @Test func reservedClassesAreRepresentable() {
            #expect(OMRLabelClassNames.className(for: .stem) == "stem")
            #expect(OMRLabelClassNames.className(for: .staff5Lines) == "staff5Lines")
            #expect(OMRGlyphVocabulary.semantic(forClassName: "stem") == .stem)
            #expect(OMRGlyphVocabulary.semantic(forClassName: "staff5Lines") == .staff5Lines)
        }

        @Test func unknownCodepointRoundTripsThroughHexName() {
            #expect(OMRLabelClassNames.className(for: .unknown(0xE0F3)) == "unknownE0F3")
            #expect(OMRGlyphVocabulary.semantic(forClassName: "unknownE0F3") == .unknown(0xE0F3))
            #expect(OMRGlyphVocabulary.semantic(forClassName: "unknownZZ") == nil)
        }

        @Test func unmappableNamesReturnNil() {
            #expect(OMRGlyphVocabulary.semantic(forClassName: "") == nil)
            #expect(OMRGlyphVocabulary.semantic(forClassName: "notAClass") == nil)
        }

        @Test func restOtherIsDeliberatelyNotInvertible() {
            // .fraction / .measure both collapse to "restOther"; the
            // duration parameters are gone, so there is no unique
            // semantic to return. This must stay nil — never a
            // fabricated duration (see the type doc comment).
            #expect(OMRLabelClassNames.className(for: .rest(.fraction(
                Fraction(numerator: 1, denominator: 12),
            ))) == "restOther")
            #expect(OMRLabelClassNames.className(for: .rest(.measure)) == "restOther")
            #expect(OMRGlyphVocabulary.semantic(forClassName: "restOther") == nil)
        }
    }
#endif
