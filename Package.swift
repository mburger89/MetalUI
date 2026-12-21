// swift-tools-version: 6.4
import PackageDescription

// Targets that import no Apple framework come first and are declared on every
// platform, so `swift build` and `swift test` work on Linux and Windows
// (roadmap item 5, ruling PC-A). Everything that needs AppKit, CoreText or
// Metal — including the portable text oracles, which compare against
// CoreText — is declared only on macOS, below.
var products: [Product] = [
        // Platform-free per-frame data (ruling PS-A), for backends outside this
        // package; first consumer: Backends/SDL.
        .library(name: "MetalUIScene", targets: ["MetalUIScene"]),
        // FreeType glyph rasterizer (ruling FT-B), for non-Apple backends.
        .library(name: "MetalUIFreeType", targets: ["MetalUIFreeType"]),
        // HarfBuzz shaper (ruling SH-B), for non-Apple text.
        .library(name: "MetalUIHarfBuzz", targets: ["MetalUIHarfBuzz"]),
        // The portable text pipeline (ruling PT-A).
        .library(name: "MetalUIPortableText", targets: ["MetalUIPortableText"]),
        // The platform's installed fonts as a PortableFontResolver (SF-A).
        .library(name: "MetalUISystemFonts", targets: ["MetalUISystemFonts"]),
        // The text seam (ruling TS-A).
        .library(name: "MetalUITextSystem", targets: ["MetalUITextSystem"]),
        // The platform protocols, for platforms outside this package
        // (Backends/SDL; ruling RS-A).
        .library(name: "MetalUIPlatform", targets: ["MetalUIPlatform"]),
        .library(name: "MetalUICore", targets: ["MetalUICore"]),
        // The text buffer behind a code view: a rope with snapshots, an edit
        // stream, undo and a find engine (ruling CV-A). Imports only
        // Observation, so an app can depend on it without any UI.
        .library(name: "MetalUICodeBuffer", targets: ["MetalUICodeBuffer"]),
        // The block-level Markdown parser behind a chat transcript: CommonMark
        // block structure plus GFM tables, with a streaming append (ruling
        // BM-A). Imports nothing, so an app can parse without any UI.
        .library(name: "MetalUIMarkdown", targets: ["MetalUIMarkdown"]),
        // The terminal emulator (ruling TRM-A): parser, compact grid and snapshots. Imports only Foundation
        // and Dispatch, so an app can host a terminal without any UI.
        .library(name: "MetalUITerminal", targets: ["MetalUITerminal"]),
        // The terminal view's UI half (ruling TRM-A): cell metrics, the grapheme glyph cache and the synthesised
        // box, block, braille and Powerline glyphs, over MetalUI's `package` grid sink. No MetalUI product
        // depends on it.
        .library(name: "MetalUITerminalUI", targets: ["MetalUITerminalUI"]),
        // The framework itself, on every platform (ruling XP-A), and the
        // demo's content, which `Backends/SDL`'s demo draws (roadmap item 10).
        .library(name: "MetalUI", targets: ["MetalUI"]),
        .library(name: "MetalUIDemoContent", targets: ["MetalUIDemoContent"]),
        // The public test harness (ruling HT-A): a headless window over a
        // headless platform, input injection, inspection and warm frames, for
        // an app's TEST target only — production targets never depend on it.
        .library(name: "MetalUITesting", targets: ["MetalUITesting"]),
        // `metalui new <Name>`: a new application package (ruling SC-A).
        .executable(name: "metalui", targets: ["MetalUICLI"]),
        // The SDL3 backend for Linux and Windows (rulings RS-D, PX-H): compiled
        // in only when a dependent enables the `SDL` trait; without it the
        // module declares an unavailable `SDLPlatform` naming the trait.
        .library(name: "MetalUISDL", targets: ["MetalUISDL"]),
        // The backend's C API, which Backends/SDL's replay tools and tests call.
        .library(name: "SDLBridge", targets: ["SDLBridge"]),
        // An app's own SDL_GPU work — compute, storage buffers, readback, the
        // shader library — over the same trait, re-exporting the raw `CSDL`
        // module (ruling GA-B).
        .library(name: "MetalUISDLGPU", targets: ["MetalUISDLGPU"]),
        // Build-time app shaders (ruling BS-B): the HLSL-to-blobs tool and its
        // command plugin (`swift package compile-shaders`). Portable, outside
        // the `SDL` trait: compiling a shader needs shadercross, not SDL.
        .executable(name: "MetalUICompileShaders", targets: ["MetalUICompileShaders"]),
        .plugin(name: "CompileShaders", targets: ["CompileShaders"]),
        .plugin(name: "CompileShadersOnBuild", targets: ["CompileShadersOnBuild"]),
        // Run-time HLSL compute compile with no SDL (item XP-G27, rulings HX-A, HX-C): optional;
        // `MetalUI` does not depend on it, so an app that never compiles links none of it.
        .library(name: "MetalUIShaderRuntime", targets: ["MetalUIShaderRuntime"]),

]

