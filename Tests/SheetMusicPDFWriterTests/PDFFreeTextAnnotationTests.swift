import Foundation
import SheetMusicPDFSyntax
@testable import SheetMusicPDFWriter
import Testing
#if canImport(PDFKit)
    import PDFKit
#endif

/// Text boxes as `/FreeText` annotations, read back through the package's own PDF reader: one per box, with the box's
/// rectangle, text, alignment and default appearance, and an appearance that fills the host's glyph outlines.
struct PDFFreeTextAnnotationTests {
    static let green = PDFRGB(red: 0.1, green: 0.7, blue: 0.2)

    /// Two glyph-like contours inside an 80 × 30 box at `(x, y)` displayed: a square of lines, and one closed by a quad
    /// and a cubic.
    static func outlines(x: Double, y: Double) -> [PDFPathElement] {
        [
            .move(PDFPagePoint(x: x + 4, y: y + 6)), .line(PDFPagePoint(x: x + 12, y: y + 6)),
            .line(PDFPagePoint(x: x + 12, y: y + 18)), .line(PDFPagePoint(x: x + 4, y: y + 18)), .close,
            .move(PDFPagePoint(x: x + 16, y: y + 6)),
            .quad(PDFPagePoint(x: x + 24, y: y + 6), PDFPagePoint(x: x + 24, y: y + 12)),
            .cubic(
                PDFPagePoint(x: x + 24, y: y + 16), PDFPagePoint(x: x + 20, y: y + 18),
                PDFPagePoint(x: x + 16, y: y + 18),
            ),
            .close,
        ]
    }

    static func box(
        x: Double = 100, y: Double = 200, contents: String = "Allegro", alignment: PDFTextAlignment = .center,
        fontSize: Double = 12, bold: Bool = false, appearance: [PDFPathElement]? = nil,
    ) -> PDFFreeTextAnnotation {
        PDFFreeTextAnnotation(
            rect: PDFPageRect(x: x, y: y, width: 80, height: 30), contents: contents, alignment: alignment,
            color: green, fontSize: fontSize, bold: bold, appearance: appearance ?? outlines(x: x, y: y),
        )
    }

    /// An annotation as read back: its dictionary, its normal appearance's dictionary and its content, inflated.
    struct Read {
        let annotation: [String: PDFObject]
        let form: [String: PDFObject]
        let content: String
    }

