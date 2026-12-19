// swift-tools-version: 6.2

// A manifest describing twenty-odd targets does not decompose the way a
// source file does — SwiftPM wants one file — and most of the length here
// is comments earning their keep. `file_length` has no line-scoped form,
// so the blanket disable is the only expression available; `.swiftlint.yml`
// permits it for this rule alone.
// swiftlint:disable file_length

import Foundation
import PackageDescription

/// When SWIFT_SHEET_MUSIC_ANDROID=1 is exported, the manifest assembles a
/// reduced targets/products array that excludes the Apple-only sub-libraries
/// (LayoutApple / UI / Audio / AudioApple / AudioSwiftySynth / RenderPreviews);
/// Layout and PDF (in its import-only Android shape) still ship. See
/// docs/superpowers/specs/2026-05-18-android-toolchain-design.md.
let isAndroid = ProcessInfo.processInfo.environment["SWIFT_SHEET_MUSIC_ANDROID"] == "1"
/// When SWIFT_SHEET_MUSIC_WASM=1 is exported, the manifest also offers the
/// `WasmSizeProbe` executable that `Scripts/wasm-size.sh` measures. Kept behind
/// a flag so the shipping package shape carries no extra product.
let isWasm = ProcessInfo.processInfo.environment["SWIFT_SHEET_MUSIC_WASM"] == "1"
/// When SWIFT_SHEET_MUSIC_WINDOWS_PROBES=1 is exported on Windows, the manifest also offers the `windows-render-probe`
/// and `windows-playback-probe` executables the Windows gate runs. Kept behind a flag for the same reason as
/// `WasmSizeProbe`: a Windows host that depends on this package builds no probe.
let wantsWindowsProbes = ProcessInfo.processInfo.environment["SWIFT_SHEET_MUSIC_WINDOWS_PROBES"] == "1"
// True when SwiftPM itself runs on Windows. No environment variable is needed: the manifest is compiled for the host,
// and a Windows host builds for Windows. Windows takes the Apple-free shape Android takes (`isAppleFree`), except for
// what is Android's alone — the JNI bridge and the swift-java tooling it pulls in, whose build-tool plugin SwiftPM
// would otherwise compile for every build of this package as a root.
#if os(Windows)
    let isWindows = true
#else
    let isWindows = false
#endif
/// The shape without Apple's frameworks: no SwiftUI / CoreGraphics / AVFoundation targets, PDF in its import-only form.
/// Android and Windows both build it; `isAndroid` alone still gates what is Android-specific.
let isAppleFree = isAndroid || isWindows
/// Where `import zlib` resolves to the vendored copy in `Sources/zlib` rather than a system module: the WebAssembly
/// SDK and the Windows toolchain ship none.
let vendorsZlib = isWasm || isWindows

/// Linker flags every WebAssembly target here carries. Empty off the wasm path, so the Apple and Android builds —
/// and any consumer resolving this package by version — never see `.unsafeFlags`.
///
/// wasm-ld gives the shadow stack 128 KiB by default and the Swift wasm SDK's toolset adds nothing, which is two
/// orders of magnitude below what Apple and Android hand a thread. Worse, the default layout is
/// `[data][stack][heap]` with the stack growing *down* into `.bss`, so an overflow does not trap: it overwrites
/// whatever static memory sits below — including the allocator's own state — and the run dies much later inside
/// an unrelated `malloc`, with an out-of-bounds trap that names none of the code responsible. The recursive
/// edit-intent decoder found this the hard way; see `NestedEditIntentWire`.
///
/// - `-z stack-size=1048576` — 8x the default. Still a rounding error against a wasm heap that grows into the
///   hundreds of MiB, and it buys real margin for recursive decoders and for the layout engine's fattest frames
///   (38 KiB in one closure alone).
/// - `--stack-first` — puts the stack below all data, so the next overflow runs off address 0 and traps at the
///   function responsible instead of corrupting memory silently. wasm-ld requires `--global-base` to be at least
///   the stack size alongside it.
///
/// These live on the targets, not on `swift package -Xlinker`: a global `-Xlinker` also reaches the macOS host
/// plugin tools (SwiftSyntax / BridgeJS / Wirelet macros), whose `ld` rejects wasm-ld options outright.
let wasmStackLinkerSettings: [LinkerSetting] = isWasm ? [
    .unsafeFlags([
        "-Xlinker", "-z", "-Xlinker", "stack-size=1048576",
        "-Xlinker", "--stack-first",
        "-Xlinker", "--global-base=1048576",
    ]),
] : []

/// Set by `Scripts/android-build-libs.sh` alone — the build that makes the AAR's `libSheetMusicAndroidJNI.so`. Not
/// `isAndroid`: a consumer cross-compiling its own JNI library (folino) exports that too while resolving this package
/// by version, and must never see `.unsafeFlags`.
let isJNILibraryBuild = ProcessInfo.processInfo.environment["SWIFT_SHEET_MUSIC_JNI_LIBRARY"] == "1"

/// `libSheetMusicAndroidJNI.so` exports only the `Java_*` entry points the JVM binds its `external fun`s to
/// (`Scripts/android-jni-exports.map`). A dynamic library otherwise exports every public symbol of every module linked
/// into it — 16,592 names in 4.4.0, of which the JVM looks up 73 — and carries their symbol tables, while nothing links
/// against this library: Kotlin loads it by name and resolves only `Java_*` names in it.
let jniExportLinkerSettings: [LinkerSetting] = isJNILibraryBuild ? [
    .unsafeFlags(
        ["-Xlinker", "--version-script=\(Context.packageDirectory)/Scripts/android-jni-exports.map"],
        .when(platforms: [.android]),
    ),
] : []