var metalUIDependencies: [Target.Dependency] = [
    "MetalUICore", "MetalUILayout", "MetalUITextSystem", "MetalUIPlatform", "MetalUIPrimitives",
    "MetalUIPath", "MetalUICodeBuffer", "MetalUIMarkdown", "CStbImage", "MetalUIIconData",
]
#if os(macOS)
metalUIDependencies += ["MetalUIText", "MetalUIRender",
    .target(name: "MetalUIAppKit", condition: .when(platforms: [.macOS])),
    .target(name: "MetalUIUIKit", condition: .when(platforms: [.iOS]))]
#endif

var terminalUITestDependencies: [Target.Dependency] = [
    "MetalUITerminalUI", "MetalUITerminal", "MetalUICore", "MetalUIScene", "MetalUITextSystem",
    "MetalUIPortableText", "MetalUIShaderTypes", "MetalUITestSupport", "MetalUI", "MetalUIPlatform", "MetalUITesting",
    "MetalUITerminalDemo",
]
#if os(macOS)
terminalUITestDependencies += ["MetalUIText"]
#endif

/// AccessKit's static library and what it links against on each platform,
/// each only under the `AccessKit` trait (ruling PX-H item 2).
var accessKitLinkerSettings: [LinkerSetting] {
    let accessKit = "AccessKit"
    var settings: [LinkerSetting] = [.linkedLibrary("accesskit", .when(traits: [accessKit]))]
    settings += ["AppKit", "Foundation", "CoreFoundation"]
        .map { .linkedFramework($0, .when(platforms: [.macOS], traits: [accessKit])) }
    settings += ["objc", "c++"].map { .linkedLibrary($0, .when(platforms: [.macOS], traits: [accessKit])) }
    settings.append(.linkedLibrary("m", .when(platforms: [.linux], traits: [accessKit])))
    settings += ["bcrypt", "ntdll", "propsys", "runtimeobject", "uiautomationcore",
                 "userenv", "ws2_32", "ole32", "oleaut32", "user32", "advapi32"]
        .map { .linkedLibrary($0, .when(platforms: [.windows], traits: [accessKit])) }
    return settings
}

