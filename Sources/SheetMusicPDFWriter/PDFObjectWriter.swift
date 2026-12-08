import SheetMusicFoundation
import SheetMusicPDFSyntax

/// Writes a PDF file object by object, then the cross-reference table that finds them and the trailer. Numbers are
/// handed out first (`reserve`) so objects can name each other before they are written; every reserved number has to
/// be written before `finish`.
final class PDFObjectWriter: PDFObjectSink {
    private var bytes: [UInt8]
    private var offsets: [Int?] = []

    init() {
        // The binary comment line marks the file as binary for transfer tools that look (ISO 32000-1 §7.5.2).
        bytes = Array("%PDF-1.7\n%".utf8) + [0xE2, 0xE3, 0xCF, 0xD3, 0x0A]
    }

    /// The next object number.
    func reserve() -> Int {
        offsets.append(nil)
        return offsets.count
    }

    /// Writes object `number` as `body` — a dictionary, an array, any direct object.
    func object(_ number: Int, _ body: String) {
        begin(number)
        append("\(body)\nendobj\n")
    }

    /// Writes object `number` as a stream: `dictionary`'s entries (without the `<< >>`) plus `/Length`, and with
    /// `compress` `/Filter /FlateDecode`, over `data`.
    func stream(_ number: Int, dictionary: String, data: Data, compress: Bool) throws {
        begin(number)
        bytes += try Self.streamBody(dictionary: dictionary, data: data, compress: compress)
        append("endobj\n")
    }

    /// `bytes` as a string in any object's body: this writer encrypts nothing.
    func string(_ bytes: [UInt8], in _: Int) -> String {
        PDFString.literal(bytes)
    }

    /// A stream object's body after its `N G obj` line: `dictionary`'s entries plus `/Length` (and with `compress`
    /// `/Filter /FlateDecode`), then the payload. Shared with `PDFIncrementalWriter`, whose `encrypt` runs on the
    /// payload after Flate — the order a reader undoes (ISO 32000-2 §7.6.2) — so `/Length` is the encrypted length.
    static func streamBody(
        dictionary: String, data: Data, compress: Bool, encrypt: (([UInt8]) throws -> [UInt8])? = nil,
    ) throws -> [UInt8] {
        let filtered = compress ? try PDFFlate.encode(data) : data
        let payload = try encrypt.map { try Data($0(Array(filtered))) } ?? filtered
        let filter = compress ? " /Filter /FlateDecode" : ""
        let entries = dictionary.isEmpty ? "" : "\(dictionary) "
        return Array("<< \(entries)/Length \(payload.count)\(filter) >>\nstream\n".utf8) + payload
            + Array("\nendstream\n".utf8)
    }

    /// The file: every object, the cross-reference table, and a trailer naming `root` (the catalog) and `info`.
    func finish(root: Int, info: Int?) -> Data {
        precondition(!offsets.contains(nil), "every reserved object is written before the file is finished")
        let table = bytes.count
        append("xref\n0 \(offsets.count + 1)\n0000000000 65535 f \n")
        for case let offset? in offsets {
            append(Self.tenDigits(offset) + " 00000 n \n")
        }
        let infoEntry = info.map { " /Info \($0) 0 R" } ?? ""
        append("trailer\n<< /Size \(offsets.count + 1) /Root \(root) 0 R\(infoEntry) >>\nstartxref\n\(table)\n%%EOF\n")
        return Data(bytes)
    }

    private func begin(_ number: Int) {
        precondition(offsets.indices.contains(number - 1), "object \(number) was not reserved")
        offsets[number - 1] = bytes.count
        append("\(number) 0 obj\n")
    }

    private func append(_ text: String) {
        bytes += Array(text.utf8)
    }

    /// A byte offset as the cross-reference table writes it: ten digits, zero-padded.
    private static func tenDigits(_ value: Int) -> String {
        let digits = String(value)
        return String(repeating: "0", count: max(0, 10 - digits.count)) + digits
    }
}

/// PDF strings for the text a writer puts in a dictionary (a title, a font's name in a `ToUnicode` map).
enum PDFString {
    /// A text string (ISO 32000-1 §7.9.2.2): a literal `( … )` with `(`, `)` and `\` escaped when every character is
    /// printable ASCII, else UTF-16BE behind a byte-order mark as a hex string — the form any reader decodes for any
    /// script.
    static func text(_ string: String) -> String {
        literal(textBytes(string))
    }

    /// A text string's bytes: the characters themselves when every one is printable ASCII, else UTF-16BE behind a
    /// byte-order mark.
    static func textBytes(_ string: String) -> [UInt8] {
        if string.unicodeScalars.allSatisfy({ (0x20 ..< 0x7F).contains($0.value) }) {
            return Array(string.utf8)
        }
        return [0xFE, 0xFF] + string.utf16.flatMap { unit in
            [UInt8(truncatingIfNeeded: unit >> 8), UInt8(truncatingIfNeeded: unit)]
        }
    }

    /// `bytes` as a string: a literal `( … )` with `(`, `)` and `\` escaped when every byte is printable ASCII, else
    /// hex.
    static func literal(_ bytes: [UInt8]) -> String {
        guard bytes.allSatisfy({ (0x20 ..< 0x7F).contains($0) }) else {
            return "<" + bytes.map(PDFBytes.hex).joined() + ">"
        }
        var escaped = ""
        for byte in bytes {
            if byte == PDFBytes.lparen || byte == PDFBytes.rparen || byte == PDFBytes.backslash { escaped += "\\" }
            escaped.unicodeScalars.append(Unicode.Scalar(byte))
        }
        return "(\(escaped))"
    }

    /// A UTF-16 code unit as four hex digits.
    static func hex4(_ unit: UInt16) -> String {
        let digits = String(unit, radix: 16, uppercase: true)
        return String(repeating: "0", count: 4 - digits.count) + digits
    }
}