var products: [Product] = [
    .library(name: "SheetMusic", targets: ["SheetMusic"]),
    .library(name: "SheetMusicCore", targets: ["SheetMusicCore"]),
    .library(name: "SheetMusicMSCX", targets: ["SheetMusicMSCX"]),
    .library(name: "SheetMusicMusicXML", targets: ["SheetMusicMusicXML"]),
    .library(name: "SheetMusicMIDI", targets: ["SheetMusicMIDI"]),
    // Exported so a consumer that parses score files itself never has to re-spell the format table. Folino's
    // Android JNI libraries link it directly for exactly that reason.
    .library(name: "SheetMusicLoader", targets: ["SheetMusicLoader"]),
    .library(name: "SheetMusicLayout", targets: ["SheetMusicLayout"]),
    .library(name: "SheetMusicAudioCore", targets: ["SheetMusicAudioCore"]),
    // Exported on Android too: the target's Android shape excludes every Apple-only file (the CGPDFScanner
    // walker, the PDFKit entry, PDF export, the SwiftUI views) and depends only on Core + Layout, so a
    // cross-compiling consumer can use the importer — `PDFImporter.parseUsingSwiftReader`,
    // `parseWithGeometryUsingSwiftReader`, `summaryUsingSwiftReader` — without dragging Apple frameworks in.
    .library(name: "SheetMusicPDF", targets: ["SheetMusicPDF"]),
    // Exported for a host that must write a zip which is not an `.mscz` and so has no `.mscx` to hand
    // `MSCZWriter` — folino's `.folino` container takes that shape for a PDF-backed score. `ZipWriter`,
    // `ZipReader` and `ZipCompressionMethod` have been public all along; only their reachability changes.
    .library(name: "SheetMusicZip", targets: ["SheetMusicZip"]),
    // Not `.dynamic`: Folino's `FolinoEditorJNI` and this package's `SheetMusicAndroidJNI` are separate
    // `.so`s, each linking its own copy of the wire code. That's fine — the wire is pure code with no
    // shared state, and what must match between the two images is the *schema*, which now has exactly
    // one declaration instead of two hand-maintained copies.
    //
    // Exported unconditionally rather than only under `isAndroid`: the target has no JNI and no Apple
    // dependency (see its own declaration below), and an Apple consumer needs the same intent wire to
    // replicate an edit — folino's cloud op log carries `EditIntent`s encoded by `EditIntentCodec`. While
    // the product was Android-gated, `SheetMusicEditWire` and `SheetMusicUI` could not resolve in one
    // evaluation of this manifest, so an iOS host could not link the wire at all.
    .library(name: "SheetMusicEditWire", targets: ["SheetMusicEditWire"]),
    // A score cut into pages for a host that draws or writes them (`ScorePages.compute`, its options, the page
    // geometry). Portable: the Windows surface re-exports it, and a PDF writer reads the same pages.
    .library(name: "SheetMusicPages", targets: ["SheetMusicPages"]),
    // Writes those pages as a vector PDF with their fonts embedded, in Swift alone.
    .library(name: "SheetMusicPDFWriter", targets: ["SheetMusicPDFWriter"]),
]