    /// Page `index`'s annotations in `file`, in order, as `PDFSourceDocument` reads them (`encryption` decrypting).
    static func annotations(
        on index: Int, of file: Data, encryption: PDFSourceDocument.Encryption = .refuse,
    ) throws -> [Read] {
        let document = try PDFSourceDocument(file, encryption: encryption)
        let page = try document.pages()[index]
        guard let annots = page.dictionary["Annots"] else { return [] }
        return try #require(try document.resolve(annots).arrayValue).map { reference in
            let annotation = try #require(try document.resolve(reference).dictionaryValue)
            let normal = try #require(annotation["AP"]?.dictionaryValue?["N"])
            guard case let .stream(form, raw) = try document.resolve(normal) else {
                Issue.record("the appearance is not a stream")
                return Read(annotation: annotation, form: [:], content: "")
            }
            let content = try PDFFlate.decode(Data(raw), limit: 1 << 20)
            return Read(annotation: annotation, form: form, content: String(bytes: content, encoding: .utf8) ?? "")
        }
    }

    /// A text string's bytes as text: UTF-16BE behind its byte-order mark, else one character per byte.
    static func text(_ bytes: [UInt8]?) -> String? {
        guard let bytes else { return nil }
        if bytes.starts(with: [0xFE, 0xFF]) { return String(bytes: bytes.dropFirst(2), encoding: .utf16BigEndian) }
        return String(bytes: bytes, encoding: .isoLatin1)
    }

    static func numbers(_ value: PDFObject?) -> [Double] {
        value?.arrayValue?.compactMap(\.doubleValue) ?? []
    }

    static func close(_ lhs: [Double], _ rhs: [Double]) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { abs($0 - $1) < 0.001 }
    }

    @Test func `each box is one FreeText with its rectangle, text and alignment`() throws {
        let file = try PDFPageAnnotationTests.write([
            0: [
                .freeText(Self.box(alignment: .left)),
                .freeText(Self.box(x: 300, contents: "ゆっくり\n静かに", alignment: .right)),
            ],
            1: [.freeText(Self.box(alignment: .center))],
        ], pages: 2)
        let first = try Self.annotations(on: 0, of: file)
        let second = try Self.annotations(on: 1, of: file)
        #expect(first.count == 2)
        #expect(second.count == 1)
        #expect((first + second).allSatisfy { $0.annotation["Subtype"] == .name("FreeText") })
        // A4 is 841.89 points tall: displayed y 200 to 230 is user y 641.89 down to 611.89.
        #expect(Self.close(Self.numbers(first[0].annotation["Rect"]), [100, 611.89, 180, 641.89]))
        #expect(Self.close(Self.numbers(first[1].annotation["Rect"]), [300, 611.89, 380, 641.89]))
        #expect(Self.text(first[0].annotation["Contents"]?.stringBytes) == "Allegro")
        #expect(Self.text(first[1].annotation["Contents"]?.stringBytes) == "ゆっくり\n静かに")
        #expect(Self.text(second[0].annotation["Contents"]?.stringBytes) == "Allegro")
        #expect(first.map { $0.annotation["Q"] } == [.int(0), .int(2)])
        #expect(second[0].annotation["Q"] == .int(1))
    }

    @Test func `the box has no border and no fill, and names Helvetica for a viewer that lays it out again`() throws {
        let file = try PDFPageAnnotationTests.write([0: [.freeText(Self.box())]])
        let annotation = try #require(try Self.annotations(on: 0, of: file).first).annotation
        #expect(Self.text(annotation["DA"]?.stringBytes) == "/Helv 12 Tf 0.1 0.7 0.2 rg")
        #expect(annotation["BS"] == .dictionary(["W": .int(0)]))
        #expect(annotation["C"] == nil)
        #expect(annotation["F"] == .int(4))
        let font = annotation["DR"]?.dictionaryValue?["Font"]?.dictionaryValue?["Helv"]?.dictionaryValue
        #expect(font?["Type"] == .name("Font"))
        #expect(font?["Subtype"] == .name("Type1"))
        #expect(font?["BaseFont"] == .name("Helvetica"))
        #expect(font?["Encoding"] == .name("WinAnsiEncoding"))
    }

    @Test func `a bold box names Helvetica Bold`() throws {
        let file = try PDFPageAnnotationTests.write([0: [.freeText(Self.box(fontSize: 18.5, bold: true))]])
        let annotation = try #require(try Self.annotations(on: 0, of: file).first).annotation
        #expect(Self.text(annotation["DA"]?.stringBytes) == "/HeBo 18.5 Tf 0.1 0.7 0.2 rg")
        let fonts = annotation["DR"]?.dictionaryValue?["Font"]?.dictionaryValue
        #expect(fonts?["HeBo"]?.dictionaryValue?["BaseFont"] == .name("Helvetica-Bold"))
        #expect(fonts?["Helv"] == nil)
    }

    @Test func `the appearance fills the glyph outlines in the box colour, framed by the rectangle`() throws {
        let file = try PDFPageAnnotationTests.write([0: [.freeText(Self.box())]])
        let read = try #require(try Self.annotations(on: 0, of: file).first)
        #expect(read.form["Subtype"] == .name("Form"))
        #expect(Self.close(Self.numbers(read.form["BBox"]), Self.numbers(read.annotation["Rect"])))
        let fonts = read.form["Resources"]?.dictionaryValue?["Font"]?.dictionaryValue
        #expect(fonts?["Helv"]?.dictionaryValue?["BaseFont"] == .name("Helvetica"))
        // The quad's control (124, 206) becomes two cubic controls two thirds of the way from each end; the fill is
        // the nonzero rule's, glyph outlines' own.
        #expect(read.content == """
        /Helv 12 Tf 0.1 0.7 0.2 rg
        104 635.89 m
        112 635.89 l
        112 623.89 l
        104 623.89 l
        h
        116 635.89 m
        121.333 635.89 124 633.89 124 629.89 c
        124 625.89 120 623.89 116 623.89 c
        h
        f

        """)
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity, .greatestFiniteMagnitude, 1e16, -1e16])
    func `unrepresentable geometry is omitted in both writers, and its neighbours are kept`(value: Double) throws {
        var rect = Self.box(), size = Self.box(), color = Self.box(), outline = Self.box()
        rect.rect.width = value
        size.fontSize = value
        color.color.green = value.isFinite ? .nan : value
        outline.appearance.append(.line(PDFPagePoint(x: value, y: 10)))
        let invalid: [PDFPageAnnotation] = [.freeText(rect), .freeText(size), .freeText(color), .freeText(outline)]
        #expect(try PDFPageAnnotationTests.write([0: invalid]) == PDFPageAnnotationTests.write())
        let original = PDFFixtures.make([.init()])
        #expect(try PDFIncrementalAnnotator.append([0: invalid], to: original) == original)
        let kept = try PDFIncrementalAnnotator.append([0: invalid + [.freeText(Self.box())]], to: original)
        #expect(try Self.annotations(on: 0, of: kept).map { $0.annotation["Subtype"] } == [.name("FreeText")])
    }

    @Test func `a box with no text, nothing to draw, no area or no size is left out`() throws {
        let noText = Self.box(contents: "")
        let noOutlines = Self.box(appearance: [])
        let movesOnly = Self.box(appearance: [.move(PDFPagePoint(x: 110, y: 210)), .close])
        var flat = Self.box()
        flat.rect.height = 0
        let unsized = Self.box(fontSize: 0)
        let empty: [PDFPageAnnotation] = [noText, noOutlines, movesOnly, flat, unsized].map { .freeText($0) }
        #expect(try PDFPageAnnotationTests.write([0: empty]) == PDFPageAnnotationTests.write())
        let original = PDFFixtures.make([.init()])
        #expect(try PDFIncrementalAnnotator.append([0: empty], to: original) == original)
    }

    @Test func `a text string escapes what a literal must and writes other text as UTF-16`() throws {
        let file = try PDFPageAnnotationTests.write([
            0: [.freeText(Self.box(contents: "a (b) \\ c")), .freeText(Self.box(contents: "♩ = 60"))],
        ])
        let text = PDFPageAnnotationTests.text(file)
        #expect(text.contains("/Contents (a \\(b\\) \\\\ c)"))
        #expect(text.contains("/Contents <FEFF26690020003D002000360030>"))
        let read = try Self.annotations(on: 0, of: file)
        #expect(read.map { Self.text($0.annotation["Contents"]?.stringBytes) } == ["a (b) \\ c", "♩ = 60"])
    }

    @Test func `on a turned page the rectangle and the outlines are mapped as the page is displayed`() throws {
        let original = PDFFixtures.make([.init(extra: " /Rotate 90 /CropBox [10 20 210 120]")])
        let box = PDFFreeTextAnnotation(
            rect: PDFPageRect(x: 20, y: 30, width: 10, height: 5), contents: "p", alignment: .left, color: Self.green,
            fontSize: 4, appearance: [
                .move(PDFPagePoint(x: 21, y: 31)), .line(PDFPagePoint(x: 29, y: 31)),
                .line(PDFPagePoint(x: 29, y: 34)), .close,
            ],
        )
        let appended = try PDFIncrementalAnnotator.append([0: [.freeText(box)]], to: original)
        let read = try #require(try Self.annotations(on: 0, of: appended).first)
        // Turned a quarter clockwise, displayed (x, y) is user (left + y, bottom + x).
        #expect(Self.close(Self.numbers(read.annotation["Rect"]), [40, 40, 45, 50]))
        #expect(read.content.contains("41 41 m\n41 49 l\n44 49 l\nh\n"))
    }

    @Test func `an update to an original adds the FreeText after its existing annotations`() throws {
        let original = PDFFixtures.make([.init(annots: .direct)])
        let appended = try PDFIncrementalAnnotator.append([0: [.freeText(Self.box())]], to: original)
        #expect(appended.prefix(original.count) == original)
        let document = try PDFSourceDocument(appended)
        #expect(try PDFIncrementalAnnotatorTests.subtypes(#require(document.pages().first), in: document)
            == [.name("Link"), .name("FreeText")])
    }

    #if canImport(PDFKit)
        /// Apple's reader, which did not write it, finds a FreeText with the box's text and alignment where it was put.
        @Test func `PDFKit reads the text box back`() throws {
            let file = try PDFPageAnnotationTests.write([0: [.freeText(Self.box(alignment: .right))]])
            let page = try #require(PDFDocument(data: file)?.page(at: 0))
            let annotation = try #require(page.annotations.first)
            #expect(annotation.type == "FreeText")
            #expect(annotation.contents == "Allegro")
            #expect(annotation.alignment == .right)
            #expect(abs(annotation.bounds.minX - 100) < 0.01 && abs(annotation.bounds.maxY - 641.89) < 0.01)
        }
    #endif
}
