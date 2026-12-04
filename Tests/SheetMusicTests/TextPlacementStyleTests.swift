@testable import SheetMusicCore
@testable import SheetMusicMSCX
import SheetMusicXMLTools
import Testing

@Suite("Text placement style MSCX")
struct TextPlacementStyleTests {
    @Test(arguments: [MSCXVersion.v3, .v4])
    func allRolesRoundTripWithoutPreservedDuplicates(version: MSCXVersion) {
        let prefixes = [
            "lyrics",
            "staffText",
            "systemText",
            "rehearsalMark",
            "chordSymbolA",
            "chordSymbolB",
            "romanNumeral",
            "nashvilleNumber",
            "expression",
            "sticking",
            "harpPedalDiagram",
            "harpPedalTextDiagram",
        ]
        var children = prefixes.flatMap { prefix in
            [
                XMLTreeNode(name: prefix + "PosAbove", attributes: ["x": "1.25", "y": "-7.5"]),
                XMLTreeNode(name: prefix + "PosBelow", attributes: ["x": "2.25", "y": "8.5"]),
            ]
        }
        children += [
            "lyrics", "staffText", "systemText", "rehearsalMark", "harmony", "expression", "sticking",
            "harpPedalDiagram", "harpPedalTextDiagram",
        ].map {
            XMLTreeNode(name: $0 + "Placement", text: "below")
        }
        let style = ScoreStyle.decode(style: XMLTreeNode(name: "Style", children: children))
        #expect(style.preservedMarkup.isEmpty)
        for role in TextPlacementRole.allCases {
            #expect(style.textPlacement[role].positionAbove == ScoreOffset(x: 1.25, y: -7.5))
            #expect(style.textPlacement[role].positionBelow == ScoreOffset(x: 2.25, y: 8.5))
            #expect(style.textPlacement.side(for: role, element: .default) == .below)
        }
        let encoded = style.encode(options: MSCXEncoderOptions(targetVersion: version))
        let decoded = ScoreStyle.decode(style: encoded)
        #expect(decoded.textPlacement == style.textPlacement)
        #expect(decoded.encode(options: MSCXEncoderOptions(targetVersion: version)) == encoded)
        for node in children {
            #expect(encoded.all(node.name).count == 1)
        }
    }

    @Test func inlineOverlayAndInvalidOverridesUseDefaults() {
        let base = ScoreStyle.decode(style: XMLTreeNode(name: "Style", children: [
            XMLTreeNode(name: "staffTextPlacement", text: "below"),
            XMLTreeNode(name: "staffTextPosBelow", attributes: ["x": "2", "y": "8"]),
            XMLTreeNode(name: "chordSymbolBPosAbove", attributes: ["x": "0", "y": "-9"]),
        ]))
        let overlay = ScoreStyle.decode(style: XMLTreeNode(name: "Style", children: [
            XMLTreeNode(name: "staffTextPosBelow", attributes: ["x": "3", "y": "10"]),
        ]), base: base)
        #expect(overlay.textPlacement[.staffText].placement == .below)
        #expect(overlay.textPlacement[.staffText].positionBelow == ScoreOffset(x: 3, y: 10))
        #expect(overlay.textPlacement[.harmonyB] == base.textPlacement[.harmonyB])
        let invalid = ScoreStyle.decode(style: XMLTreeNode(name: "Style", children: [
            XMLTreeNode(name: "staffTextPlacement", text: "middle"),
            XMLTreeNode(name: "staffTextPosBelow", attributes: ["x": "nan", "y": "inf"]),
        ]), base: overlay)
        #expect(invalid.textPlacement[.staffText] == TextPlacementStyle())
        #expect(invalid.preservedMarkup.isEmpty)
    }