var targets: [Target] = [
    .executableTarget(
        name: "GenSMuFLTables",
        path: "Sources/GenSMuFLTables",
    ),
    // Re-exports FoundationEssentials where it exists and Foundation
    // elsewhere; see Sources/SheetMusicFoundation for why.
    .target(name: "SheetMusicFoundation"),
    .target(
        name: "SheetMusicCore",
        dependencies: ["SheetMusicFoundation"],
    ),
    .target(
        name: "SheetMusicXMLTools",
        dependencies: ["SheetMusicCore", "SheetMusicFoundation"],
    ),
    .target(
        name: "SheetMusicZip",
        // Linux and Android link the system libz and resolve `import zlib`
        // against their sysroot's modulemap. The WebAssembly SDK and the
        // Windows toolchain ship neither, so there the vendored target
        // below supplies a module of the same name (`vendorsZlib`). Apple uses
        // `Compression` and needs nothing here.
        dependencies: vendorsZlib ? ["SheetMusicFoundation", "zlib"] : ["SheetMusicFoundation"],
        linkerSettings: [
            .linkedLibrary("z", .when(platforms: [.linux, .android])),
        ],
    ),
    // PDF object syntax — the byte classes, the object model, its parser and `/FlateDecode` — for both readers of PDF
    // files here: the importer (`SheetMusicPDF`) and the incremental writer (`SheetMusicPDFWriter`). Internal to the
    // package; neither reader exposes these types.
    .target(
        name: "SheetMusicPDFSyntax",
        dependencies: ["SheetMusicFoundation", "SheetMusicZip"],
    ),
    .target(
        name: "SheetMusicMSCX",
        dependencies: [
            "SheetMusicCore",
            "SheetMusicFoundation",
            "SheetMusicXMLTools",
            "SheetMusicZip",
        ],
    ),
    .target(
        name: "SheetMusicMusicXML",
        dependencies: [
            "SheetMusicCore",
            "SheetMusicFoundation",
            "SheetMusicXMLTools",
            "SheetMusicZip",
        ],
    ),
    .target(
        name: "SheetMusicMIDI",
        dependencies: ["SheetMusicCore", "SheetMusicFoundation"],
    ),
    .target(
        name: "SheetMusicAudioCore",
        dependencies: [
            "SheetMusicCore",
            "SheetMusicFoundation",
            "SheetMusicMIDI",
            .product(name: "Wirelet", package: "swift-wirelet"),
        ],
    ),
    // The single format-dispatch. Static and unconditional: it is linked into every image that has to turn bytes
    // into a `Score`, and on Android that is several separate `.so`s in one process, each with its own
    // SheetMusicCore copy. A `.dynamic` product could not serve them — a `Score` cannot cross between two copies —
    // so sharing the *decision* as source, compiled into each image, is the only shape that unifies it.
    .target(
        name: "SheetMusicLoader",
        dependencies: [
            "SheetMusicCore",
            "SheetMusicFoundation",
            "SheetMusicMSCX",
            "SheetMusicMusicXML",
            "SheetMusicMIDI",
        ],
    ),
    .target(
        name: "SheetMusic",
        dependencies: [
            "SheetMusicCore",
            "SheetMusicFoundation",
            "SheetMusicMSCX",
            "SheetMusicMusicXML",
            "SheetMusicMIDI",
            "SheetMusicLoader",
        ],
    ),
    .target(
        name: "SheetMusicLayout",
        dependencies: ["SheetMusicCore", "SheetMusicFoundation"],
    ),
    .target(
        name: "SheetMusicPDF",
        dependencies: isAppleFree
            ? ["SheetMusicCore", "SheetMusicLayout", "SheetMusicPDFSyntax"]
            : ["SheetMusicCore", "SheetMusicLayout", "SheetMusicLayoutApple", "SheetMusicPDFSyntax", "SheetMusicUI"],
        // Apple-only files (CGPDFScanner walker, PDFDocument entry, PDF export,
        // SwiftUI/PDFKit views) are excluded from the Apple-free build; Android
        // and Windows parse via the Foundation-only pure-Swift reader.
        exclude: isAppleFree ? [
            "PageChromeRenderer.swift",
            "PDFPageLayerView.swift",
            "PDFPageView.swift",
            "PDFExporter.swift",
            // The sheet entry point (3.7.0) extends the exporter above and draws through SheetMusicLayoutApple /
            // SwiftUI, so it goes wherever the exporter goes. Left in, the Apple-free build stopped at "no such
            // module 'SheetMusicLayoutApple'" (3.7.0's Android CI; fixed on main in 3.7.1).
            "PDFExporter+Sheets.swift",
            "EngravingPage.swift",
            "Import/PDFImporter+ContentStream.swift",
            "Import/PDFImporter+ContentStream+Operators.swift",
            "Import/PDFImporter+AppleEntry.swift",
            // The raster fallback hangs off the Apple entry point and is
            // driven by PDFKit + the CoreGraphics rasterizer below.
            "Import/PDFImporter+RasterFallback.swift",
            "Import/FontCascade/PDFFontProgram.swift",
            "Import/FontCascade/GlyphBitmap.swift",
            "Import/FontCascade/ShapeDescriptor.swift",
            "Import/FontCascade/BravuraExemplars.swift",
            "Import/FontCascade/GlyphClassifier.swift",
            "Import/FontCascade/GlyphClassifier+MusicFontGate.swift",
            "Import/FontCascade/GlyphClassifier+GlyphIDResolve.swift",
            // CoreGraphics rasterization (a PDF page → pixels) has no Android
            // shape yet; the Android front-end has no source of a `GrayBitmap`.
            "OMR/PDFPageRasterizer.swift",
            // NOTE: SimpleFontEncoding / SimpleFontTextDecoder / AdobeGlyphList
            // are Foundation-only and stay in the Android build — the shared
            // `PDFPageState` holds the decoder registry, and the Android
            // front-end can start filling it once its reader parses
            // `/Encoding`. Until then the registry is simply empty there.
        ] : [],
    ),
    // Always declared: Android and Apple host tests reach it through SheetMusicAndroidJNI,
    // while WebAssembly reaches it through SheetMusicBridgeCore. Its *product* is exported
    // unconditionally too — the Swift target has no JNI and no Apple dependency, so there is
    // nothing for a platform gate to protect, and gating it stopped an Apple consumer from
    // linking the intent wire at all (see the product declaration at the top of this file).
    //
    // The `Path/` and `Intent/` subdirectories are load-bearing for the Kotlin side, not just tidiness:
    // wirelet's Gradle codegen scans exactly one directory per source set, and `:SheetMusicAudioAndroid`
    // scans `Path/` to emit the ScoreItemID / NoteID / StaffAddress / ClefAnchor codecs its playback engine
    // needs. Adding an `@WireFormat` type to `Path/` therefore emits a Kotlin codec into
    // `io.github.jiyimeta.sheetmusic.audio.serialization` that expects a hand-written model class of the same
    // name; put anything the audio module does not need in `Intent/`.
    .target(
        name: "SheetMusicEditWire",
        dependencies: [
            "SheetMusicCore",
            "SheetMusicFoundation",
            .product(name: "Wirelet", package: "swift-wirelet"),
        ],
        swiftSettings: [
            .swiftLanguageMode(.v5),
        ],
    ),
    // The platform-neutral half of what SheetMusicAndroidJNI used to be: the layout and
    // draw-program bridge, the handle tables, the SMuFL metrics table and the wire codecs.
    // Split out so a WebAssembly bridge reuses this implementation instead of growing a
    // second one beside it.
    //
    // The `native*` entry points cannot live here. swift-java's jextract scans exactly one
    // directory — `--input-swift <the target's own source dir>`, JExtractSwiftPlugin.swift:72 —
    // and its `--depends-on` flag resolves types from dependency modules rather than
    // generating entry points from them. So the entry points keep their residency in
    // SheetMusicAndroidJNI and everything they call lives here.
    //
    // Deliberately depends on neither SheetMusicPDF nor SwiftJava: PDF has no wasm shape and is
    // still on the Foundation umbrella, and SwiftJava does not cross-compile to WASI. Keeping
    // both out is what makes this target buildable for wasm at all — see `Scripts/wasm-size.sh`
    // and docs/development/webassembly.md's "Size gates". SheetMusicEditWire is fine by contrast: it has
    // built for wasm since Wirelet 0.4.1, and on Android it is already linked into this same
    // `.so` through SheetMusicAndroidJNI, so naming it here adds no second image.
    .target(
        name: "SheetMusicBridgeCore",
        dependencies: [
            "SheetMusicCore",
            "SheetMusicFoundation",
            "SheetMusicLayout",
            "SheetMusicMIDI",
            "SheetMusicMSCX",
            "SheetMusicMusicXML",
            "SheetMusicAudioCore",
            "SheetMusicEditWire",
            "SheetMusicLoader",
            .product(name: "Wirelet", package: "swift-wirelet"),
        ],
        swiftSettings: [
            .swiftLanguageMode(.v5),
        ],
    ),
    // Moved out of SheetMusicRenderWindows, which never needed Direct2D for them: the layout cut into pages, in the
    // bridge's draw-program commands (folino spec 2026-10-05-windows-phase4-import-export-pdf-design §6).
    .target(
        name: "SheetMusicPages",
        dependencies: ["SheetMusicBridgeCore", "SheetMusicCore", "SheetMusicFoundation", "SheetMusicLayout"],
    ),
    // A PDF of a score's pages, written in Swift: the fonts embedded whole, each page's draw-program commands as a
    // content stream. Portable — Windows exports with it, and Android can in place of its Kotlin walk.
    .target(
        name: "SheetMusicPDFWriter",
        dependencies: [
            "SheetMusicPages", "SheetMusicBridgeCore", "SheetMusicCore", "SheetMusicFoundation", "SheetMusicLayout",
            "SheetMusicPDFSyntax",
        ],
        // The standard security handler's primitives on Windows (`WindowsCryptoPrimitives`): CNG, in bcrypt.dll.
        linkerSettings: [.linkedLibrary("bcrypt", .when(platforms: [.windows]))],
    ),
    .testTarget(
        name: "SheetMusicAudioCoreTests",
        dependencies: ["SheetMusicAudioCore", "SheetMusicCore"],
    ),
]

