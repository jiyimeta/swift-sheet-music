// Sources/SheetMusicPDFWriter/PDFPageAnnotation.swift
import SheetMusicFoundation

/// A point on a page in points from the page's top-left corner as it is displayed, y down — the space a host draws its
/// overlays in. The writer maps it into the page's PDF space: its box, y up, turned back by its `/Rotate`.
public struct PDFPagePoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// A rectangle in `PDFPagePoint`'s space: its top-left corner, then its size.
public struct PDFPageRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// A page's size as it is displayed — its crop box, turned by its rotation — in points.
public struct PDFPageSize: Equatable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

/// A box in a page's default user space: y up, in the file's own units (before `/UserUnit`).
public struct PDFUserBox: Equatable, Sendable {
    public var left: Double
    public var bottom: Double
    public var right: Double
    public var top: Double

    public init(left: Double, bottom: Double, right: Double, top: Double) {
        self.left = left
        self.bottom = bottom
        self.right = right
        self.top = top
    }
}

/// A page's boxes and turn as its file states them (inherited through the page tree) — what a host needs to relate
/// the displayed space `PDFPagePoint` uses to a viewer that shows the page by its media box instead.
public struct PDFPageBoxes: Equatable, Sendable {
    public var mediaBox: PDFUserBox
    /// The crop box clipped to the media box — the displayed area; the media box when the file states none.
    public var cropBox: PDFUserBox
    /// `/Rotate` as a clockwise quarter turn in 0 ..< 360; a value that is not a quarter turn reads as 0.
    public var rotation: Int
    public var userUnit: Double

    public init(mediaBox: PDFUserBox, cropBox: PDFUserBox, rotation: Int, userUnit: Double = 1) {
        self.mediaBox = mediaBox
        self.cropBox = cropBox
        self.rotation = rotation
        self.userUnit = userUnit
    }
}

/// An sRGB color, each component in 0…1.
public struct PDFRGB: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

/// One element of a path in `PDFPagePoint`'s space.
public enum PDFPathElement: Equatable, Sendable {
    case move(PDFPagePoint)
    case line(PDFPagePoint)
    /// Control point, then end point.
    case quad(PDFPagePoint, PDFPagePoint)
    /// First control point, second control point, end point.
    case cubic(PDFPagePoint, PDFPagePoint, PDFPagePoint)
    case close
}

/// The region an ink annotation's appearance shows through: what falls outside it is not drawn.
public struct PDFClipPath: Equatable, Sendable {
    public var elements: [PDFPathElement]
    /// The even-odd rule decides what is inside; otherwise the nonzero rule.
    public var evenOdd: Bool

    public init(elements: [PDFPathElement], evenOdd: Bool) {
        self.elements = elements
        self.evenOdd = evenOdd
    }
}

/// A freehand stroke as a standard `/Ink` annotation, which a viewer lets the reader select and delete.
public struct PDFInkAnnotation: Equatable, Sendable {
    /// The stroke's center lines (`/InkList`): what a viewer that rebuilds an appearance strokes.
    public var inkList: [[PDFPagePoint]]
    /// The width that viewer strokes them at (`/BS /W`), in points.
    public var width: Double
    public var color: PDFRGB
    /// 0…1 (`/CA`, and the appearance's fill alpha).
    public var opacity: Double
    /// What is drawn (`/AP`): closed figures, filled once together with the nonzero rule.
    public var appearance: [[PDFPagePoint]]
    /// Where the appearance shows, or `nil` for everywhere. An empty clip shows nothing, so no annotation is written.
    public var clip: PDFClipPath?

    public init(
        inkList: [[PDFPagePoint]], width: Double, color: PDFRGB, opacity: Double, appearance: [[PDFPagePoint]],
        clip: PDFClipPath?,
    ) {
        self.inkList = inkList
        self.width = width
        self.color = color
        self.opacity = opacity
        self.appearance = appearance
        self.clip = clip
    }
}

/// A `/Highlight` annotation over a rectangle, `color` multiplied into the page beneath it.
public struct PDFHighlightAnnotation: Equatable, Sendable {
    public var rect: PDFPageRect
    public var color: PDFRGB

    public init(rect: PDFPageRect, color: PDFRGB) {
        self.rect = rect
        self.color = color
    }
}

/// Where a text box's lines sit across its rectangle (`/Q`).
public enum PDFTextAlignment: Int, Equatable, Sendable {
    case left = 0
    case center = 1
    case right = 2
}

/// A text box as a standard `/FreeText` annotation, which a viewer lets the reader select, edit and delete. What is
/// drawn is the host's glyph outlines, so the file embeds no font and the box looks the same in every viewer; what a
/// viewer edits is `contents`, which a viewer that lays the text out again sets in its own Helvetica (`/DA` names
/// `/Helv`, or `/HeBo` when bold, and the annotation's `/DR` and the appearance's resources say which face that is).
/// No border and no fill (`/BS << /W 0 >>`, no `/C`).
public struct PDFFreeTextAnnotation: Equatable, Sendable {
    /// `/Rect`: where a viewer that lays the text out again sets it, inset as it insets a borderless box. Also the
    /// appearance's frame, which clips it.
    public var rect: PDFPageRect
    /// `/Contents`: the text a viewer shows, edits and lays out again.
    public var contents: String
    public var alignment: PDFTextAlignment
    /// The text's colour: the appearance's fill, and `/DA`'s.
    public var color: PDFRGB
    /// The size a viewer lays the text out at (`/DA`'s `Tf`), in points.
    public var fontSize: Double
    /// `/DA` names Helvetica Bold rather than Helvetica.
    public var bold: Bool
    /// What is drawn (`/AP`): the text's glyph outlines, filled together in `color` with the nonzero rule — glyph
    /// outlines' own. Curves as a font gives them, or figures flattened into lines; each closed or not, as a fill
    /// closes it either way.
    public var appearance: [PDFPathElement]

    public init(
        rect: PDFPageRect, contents: String, alignment: PDFTextAlignment, color: PDFRGB, fontSize: Double,
        bold: Bool = false, appearance: [PDFPathElement],
    ) {
        self.rect = rect
        self.contents = contents
        self.alignment = alignment
        self.color = color
        self.fontSize = fontSize
        self.bold = bold
        self.appearance = appearance
    }
}

/// Page geometry that is nonfinite or cannot be represented safely in the writer's fixed-point numbers is omitted,
/// as is an appearance with nothing to draw — and a text box with no text, no area or no size. Other annotations on
/// the page are retained.
public enum PDFPageAnnotation: Equatable, Sendable {
    case ink(PDFInkAnnotation)
    case highlight(PDFHighlightAnnotation)
    case freeText(PDFFreeTextAnnotation)
}