var targets: [Target] = [
        // Test-support only: the single copy of the `swiftc -typecheck` machinery
        // that the negative type-system guards shell out to (ruling EP-1). It is
        // in **no product** and is **not** one of spec §3.1's seven layering
        // targets. The ten non-test targets *here* are MetalUICore,
        // MetalUILayout, MetalUIScene, MetalUIText, MetalUIShaderTypes,
        // MetalUIRender, MetalUIPlatform, MetalUI, MetalUIDemoContent and
        // MetalUIDemo — which is not §3.1's list:
        // that one has seven, excluding MetalUIDemo, which is an executable
        // rather than a layer. **The two counts used to agree and no longer do**
        // — M2 Task 1 landed MetalUIText, which was the coincidence's expiry
        // date. Do not reconcile one list to the other; see CLAUDE.md's Build
        // section.
        .target(name: "MetalUITestSupport", path: "Tests/MetalUITestSupport"),

        .target(name: "MetalUICore"),
        .testTarget(
            name: "MetalUICoreTests",
            dependencies: ["MetalUICore", "MetalUITestSupport"]
        ),

        .target(name: "MetalUILayout", dependencies: ["MetalUICore"]),
        .testTarget(
            name: "MetalUILayoutTests",
            dependencies: ["MetalUILayout", "MetalUITestSupport"]
        ),

        // Font resolution, shaping, metrics and (from Task 5) glyph
        // rasterization and atlas packing. **Imports no Metal** — spec §3.1 of
        // the M2 text design: this project verifies headlessly, and a packer
        // reachable only behind a Metal device is a packer with no CI.
        // `MetalUILayout` deliberately does NOT depend on this: the engine never
        // learns what text is, it calls a `MeasureFunction`.
        //
        // The `MetalUICore` edge is declared by the plan and, as of Task 1, is
        // **imported by nothing** — font resolution needs only CoreText. It is
        // an unused edge rather than an unused API, so it changes no call site;
        // delete it if the milestone ends without one.
        // What a GPU backend consumes per frame — the scene and the glyph atlas
        // — with no Apple framework import, so it builds on Linux and Windows
        // (ruling PS-A). Re-exported by MetalUIText and MetalUIRender (PS-B).
        .target(name: "MetalUIScene", dependencies: ["MetalUIShaderTypes"]),

        // HarfBuzz 14.5.0, vendored (ruling SH-A; Sources/CHarfBuzz/VENDORED.md).
        // Only the amalgamation compiles; it #includes the rest of src/. No
        // optional backend (no FreeType, ICU, GLib, CoreText): HarfBuzz reads
        // the font's own tables.
        .target(
            name: "CHarfBuzz",
            exclude: ["COPYING", "VENDORED.md"],
            sources: ["src/harfbuzz.cc"],
            // The UCRT marks `getenv` deprecated (hb-face.cc, hb-font.cc,
            // hb-shaper.cc); quieted on Windows by a define, the source untouched.
            // MSVC 14.52's STL (windows-latest image 20261116 on) demands Clang 22 and
            // Swift 6.4.0 ships Clang 21 (STL1000); the define lets them meet. Drop it
            // once Swift ships Clang 22.
            cxxSettings: [.define("_CRT_SECURE_NO_WARNINGS", .when(platforms: [.windows])),
                          .define("_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH", .when(platforms: [.windows]))]
        ),

        // libunibreak 8.0, vendored (ruling LB-A; Sources/CUnibreak/VENDORED.md):
        // UAX #14 line breaking only. The two *data.c files are #included by
        // the sources, not compiled on their own.
        .target(
            name: "CUnibreak",
            exclude: ["LICENCE", "VENDORED.md", "src/linebreakauxdata.c",
                      "src/eastasianwidthdata.c"],
            sources: ["src"]
        ),

        // FreeType 2.14.3, vendored (ruling FT-A; Sources/CFreeType/VENDORED.md).
        // Only the per-module amalgamation files compile; each #includes the
        // rest of its module.
        // SheenBidi 3.0.0, vendored (ruling BD-A; Sources/CSheenBidi/VENDORED.md):
        // UAX #9 and script runs. Upstream's unity build: one file, which
        // #includes the rest.
        .target(
            name: "CSheenBidi",
            exclude: ["LICENSE", "VENDORED.md"],
            sources: ["Source/SheenBidi.c"],
            publicHeadersPath: "Headers",
            cSettings: [.define("SB_CONFIG_UNITY"), .headerSearchPath("Source")]
        ),

        .target(
            name: "CFreeType",
            exclude: ["LICENSE.TXT", "FTL.TXT", "VENDORED.md"],
            sources: [
                "src/base/ftbase.c", "src/base/ftinit.c", "src/base/ftsystem.c",
                "src/base/ftdebug.c", "src/base/ftbbox.c", "src/base/ftbitmap.c",
                "src/base/ftmm.c",
                "src/sfnt/sfnt.c", "src/truetype/truetype.c", "src/cff/cff.c",
                "src/psaux/psaux.c", "src/psnames/psnames.c", "src/smooth/smooth.c",
            ],
            // No unsafeFlags: SwiftPM refuses them in any package depended on
            // by URL. The one warning the default build system raises in
            // FreeType is silenced in its ftoption.h instead (VENDORED.md).
            // The UCRT marks `getenv` deprecated (ftinit.c); a define, not an
            // edit of the vendored source, quiets it on Windows only.
            cSettings: [.define("FT2_BUILD_LIBRARY"),
                        .define("_CRT_SECURE_NO_WARNINGS", .when(platforms: [.windows]))]
        ),

        // String -> MUIGlyphs + atlas coverage with no Apple framework
        // (rulings PT-A, PT-D): HarfBuzz shapes, FreeType rasterizes.
        .target(name: "MetalUIPortableText",
                dependencies: ["MetalUIScene", "MetalUIHarfBuzz", "MetalUIFreeType",
                               "CUnibreak", "MetalUITextSystem", "CSheenBidi"]),

        // Installed fonts, discovered and registered lazily (rulings SF-A…SF-D).
        // The one portable text target with a file system: imports Foundation
        // (swift-corelibs-foundation off Apple), MetalUIFreeType,
        // MetalUIPortableText and MetalUITextSystem (`FontDesign`, SG-C).
        .target(name: "MetalUISystemFonts", dependencies: ["MetalUIPortableText", "MetalUIFreeType", "MetalUITextSystem"]),
        .testTarget(name: "MetalUISystemFontsTests", dependencies: ["MetalUISystemFonts", "MetalUITextSystem"]),

        // Shaping with no Apple framework (rulings SH-B, SH-K): imports only
        // CHarfBuzz. One run: no line breaking, bidi, itemization or fallback.
        .target(name: "MetalUIHarfBuzz", dependencies: ["CHarfBuzz"]),

        // Glyph rasterization with no Apple framework (rulings FT-B, FT-K):
        // imports only MetalUIScene and CFreeType.
        .target(name: "MetalUIFreeType", dependencies: ["MetalUIScene", "CFreeType"]),

        // Paths, strokes, coverage, blur and alpha compositing on the CPU
        // (ruling GX-B). Imports NOTHING — no Foundation, no MetalUICore — so
        // its bytes are the same on every platform (`package` API only).
        .target(name: "MetalUIPath"),
        .testTarget(name: "MetalUIPathTests", dependencies: ["MetalUIPath"]),

        // The code view's text buffer (ruling CV-A): a copy-on-write rope over
        // UTF-8 chunks, an edit stream, undo, selections and a find engine.
        // Imports only Observation (no Foundation, no MetalUICore); portable.
        .target(name: "MetalUICodeBuffer"),
        .testTarget(name: "MetalUICodeBufferTests", dependencies: ["MetalUICodeBuffer", "MetalUITestSupport"]),

        // Block Markdown (ruling BM-A): CommonMark block structure and GFM
        // tables over UTF-8 bytes, with an append that re-parses only the last
        // top-level block. Imports NOTHING (no Foundation, no MetalUICore);
        // portable. Inline content stays a String for MetalUI's inline parser.
        .target(name: "MetalUIMarkdown"),
        .testTarget(name: "MetalUIMarkdownTests", dependencies: ["MetalUIMarkdown"]),

        // The terminal emulator core (ruling TRM-A) and the POSIX pty (TRM-K): in-house VT parser, compact rows
        // and scrollback ring, `PseudoTerminal` over the `CPseudoTerminal` shim. Foundation and Dispatch only;
        // portable, outside the `SDL` trait (PC-A). No MetalUI product depends on it.
        .target(name: "CPseudoTerminal"),
        .target(name: "MetalUITerminal", dependencies: ["CPseudoTerminal"]),
        .testTarget(name: "MetalUITerminalTests", dependencies: ["MetalUITerminal", "MetalUITestSupport"],
                    exclude: ["Fixtures"]),   // read from disk via #filePath (FixtureTests.swift)

        // The C structs shared with the shaders; MetalUIScene imports them.
        .target(name: "MetalUIShaderTypes"),

        // The seam `Text` measures and draws through (ruling TS-A): one
        // protocol, a CoreText implementation in MetalUIText and a portable
        // one in MetalUIPortableText. Imports only MetalUIScene.
        .target(name: "MetalUITextSystem", dependencies: ["MetalUIScene"]),

        // The platform protocols — windows, input, accessibility, and the
        // `WindowRenderer` a window draws with (ruling RS-A). Portable: the
        // AppKit implementation is `MetalUIAppKit`, the SDL one `Backends/SDL`.
        .target(name: "MetalUIPlatform", dependencies: ["MetalUICore", "MetalUIScene"]),

        // MetalUICore's geometry and colours as the shader ABI's structs
        // (`MUIRect`, `MUIGlyph`, …) — what `Frame` builds a `Scene` from.
        // Portable (ruling XP-A); re-exported by MetalUIRender.
        .target(name: "MetalUIPrimitives", dependencies: ["MetalUICore", "MetalUIScene"]),

        // The framework (ruling XP-A): portable on its own; on macOS it also
        // depends on CoreText, Metal and AppKit — appended below — for
        // `CoreTextTextSystem` (the default text system) and `AppKitPlatform`.
        .target(name: "MetalUI", dependencies: metalUIDependencies),
        // The demo's content, a library so `MetalUITests` can import it (ruling
        // LR-S) and `Backends/SDL`'s demo can draw it.
        .target(name: "MetalUIDemoContent", dependencies: ["MetalUI"]),
        // The terminal view's UI half (ruling TRM-A, TRM-AZ): `package` hooks into MetalUI's grid sink; no
        // MetalUI target depends on it. `MetalUITerminalUITests` reads Noto Sans from Tests/Fonts on every
        // platform and, on macOS, also runs the CoreText system.
        .target(name: "MetalUITerminalUI",
                dependencies: ["MetalUI", "MetalUITerminal", "MetalUICore", "MetalUIScene", "MetalUITextSystem",
                               "MetalUIPrimitives", "MetalUIShaderTypes"]),
        // The terminal demo's session (`TRM-BI`): a shell on a pty behind a `TerminalView`, `package` access only, in no
        // product; the demo executable and the headless smoke test share it.
        .target(name: "MetalUITerminalDemo", dependencies: ["MetalUI", "MetalUITerminal", "MetalUITerminalUI"]),
        .testTarget(name: "MetalUITerminalUITests", dependencies: terminalUITestDependencies),
        // The test harness (ruling HT-A): imports `MetalUI` and `MetalUIScene`
        // only — no AppKit, Metal, CoreText or Foundation — so the Linux and
        // Windows root jobs build and run it. Its tests read Noto Sans from
        // Tests/Fonts by #filePath (HT-J) and run on all three platforms.
        .target(name: "MetalUITesting", dependencies: ["MetalUI", "MetalUIScene", "MetalUITextSystem"]),
        .testTarget(name: "MetalUITestingTests",
                    dependencies: ["MetalUITesting", "MetalUI", "MetalUIScene", "MetalUIPortableText", "MetalUITextSystem", "MetalUITestSupport", "MetalUIDemoContent"]),
        // The whole framework's frame, pinned byte-for-byte across platforms
        // (ruling XP-C): runs on macOS, Linux and Windows.
        // CStbImage for test 2.8b (stb alone, called directly; PX-O item 3);
        // ImageFixtures is read by #filePath, not bundled.
        .testTarget(name: "MetalUICrossPlatformTests",
                    dependencies: ["MetalUI", "MetalUIDemoContent", "MetalUIPortableText", "CStbImage", "MetalUIIconData"],
                    exclude: ["ImageFixtures"]),

        // The bundled Lucide icons (ruling SYM-I; Sources/MetalUIIconData/VENDORED.md): `package` opcodes and
        // coordinates, generated by scripts/vendor-lucide.py. Imports NOTHING; portable.
        .target(name: "MetalUIIconData", exclude: ["LICENSE", "VENDORED.md"]),

        // stb_image 2.30, vendored (ruling PX-B; Sources/CStbImage/VENDORED.md):
        // PNG and JPEG decoding on every platform, one translation unit,
        // CStbImage.c, compiled with the defines PX-B names. Imports nothing.
        .target(name: "CStbImage", exclude: ["LICENSE", "VENDORED.md"]),

        // The SDL3 backend (rulings RS-D, PX-H). Declared here, by path, so a
        // package depending on MetalUI by URL reaches it — SwiftPM cannot
        // depend on Backends/SDL, a package in a subdirectory, by URL. The
        // sources stay in Backends/SDL. Everything SDL is behind the `SDL`
        // trait and everything AccessKit behind `AccessKit`; neither is on by
        // default, so this package's own build, every macOS consumer and the
        // Linux and Windows root CI jobs need no SDL. No `pkgConfig:` on either
        // system library: SwiftPM's default build system asks pkg-config about
        // every one in the graph, used or not, and warns in every consumer
        // (PX-H item 3). Headers and libraries come from the compiler's default
        // paths or from `-Xcc -I… -Xlinker -L…` (PX-I).
        .systemLibrary(name: "CSDL", path: "Backends/SDL/Sources/CSDL"),
        // AccessKit's C API (ruling AX-A): `Backends/SDL/scripts/fetch-accesskit.py`.
        .systemLibrary(name: "CAccessKit", path: "Backends/SDL/Sources/CAccessKit"),
        // The SDL3 link is declared here, not only in CSDL's module map: that
        // `link` applies only where Swift imports CSDL, and nothing does.
        .target(name: "SDLBridge",
                dependencies: ["CShaderCross", .target(name: "CSDL", condition: .when(traits: ["SDL"]))],
                path: "Backends/SDL/Sources/SDLBridge",
                cSettings: [.define("METALUI_SDL", .when(traits: ["SDL"]))],
                linkerSettings: [.linkedLibrary("SDL3", .when(traits: ["SDL"]))]),
        .target(name: "MetalUISDL",
                dependencies: ["SDLBridge", "MetalUIPlatform", "MetalUICore", "MetalUIScene", "MetalUIShaderTypes",
                               .target(name: "CAccessKit", condition: .when(traits: ["AccessKit"]))],
                path: "Backends/SDL/Sources/MetalUISDL",
                // What AccessKit's Rust static library needs, per platform
                // (PX-H item 2; what accesskit.pc said before PX-I item 4).
                linkerSettings: accessKitLinkerSettings),
        // The app's typed layer over SDL_GPU and the raw module, one import
        // (ruling GA-B). `CSDL` is a dependency under the `SDL` trait only, so
        // the module is empty without it; the `SDL3` link is declared here for
        // `SDLBridge`'s reason (a module map's `link` applies only where Swift
        // imports `CSDL`).
        .target(name: "MetalUISDLGPU",
                dependencies: ["MetalUISDL", "SDLBridge", "MetalUIPlatform", "MetalUICore", "MetalUIShaderCompile",
                               "MetalUIShaderRuntime",
                               .target(name: "CSDL", condition: .when(traits: ["SDL"]))],
                path: "Backends/SDL/Sources/MetalUISDLGPU",
                linkerSettings: [.linkedLibrary("SDL3", .when(traits: ["SDL"]))]),

        // The app-shader compiler (rulings BS-B, BS-I): Foundation only, `package`
        // access, in Backends/SDL/Sources beside the library that reads its output.
        // Declared on every platform (PC-A) and outside the `SDL` trait.
        .target(name: "MetalUIShaderCompile", path: "Backends/SDL/Sources/MetalUIShaderCompile"),
        .executableTarget(name: "MetalUICompileShaders", dependencies: ["MetalUIShaderCompile"],
                          path: "Backends/SDL/Sources/MetalUICompileShaders"),
        .testTarget(name: "MetalUIShaderCompileTests", dependencies: ["MetalUIShaderCompile"]),
        // The run-time compiler loader (XP-G25, XP-G27; rulings HX-C, HX-G): one portable C target and
        // its Swift wrapper, on every platform and outside the `SDL` trait. glibc below 2.34 keeps
        // `dlopen` in libdl.
        .target(name: "CShaderCross", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .target(name: "MetalUIShaderRuntime", dependencies: ["CShaderCross", "MetalUIShaderCompile"]),
        .testTarget(name: "MetalUIShaderRuntimeTests",
                    dependencies: ["MetalUIShaderRuntime", "MetalUIShaderCompile", "MetalUITestSupport"]),
        // `swift package compile-shaders` (ruling BS-B): a command plugin over the tool.
        .plugin(name: "CompileShaders",
                capability: .command(
                    intent: .custom(verb: "compile-shaders",
                                    description: "Compile an app's HLSL shaders to SPIR-V, MSL, DXIL and reflection JSON with shadercross"),
                    permissions: [.writeToPackageDirectory(reason: "Writes the compiled shader blobs into the package")]),
                dependencies: ["MetalUICompileShaders"],
                path: "Plugins/CompileShaders"),
        // App shaders on plain `swift build` (ruling BT-D, item BS-D): a build-tool plugin over the same tool.
        .plugin(name: "CompileShadersOnBuild", capability: .buildTool(), dependencies: ["MetalUICompileShaders"],
                path: "Plugins/CompileShadersOnBuild"),

        // The scaffolder (ruling SC-A): Foundation only, `package` access — a
        // tool, not framework API. `MetalUICLI` is the `metalui` executable.
        .target(name: "MetalUIScaffold"),
        .executableTarget(name: "MetalUICLI", dependencies: ["MetalUIScaffold"]),
        .testTarget(name: "MetalUIScaffoldTests", dependencies: ["MetalUIScaffold"]),

]

#if os(macOS)
products += [
        // The iOS and iPadOS backend (ruling UK-A); an app's own Xcode project depends on it
        // through `MetalUI`, and `Examples/iOSDemo`'s tests import it.
        .library(name: "MetalUIUIKit", targets: ["MetalUIUIKit"]),
        .executable(name: "MetalUIDemo", targets: ["MetalUIDemo"]),
        // `TestWindow.snapshot()` / `snapshotPNG()` (ruling HT-AB): a headless window to pixels
        // through the Metal renderer. macOS only; a test target's dependency, like `MetalUITesting`.
        .library(name: "MetalUITestingSnapshot", targets: ["MetalUITestingSnapshot"]),

]

targets += [
        .testTarget(name: "MetalUIPortableTextTests",
                    dependencies: ["MetalUIPortableText", "MetalUIText"]),

        .testTarget(name: "MetalUIHarfBuzzTests", dependencies: ["MetalUIHarfBuzz", "MetalUIFreeType"]),

        // Fonts load from Tests/Fonts by #filePath, not as resources (FT-G).
        .testTarget(name: "MetalUIFreeTypeTests", dependencies: ["MetalUIFreeType", "MetalUIText"]),

        .target(name: "MetalUIText", dependencies: ["MetalUICore", "MetalUIScene", "MetalUITextSystem"]),
        .testTarget(name: "MetalUITextTests", dependencies: ["MetalUIText", "MetalUITextSystem"]),

        // The `MetalUIText` edge is one-way and points this way on purpose (M2
        // text design §3.1): the renderer uploads the CPU-side `GlyphAtlas` to
        // an `MTLTexture`, and `MetalUIText` never learns that Metal exists.
        // Reversing it would put the shelf packer behind a device and leave it
        // with no CI.
        .target(
            name: "MetalUIRender",
            dependencies: ["MetalUICore", "MetalUIShaderTypes", "MetalUIScene", "MetalUIText",
                           "MetalUIPlatform", "MetalUIPrimitives", "MetalUIPath"],
            resources: [.copy("Shaders")]
        ),
        // `MetalUIText` is a dependency of `MetalUIRender` already; it is named
        // again so the glyph tests may build a real `GlyphAtlas` and read its
        // `pixels` back as the oracle for what the GPU should have sampled.
        .testTarget(name: "MetalUIRenderTests",
                    dependencies: ["MetalUIRender", "MetalUIScene", "MetalUIText", "MetalUIPath"]),

        // AppKit: the macOS `Platform` and `PlatformWindow`, drawing through
        // `MetalWindowRenderer` (ruling RS-C).
        .target(
            name: "MetalUIAppKit",
            dependencies: ["MetalUICore", "MetalUIPlatform", "MetalUIRender"]
        ),
        // UIKit: the iOS and iPadOS `Platform` and `PlatformWindow` over a `CAMetalLayer`
        // (ruling UK-A). Built only on iOS: the target is empty elsewhere (`canImport(UIKit)`).
        // Its tests live in `Examples/iOSDemo`, the iOS test host.
        .target(
            name: "MetalUIUIKit",
            dependencies: ["MetalUICore", "MetalUIPlatform", "MetalUIRender"]
        ),
        .testTarget(name: "MetalUIPlatformTests",
                    dependencies: ["MetalUIPlatform",
                                   .target(name: "MetalUIAppKit", condition: .when(platforms: [.macOS])),
                                   "MetalUIRender", "MetalUITestSupport"]),

        // `MetalUIText` is a dependency of `MetalUI` already; it is named again
        // here so the tests may `@testable import` it. `ShapingCache.misses` is
        // internal, and the two-frame cache test is the only thing in the repo
        // that can see a per-frame cache — see `Frame.shapingCache`.
        // `MetalUIDemoContent` is named so the tests import the demo's own tree
        // (`demoContent()`, the counter, the proposal preview) rather than a copy
        // of it (plan task 7, stage 1, lane 5; ruling LR-S).
        .testTarget(
            name: "MetalUITests",
            dependencies: ["MetalUI", "MetalUIText", "MetalUITestSupport", "MetalUIDemoContent",
                           "MetalUIPortableText", "MetalUISystemFonts", "MetalUITextSystem",
                           .target(name: "MetalUIAppKit", condition: .when(platforms: [.macOS])), "MetalUITerminalUI",
                           // The harness's plain-import guards (ruling HT-M):
                           // its module is built where `#filePath` expects.
                           "MetalUITesting"]
        ),
        // The demo's content, a library so `MetalUITests` can import it (ruling
        // LR-S). In no product: it is demo content, not framework API. It makes
        // the non-test targets nine; CLAUDE.md's "eight" is the Docs phase's.
        .executableTarget(name: "MetalUIDemo", dependencies: ["MetalUI", "MetalUIDemoContent", "MetalUITerminalDemo"]),
        // A headless `TestWindow` rendered to pixels (ruling HT-AB): `MetalUITesting` stays portable
        // (HT-A), so the Metal, CoreGraphics and ImageIO half is its own macOS-only target.
        .target(name: "MetalUITestingSnapshot",
                dependencies: ["MetalUI", "MetalUIScene", "MetalUITesting", "MetalUIRender"]),
        .testTarget(name: "MetalUITestingSnapshotTests",
                    dependencies: ["MetalUITestingSnapshot", "MetalUITesting", "MetalUI", "MetalUIScene"]),

]
#endif

let package = Package(
    name: "MetalUI",
    platforms: [.macOS(.v14), .iOS(.v18)],
    products: products,
    // The SDL backend's two switches (ruling PX-H item 2); neither is on by
    // default. A dependent asks for them: `.package(url: …, traits: ["SDL",
    // "AccessKit"])` (docs/getting-started.md).
    traits: [
        .trait(name: "SDL", description: "The SDL3 backend (MetalUISDL) for Linux and Windows."),
        .trait(name: "AccessKit", description: "The SDL backend's screen-reader bridge (AccessKit).",
               enabledTraits: ["SDL"]),
    ],
    targets: targets,
    swiftLanguageModes: [.v6],
    cxxLanguageStandard: .cxx17
)