// The pages' and the PDF writer's tests read files of this repository through `#filePath` — the metrics table, and
// the bundled fonts from `Sources/SheetMusicRenderWindows/Resources` — which a WASI test host cannot reach, so they
// stay out of the wasm shape (`swift package … js test` builds every declared test target). The writer's read its
// output back through `SheetMusicPDF`'s Swift reader.
if !isWasm {
    targets += [
        .testTarget(
            name: "SheetMusicPagesTests",
            dependencies: ["SheetMusicPages", "SheetMusicBridgeCore", "SheetMusicCore", "SheetMusicLayout"],
        ),
        .testTarget(
            name: "SheetMusicPDFWriterTests",
            dependencies: [
                "SheetMusicPDFWriter", "SheetMusicBridgeCore", "SheetMusicPages", "SheetMusicPDF",
                "SheetMusicPDFSyntax",
            ],
            // Encrypted originals other generators made (`Fixtures/Encrypted/README.md`), read through `#filePath`.
            exclude: ["Fixtures"],
        ),
        // The two readings of malformed syntax the PDF readers share, and the name bytes both keep.
        .testTarget(name: "SheetMusicPDFSyntaxTests", dependencies: ["SheetMusicPDFSyntax"]),
    ]
}

// `SheetMusicAudioCoreTests` above cross-builds for WebAssembly as it stands —
// its only dependencies are AudioCore and Core, both portable. The wasm
// `SheetMusicTests` shape below uses the Android dependency list minus
// SheetMusicAndroidJNI and the explicit Wirelet dependency; non-portable test
// files are excluded by the named test-support guards.
if isWasm {
    let sheetMusicTestsSwiftSettings: [SwiftSetting] = [
        .define("SHEET_MUSIC_HAS_PREOPENED_TEST_RESOURCES"),
    ]

    targets += [
        .testTarget(
            name: "SheetMusicWasmBridgeTests",
            dependencies: [
                "SheetMusicWasmBridge",
                "SheetMusicAudioCore",
                "SheetMusicBridgeCore",
                "SheetMusicCore",
                "SheetMusicEditWire",
                "SheetMusicFoundation",
                "SheetMusicLayout",
                "SheetMusicMIDI",
                "SheetMusicMSCX",
            ],
            path: "Tests/SheetMusicWasmBridgeTests",
            linkerSettings: wasmStackLinkerSettings,
        ),
        .testTarget(
            name: "SheetMusicTests",
            dependencies: [
                "SheetMusic",
                "SheetMusicCore",
                "SheetMusicMIDI",
                "SheetMusicMSCX",
                "SheetMusicMusicXML",
                "SheetMusicLayout",
                "SheetMusicBridgeCore",
                "SheetMusicLoader",
                "SheetMusicEditWire",
                "SheetMusicAudioCore",
                "SheetMusicFoundation",
                "SheetMusicXMLTools",
                "SheetMusicZip",
                .product(name: "Wirelet", package: "swift-wirelet"),
            ],
            resources: [
                .process("Resources"),
            ],
            swiftSettings: sheetMusicTestsSwiftSettings,
            linkerSettings: wasmStackLinkerSettings,
        ),
    ]
} else {
    var sheetMusicTestsSwiftSettings: [SwiftSetting] = []

    if !isAppleFree {
        sheetMusicTestsSwiftSettings += [
            // The XML differential oracle is Apple's Foundation `XMLParser`. Off Apple, `FoundationXML` is
            // swift-corelibs-foundation's, a different implementation that drops CDATA text and accepts
            // malformed input (measured on Windows; docs/development/webassembly.md has the WASI case).
            .define("SHEET_MUSIC_HAS_FOUNDATION_XML_REFERENCE_ORACLE"),
            .define("SHEET_MUSIC_HAS_APPLE_PLATFORM_TEST_SUPPORT"),
            // JNI bridge tests currently run in the Apple-host SheetMusicTests shape.
            // The Android cross-build links SheetMusicAndroidJNI to compile portable
            // callers, but it does not execute the Swift JNI test files there.
            .define("SHEET_MUSIC_HAS_ANDROID_JNI_TEST_SUPPORT"),
        ]
    }

    // The untracked PDF spike harnesses (Tests/SheetMusicTests/PDF*SpikeTests.swift,
    // excluded via .git/info/exclude) wrap their bodies in `#if SM_PDF_SPIKE`. They
    // read a private corpus from the local disk and are measurement probes, not
    // gates — and because SwiftPM compiles every file under Tests/ regardless of
    // git, an API drift in an un-updated spike file used to break `swift test` for
    // everyone. Opt in explicitly when running them:
    //   SWIFT_SHEET_MUSIC_PDF_SPIKE=1 swift test --filter PDFCorpus
    if ProcessInfo.processInfo.environment["SWIFT_SHEET_MUSIC_PDF_SPIKE"] == "1" {
        sheetMusicTestsSwiftSettings += [
            .define("SM_PDF_SPIKE"),
        ]
    }

    // The OMR evaluation harnesses (MSCZGroundTruthEvalHarness, OMRDetectorEvalHarness) need the LIBRARIES optimized —
    // a debug importer reads a scan page in ~35 s — but not this test module. `swift test -c release` otherwise
    // compiles all of SheetMusicTests as one -O whole-module job: one compiler process, ~90 min and 12-13 GB on a
    // MacBook Air (measured 2026-12-19). This compiles the test module unoptimized and file by file instead, leaving
    // every library target as release builds it. Opt in only for an evaluation run, and pass the same env to every
    // `swift test` against that build tree, or the next run rebuilds the test module:
    //   SWIFT_SHEET_MUSIC_FAST_TEST_MODULE=1 swift test -c release -debug-info-format none --filter …EvalHarness
    // Env-gated like the spike above, so a consumer resolving this package by version never sees `.unsafeFlags`.
    if ProcessInfo.processInfo.environment["SWIFT_SHEET_MUSIC_FAST_TEST_MODULE"] == "1" {
        sheetMusicTestsSwiftSettings += [
            .unsafeFlags(["-Onone", "-no-whole-module-optimization"], .when(configuration: .release)),
        ]
    }

    // The Apple-free test shape. The JNI bridge joins it on Android only: Windows declares no such target.
    let appleFreeTestDependencies: [Target.Dependency] = [
        "SheetMusic",
        "SheetMusicCore",
        "SheetMusicMIDI",
        "SheetMusicMSCX",
        "SheetMusicMusicXML",
        "SheetMusicLayout",
        "SheetMusicBridgeCore",
        "SheetMusicLoader",
        "SheetMusicEditWire",
        "SheetMusicAudioCore",
        .product(name: "Wirelet", package: "swift-wirelet"),
        "SheetMusicFoundation",
        "SheetMusicXMLTools",
        "SheetMusicZip",
    ] + (isAndroid ? ["SheetMusicAndroidJNI", "SheetMusicAudioSwiftySynthCore"] : [])

    targets += [
        .testTarget(
            name: "SheetMusicTests",
            dependencies: isAppleFree ? appleFreeTestDependencies : [
                "SheetMusic",
                "SheetMusicCore",
                "SheetMusicMIDI",
                "SheetMusicMSCX",
                "SheetMusicMusicXML",
                "SheetMusicLayout",
                "SheetMusicAndroidJNI",
                "SheetMusicBridgeCore",
                "SheetMusicLoader",
                "SheetMusicEditWire",
                "SheetMusicLayoutApple",
                "SheetMusicUI",
                "SheetMusicAudio",
                .product(name: "SwiftySynth", package: "swiftysynth"),
                "SheetMusicAudioSwiftySynth",
                "SheetMusicAudioSwiftySynthCore",
                "SheetMusicAudioSignalsmith",
                "SheetMusicPDF",
                "SheetMusicOMRModel",
                .product(name: "Wirelet", package: "swift-wirelet"),
                "SheetMusicFoundation",
                "SheetMusicXMLTools",
                "SheetMusicZip",
            ],
            resources: [
                .process("Resources"),
            ],
            swiftSettings: sheetMusicTestsSwiftSettings,
        ),
    ]
}