    /// MuseScore writes a Style's default side as `PlacementV`'s integer (`MStyle::save` writes an enum as an `int`),
    /// `0` above and `1` below, and reads it back with `toInt()`. ssm read only the words, so MuseScore's `1` came in
    /// as no value and, its tag being consumed, was not kept either — a save dropped it — and the "below" ssm wrote
    /// read as `0`, above, in MuseScore. The integer is read and written now; the words ssm wrote before still read.
    @Test(arguments: [MSCXVersion.v3, .v4], [
        (written: "1", placement: Placement.below, saved: "1"),
        (written: "0", placement: Placement.above, saved: "0"),
        (written: "below", placement: Placement.below, saved: "1"),
        (written: "above", placement: Placement.above, saved: "0"),
    ])
    func defaultSideIsMuseScoresInteger(
        version: MSCXVersion, row: (written: String, placement: Placement, saved: String),
    ) {
        let style = ScoreStyle.decode(style: XMLTreeNode(name: "Style", children: [
            XMLTreeNode(name: "staffTextPlacement", text: row.written),
        ]))
        #expect(style.textPlacement[.staffText].placement == row.placement)
        #expect(style.preservedMarkup.isEmpty)
        let encoded = style.encode(options: MSCXEncoderOptions(targetVersion: version))
        #expect(encoded.all("staffTextPlacement").map(\.text) == [row.saved])
        #expect(ScoreStyle.decode(style: encoded).textPlacement[.staffText].placement == row.placement)
    }

    /// A Style that does not name a side leaves it to the role's built-in default and writes no row for it.
    @Test(arguments: [MSCXVersion.v3, .v4])
    func absentDefaultSideStaysUnsetAndUnwritten(version: MSCXVersion) {
        let style = ScoreStyle.decode(style: XMLTreeNode(name: "Style", children: [
            XMLTreeNode(name: "staffTextPosAbove", attributes: ["x": "0", "y": "-4"]),
        ]))
        #expect(style.textPlacement[.staffText].placement == nil)
        let encoded = style.encode(options: MSCXEncoderOptions(targetVersion: version))
        #expect(encoded.all("staffTextPlacement").isEmpty)
    }

    /// An element's own `<placement>` is a word in MuseScore's files (`TConv::toXml(PlacementV)`), and stays one: only
    /// the Style's default side is an integer.
    @Test func elementPlacementStaysAWord() {
        let source = XMLTreeNode(name: "StaffText", children: [XMLTreeNode(name: "placement", text: "below")])
        let properties = ElementProperties(decodingMSCXChildrenOf: source)
        #expect(properties.placement == .below)
        #expect(properties.mscxChildren().filter { $0.name == "placement" }.map(\.text) == ["below"])
    }

    @Test func clearingAStylePositionWritesNoRowForIt() throws {
        var score = EditingFixtures.twoConsecutiveC4Chords()
        score.style = ScoreStyle.decode(style: XMLTreeNode(name: "Style", children: [
            XMLTreeNode(name: "staffTextPosAbove", attributes: ["x": "0", "y": "-4"]),
        ]))
        #expect(score.style.textPlacement[.staffText].positionAbove == ScoreOffset(x: 0, y: -4))
        try SetTextPlacementStyle(role: .staffText, side: .above, position: nil).apply(to: &score)
        for version in [MSCXVersion.v3, .v4] {
            let encoded = score.style.encode(options: MSCXEncoderOptions(targetVersion: version))
            #expect(encoded.all("staffTextPosAbove").isEmpty)
        }
    }

    @Test(arguments: ["Note", "Chord", "Lyrics", "StaffText", "RehearsalMark", "Harmony"])
    func autoplaceGenericRoundTrip(carrier: String) {
        let source = XMLTreeNode(name: carrier, children: [XMLTreeNode(name: "autoplace", text: "0")])
        let properties = ElementProperties(decodingMSCXChildrenOf: source)
        #expect(properties.autoplace == false)
        #expect(properties.mscxChildren().filter { $0.name == "autoplace" }.count == 1)
        #expect(ElementProperties(decodingMSCXChildrenOf: XMLTreeNode(
            name: carrier,
            children: properties.mscxChildren(),
        )) == properties)
        #expect(ElementProperties(decodingMSCXChildrenOf: XMLTreeNode(name: carrier)).autoplace == nil)
    }
}