if !isAppleFree {
    products += [
        .library(name: "SheetMusicLayoutApple", targets: ["SheetMusicLayoutApple"]),
        .library(name: "SheetMusicUI", targets: ["SheetMusicUI"]),
        .library(name: "SheetMusicAudio", targets: ["SheetMusicAudio"]),
        .library(name: "SheetMusicAudioApple", targets: ["SheetMusicAudioApple"]),
        // Pure-Swift, MIT SoundFont2 playback backend (SwiftySynth). Works on
        // iOS + macOS, App-Store clean — the default stealing-free synth.
        .library(name: "SheetMusicAudioSwiftySynth", targets: ["SheetMusicAudioSwiftySynth"]),
        // `RecordingStretcherFactory.signalsmith`: tempo and transposition for recordings that keep their pitch and
        // timing. Its own product so a host that plays no recording links none of the stretcher.
        .library(name: "SheetMusicAudioSignalsmith", targets: ["SheetMusicAudioSignalsmith"]),
        // Separately linkable so only a consumer that wants scanned-PDF reading carries
        // the model's ~1.1MB. SheetMusicPDF itself never depends on it.
        .library(name: "SheetMusicOMRModel", targets: ["SheetMusicOMRModel"]),
        .executable(name: "render-previews", targets: ["RenderPreviews"]),
    ]
    targets += [
        .target(
            name: "SheetMusicLayoutApple",
            dependencies: ["SheetMusicCore", "SheetMusicLayout"],
            resources: [.process("Fonts/Resources")],
        ),
        .target(
            name: "SheetMusicUI",
            dependencies: [
                "SheetMusicCore",
                "SheetMusicLayout",
                "SheetMusicLayoutApple",
            ],
        ),
        .target(
            name: "CSequencerHostTime",
            path: "Sources/CSequencerHostTime",
        ),
        .target(
            name: "SheetMusicAudioApple",
            dependencies: [
                "SheetMusicCore",
                "SheetMusicMIDI",
                "SheetMusicAudioCore",
                "CSequencerHostTime",
            ],
        ),
        .target(
            name: "SheetMusicAudio",
            dependencies: [
                "SheetMusicAudioCore",
                "SheetMusicAudioApple",
            ],
        ),
        .target(
            name: "SheetMusicAudioSwiftySynth",
            dependencies: [
                .product(name: "SwiftySynth", package: "swiftysynth"),
                "SheetMusicCore",
                "SheetMusicMIDI",
                "SheetMusicAudioCore",
                "SheetMusicAudioApple",
                "SheetMusicAudioSwiftySynthCore",
            ],
        ),
        .target(
            name: "SheetMusicOMRModel",
            dependencies: ["SheetMusicPDF", "SheetMusicCore"],
            resources: [
                // .copy, NOT .process: the model is ALREADY compiled (Training/model/export.py
                // runs coremlcompiler). SwiftPM has no Core ML build rule of its own, and
                // `.process` behaves differently under Xcode's build system than under plain
                // `swift build` — .copy makes the bundle layout identical under both.
                .copy("Resources/model.mlmodelc"),
                .copy("Resources/model.json"),
            ],
        ),
        .executableTarget(
            name: "RenderPreviews",
            dependencies: [
                "SheetMusic",
                "SheetMusicLayout",
                "SheetMusicLayoutApple",
                "SheetMusicUI",
                "SheetMusicPDF",
                "SheetMusicOMRModel",
                // `DrawProgramParity` walks the draw-program stream the Android / web renderers consume and
                // compares it against the Apple renderer on the same layout.
                "SheetMusicBridgeCore",
            ],
        ),
    ]
    // Apple-only by construction, so it is left out of the wasm shape for the
    // same reason `SheetMusicTests` is: `swift package … js test` builds every
    // declared test target, and one that cannot cross-compile fails the run
    // before the portable suites get to speak.
    if !isWasm {
        targets += [
            .testTarget(
                name: "SheetMusicAudioAppleTests",
                dependencies: [
                    "SheetMusicAudioApple",
                    "SheetMusicAudioCore",
                    "SheetMusicCore",
                    "SheetMusicMIDI",
                ],
            ),
            // Build-time generators for the WebAssembly package's assets. Not
            // products: their output is committed, so a consumer never builds
            // them, and they are macOS-only because that is where CoreText is —
            // which is the whole reason the metrics table is generated rather
            // than measured in the browser. See Tools/GenFontMetrics.
            .executableTarget(
                name: "GenFontMetrics",
                dependencies: ["SheetMusicLayout", "SheetMusicLayoutApple"],
                path: "Tools/GenFontMetrics",
            ),
            // The fixtures Web/sheet-music-web/test reads: a draw program
            // carrying every opcode, a small score, and what the Apple build
            // computes for it. Generated rather than typed, because the point is
            // that the two builds agree.
            .executableTarget(
                name: "GenWebFixtures",
                dependencies: [
                    "SheetMusicAudioCore",
                    "SheetMusicBridgeCore",
                    "SheetMusicCore",
                    "SheetMusicLayout",
                    "SheetMusicLayoutApple",
                    "SheetMusicMIDI",
                    "SheetMusicMSCX",
                ],
                path: "Tools/GenWebFixtures",
            ),
        ]
    }
}

// Signalsmith Stretch (MIT) and the FFT it uses, header-only C++ vendored with a C shim
// (`Sources/CSignalsmithStretch/VENDORED.md`). Only `SheetMusicAudioSignalsmith` imports it; everything else sees
// `RecordingStretcher`. Apple, Android and Windows all read recordings through it: on Apple the FFT is Accelerate's
// vDSP, on Android and Windows Signalsmith Linear's own C++ FFT, which `fft.h` falls back to when no platform FFT is
// defined. Both settings are platform conditions rather than `unsafeFlags`, which would stop a host from resolving this
// package by version — so there is no optimization flag either, and a Debug build runs the stretcher unoptimized.
// Declared in the wasm shape as it always was — the Apple products there name it — though nothing in the wasm graph
// builds it.
do {
    let applePlatforms: [Platform] = [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .macCatalyst]
    targets += [
        .target(
            name: "CSignalsmithStretch",
            path: "Sources/CSignalsmithStretch",
            exclude: [
                "VENDORED.md",
                "signalsmith-stretch/LICENSE.txt",
                "signalsmith-linear/LICENSE.txt",
            ],
            cxxSettings: [
                .define("SIGNALSMITH_USE_ACCELERATE", .when(platforms: applePlatforms)),
                .headerSearchPath("."),
            ],
            linkerSettings: [.linkedFramework("Accelerate", .when(platforms: applePlatforms))],
        ),
        .target(
            name: "SheetMusicAudioSignalsmith",
            dependencies: ["SheetMusicAudioCore", "CSignalsmithStretch"],
        ),
    ]
}

// Declared off wasm and off Windows. Apple keeps it because SheetMusicTests exercises the bridge on the Apple host;
// Windows has no JVM to bridge to, and declaring it there would make SwiftPM build swift-java's plugin tooling for
// every root build of this package (measured 2026-09-29: ~480 extra compile steps on a two-core machine).
if !isWasm, !isWindows {
    targets += [
        .target(
            name: "SheetMusicAndroidJNI",
            dependencies: [
                "SheetMusicBridgeCore",
                "SheetMusicCore",
                "SheetMusicPDF",
                "SheetMusicMSCX",
                "SheetMusicMusicXML",
                "SheetMusicLayout",
                "SheetMusicMIDI",
                "SheetMusicAudioCore",
                "SheetMusicAudioSwiftySynthCore",
                // Recordings away from 100 % are read through Signalsmith Stretch (`RecordingBridge.swift`).
                "SheetMusicAudioSignalsmith",
                "SheetMusicEditWire",
                .product(name: "SwiftySynth", package: "swiftysynth"),
                .product(name: "Wirelet", package: "swift-wirelet"),
                .product(name: "SwiftJava", package: "swift-java"),
            ] + (isAndroid ? ["CJNI"] : []),
            exclude: [
                "swift-java.config",
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ],
            linkerSettings: jniExportLinkerSettings,
            plugins: [
                .plugin(name: "JExtractSwiftPlugin", package: "swift-java"),
            ],
        ),
    ]
}

// What the SwiftySynth backends share: the synth voicings and the choke hook the Apple backend and Android both build
// with, the SoundFont cache, and the lockable host objects Android's Kotlin engine drives through JNI. Not portable in
// the wasm sense — SwiftySynth imports the Foundation umbrella — and nothing in the wasm graph reaches it; declared
// there anyway because the Apple-only targets that depend on it are declared in that manifest shape too. On Windows
// too: the Windows engine moves onto it (cymbal choke design, phase 4; folino spec 2026-11-04-windows-swiftysynth).
targets += [
    .target(
        name: "SheetMusicAudioSwiftySynthCore",
        dependencies: [
            .product(name: "SwiftySynth", package: "swiftysynth"),
            "SheetMusicAudioCore",
            "SheetMusicFoundation",
            "SheetMusicMIDI",
        ],
    ),
]

if isAndroid {
    products += [
        .library(
            name: "SheetMusicAndroidJNI",
            type: .dynamic,
            targets: ["SheetMusicAndroidJNI"],
        ),
    ]
    targets += [
        .target(
            name: "CJNI",
            path: "Sources/CJNI",
            publicHeadersPath: ".",
        ),
    ]
}

// Playback on Windows: SwiftySynth renders and schedules (`HostedSynth`, as on Android), WASAPI plays, and the cursor
// follows the score sequence's tick. Declared on Windows only. Nothing outside the package is linked for the synth.
if isWindows {
    products += [
        .library(name: "SheetMusicAudioWindows", targets: ["SheetMusicAudioWindows"]),
    ]
    targets += [
        .target(
            name: "CWASAPI",
            path: "Sources/CWASAPI",
            linkerSettings: [
                .linkedLibrary("ole32"),
                .linkedLibrary("avrt"),
            ],
        ),
        // Media Foundation's AAC encoder, for the audio export, and its H.264 + AAC MP4 writer, for a host's score
        // video (`MP4VideoWriter`). Only COM, `mfuuid` and `strmiids` (GUID data, no DLL; the latter for
        // IID_ICodecAPI, the encoder's rate control) are linked: mfplat and mfreadwrite are loaded at run time, so a
        // Windows without them still starts (see the header).
        .target(
            name: "CMediaFoundation",
            path: "Sources/CMediaFoundation",
            linkerSettings: [
                .linkedLibrary("ole32"),
                .linkedLibrary("mfuuid"),
                .linkedLibrary("strmiids"),
            ],
        ),
        .target(
            name: "SheetMusicAudioWindows",
            dependencies: [
                .product(name: "SwiftySynth", package: "swiftysynth"),
                "CMediaFoundation",
                "CWASAPI",
                "SheetMusicAudioCore",
                // Recordings away from 100 % or transposed are read through Signalsmith Stretch.
                "SheetMusicAudioSignalsmith",
                "SheetMusicAudioSwiftySynthCore",
                "SheetMusicBridgeCore",
                "SheetMusicCore",
                "SheetMusicMIDI",
            ],
        ),
        // The export's length, errors and containers (`exportAudioFile`), which need no SoundFont and no device — a
        // synth without one renders silence of the right length. Windows only, like the module. What the SoundFont
        // sounds like in a file is the playback probe's `export` scenario. Its scores are SheetMusicTests' fixtures,
        // read through `#filePath`.
        .testTarget(
            name: "SheetMusicAudioWindowsTests",
            dependencies: [
                "SheetMusicAudioWindows", "SheetMusicAudioCore", "SheetMusicAudioSignalsmith", "SheetMusicCore",
                "SheetMusicLoader",
                // The MP4 writer's BGRA to NV12 converter, held to its reference byte for byte (NV12ConversionTests).
                "CMediaFoundation",
            ],
        ),
    ]

    // Drawing the draw program on Windows: Direct2D + DirectWrite behind a C API (the WinSDK module has neither
    // header, and DirectWrite has no C interface), and the walk `DrawProgramCGRenderer` does on the Mac over it.
    products += [
        .library(name: "SheetMusicRenderWindows", targets: ["SheetMusicRenderWindows"]),
    ]
    targets += [
        .target(
            name: "CDirect2D",
            path: "Sources/CDirect2D",
            linkerSettings: [
                .linkedLibrary("d3d11"),
                .linkedLibrary("dxgi"),
                .linkedLibrary("d2d1"),
                .linkedLibrary("dwrite"),
                .linkedLibrary("windowscodecs"),
                .linkedLibrary("ole32"),
                .linkedLibrary("uuid"),
                // PDF pages: `PdfCreateRenderer` (the Direct2D interop) and the WinRT activation that loads a document.
                .linkedLibrary("windows.data.pdf"),
                .linkedLibrary("runtimeobject"),
            ],
        ),
        .target(
            name: "SheetMusicRenderWindows",
            // SheetMusicCore and SheetMusicLayout: the public API speaks their types (`Score`, `LayoutDocument`, the
            // layout policies), and `WindowsFontMetricsProvider` is a `FontMetricsProvider`. SheetMusicBridgeCore is
            // not a product, so none of its types may appear in a public signature here.
            // SheetMusicPDFWriter: `ScorePDFFonts.windows()`, the screen's faces for a PDF of the score.
            dependencies: [
                "CDirect2D", "SheetMusicBridgeCore", "SheetMusicCore", "SheetMusicLayout", "SheetMusicPages",
                "SheetMusicPDFWriter",
            ],
            // The five faces the walker draws with and the metrics table the layout measures them by, with the fonts'
            // licenses (`BundledResources.swift`). `.copy` of the folder rather than `.process`: nothing here has a
            // build rule, and `.copy` keeps the folder and every file name verbatim — `Resources/Bravura.otf` in the
            // bundle — where `.process` flattens it. `SheetMusicTests`' `WindowsBundledResourcesTests` pins each copy
            // to its source in this repository.
            resources: [.copy("Resources")],
        ),
        // The onscreen renderer's pure geometry (tiles, the cache's eviction, a PDF page's part), measured-equals-drawn
        // for the system face (`LabelAnchorTests`), and the PDF pages. Windows only, like the module.
        .testTarget(
            name: "SheetMusicRenderWindowsTests",
            dependencies: [
                "SheetMusicRenderWindows", "SheetMusicBridgeCore", "SheetMusicCore", "SheetMusicLayout",
                "SheetMusicPages", "SheetMusicPDFWriter",
            ],
        ),
    ]

    // The Windows gate's probes: scripted playback checks, and the onscreen renderer's frame budget and parity.
    if wantsWindowsProbes {
        products += [
            .executable(name: "windows-playback-probe", targets: ["WindowsPlaybackProbe"]),
            .executable(name: "windows-render-probe", targets: ["WindowsRenderProbe"]),
        ]
        targets += [
            .executableTarget(
                name: "WindowsPlaybackProbe",
                dependencies: [
                    "SheetMusicAudioWindows", "SheetMusicAudioCore", "SheetMusicCore", "SheetMusicLoader",
                    "SheetMusicMIDI",
                ],
            ),
            .executableTarget(
                name: "WindowsRenderProbe",
                dependencies: ["SheetMusicRenderWindows", "SheetMusicBridgeCore", "SheetMusicPDFWriter"],
            ),
        ]
    }
}

if vendorsZlib {
    targets += [
        // Vendored zlib 1.3.1, raw-DEFLATE subset — see Sources/zlib/README.md.
        // Lowercase on purpose: the module name has to match the system
        // module Linux and Android provide, or DeflateZLib.swift would need
        // a per-platform import alias.
        .target(
            name: "zlib",
            path: "Sources/zlib",
            exclude: ["LICENSE", "README.md"],
            cSettings: [
                // The gzip wrapper inside deflate.c / inflate.c is
                // unreachable here — this package only ever asks for raw
                // DEFLATE (windowBits = -15) — and the gz* file-I/O
                // translation units are not vendored at all.
                .define("NO_GZIP"),
            ],
        ),
    ]
}

if isWasm {
    products += [
        .executable(name: "sheet-music-wasm", targets: ["SheetMusicWasmEntry"]),
    ]
    targets += [
        // The `@JS` entry points. A library rather than the executable because
        // BridgeJS scans only the target it is attached to — the same residency
        // rule jextract imposes on `SheetMusicAndroidJNI` — and keeping them in
        // a library lets `WasmSizeProbe` link them so the size gate measures
        // them. The thunks reach the executable's export section without being
        // referenced from it; the library archive does not, which is what
        // `SheetMusicWasmEntry/main.swift`'s one call is for.
        .target(
            name: "SheetMusicWasmBridge",
            dependencies: [
                "SheetMusicAudioCore",
                "SheetMusicBridgeCore",
                "SheetMusicCore",
                "SheetMusicEditWire",
                "SheetMusicFoundation",
                "SheetMusicLayout",
                "SheetMusicMIDI",
                .product(name: "JavaScriptKit", package: "JavaScriptKit"),
            ],
            path: "Sources/SheetMusicWasmBridge",
            swiftSettings: [.enableExperimentalFeature("Extern")],
            plugins: [.plugin(name: "BridgeJS", package: "JavaScriptKit")],
        ),
        .executableTarget(
            name: "SheetMusicWasmEntry",
            dependencies: ["SheetMusicWasmBridge"],
            path: "Sources/SheetMusicWasmEntry",
            // The shipping artifact needs this more than the tests do: `applyEditIntentBytes` decodes bytes the
            // browser hands it, on this same shadow stack.
            linkerSettings: wasmStackLinkerSettings,
        ),
        .executableTarget(
            name: "WasmSizeProbe",
            dependencies: [
                "SheetMusicCore",
                "SheetMusicLayout",
                "SheetMusicMIDI",
                "SheetMusicMSCX",
                "SheetMusicEditWire",
                "SheetMusicBridgeCore",
                "SheetMusicWasmBridge",
            ],
            path: "Sources/WasmSizeProbe",
            // Same flags as the shipping entry point, so what the size gate measures is what ships.
            linkerSettings: wasmStackLinkerSettings,
        ),
        // Run natively and under a wasm host to compare the parse of the
        // same file; see Sources/WasmParityProbe/main.swift.
        .executableTarget(
            name: "WasmParityProbe",
            dependencies: [
                "SheetMusicCore",
                "SheetMusicFoundation",
                "SheetMusicMSCX",
            ],
            path: "Sources/WasmParityProbe",
            linkerSettings: wasmStackLinkerSettings,
        ),
    ]
}

let packageDependencies: [Package.Dependency] = [
    .package(url: "https://github.com/swiftlang/swift-java.git", exact: "0.4.0"),
    // swift-java 0.4.0's SwiftJavaTool is written against swift-subprocess 0.4.x
    // (`OutputProtocol.standardOutput` / `ErrorOutputProtocol.standardError`).
    // swift-subprocess 0.5.0 removed those static members, which breaks the
    // jextract tool's compile under the swift-6.3.2 toolchain. Pin to 0.4.0 — the
    // last release where that API still exists — so JExtractSwiftPlugin builds.
    // Aligns with Folino's swift-java pin so a single swiftkit-core satisfies both.
    .package(url: "https://github.com/swiftlang/swift-subprocess.git", exact: "0.4.0"),
    // 0.4.1 imports FoundationEssentials where it exists. Before it, the
    // umbrella arrived through this package and cost ~10 MB brotli in any
    // WebAssembly graph containing SheetMusicAudioCore or
    // SheetMusicEditWire — see docs/development/webassembly.md ("Size gates").
    .package(
        url: "https://github.com/jiyimeta/swift-wirelet.git",
        exact: "0.5.0",
    ),
    .package(
        url: "https://github.com/jiyimeta/swiftysynth.git",
        exact: "0.4.2",
    ),
    // Declared unconditionally on purpose. A wasm-only dependency changes
    // `Package.resolved`'s `originHash`, so the file's contents would depend on
    // which manifest shape ran last. Apple and Android never link this, so the
    // only cost is one fetch. `exact:` for the same reason Wirelet is pinned
    // exactly: one `import Foundation` upstream is worth ~10 MB brotli here.
    .package(
        url: "https://github.com/swiftwasm/JavaScriptKit.git",
        exact: "0.57.1",
    ),
]

let package = Package(
    name: "swift-sheet-music",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
        .tvOS(.v17),
        .watchOS(.v10),
    ],
    products: products,
    dependencies: packageDependencies,
    targets: targets,
)
