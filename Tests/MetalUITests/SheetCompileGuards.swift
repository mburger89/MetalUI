import Testing
import MetalUITestSupport

// Sheets, guard G-sheet (rulings `SV-AU`, `SV-AY`, `SV-AZ`; record 484). Whole-file Swift 6 (`typecheckFile`, ruling SA-P)
// against a PLAIN import: `@testable` cannot prove what an external module can write (practices shape 16).
//
// **A guard skips silently when `.build/<triple>/debug/Modules` is absent** (CLAUDE.md, "Guards"); grep the log for
// `SV-AU sheet spellings` to know it ran.

private let metalUISkipReason: Comment =
    "built module directory .build/<triple>/debug/Modules holding MetalUI not found — guard skipped"

/// **G-sheet** (`SV-AU`, `SV-AY`, `SV-AZ`). SwiftUI's four spellings compile under `import MetalUI`: `sheet(isPresented:onDismiss:content:)`
/// and `sheet(item:onDismiss:content:)` on a legacy element and on a proposal stack (the latter followed by another
/// modifier), with and without `onDismiss`, and `@Environment(\.dismiss)` called inside the content. **Negative control**: a
/// sheet with an `Int` binding does not compile, so the guard can fail.
///
/// Mutation: delete the `ProposalElementGroup` overload (the proposal arm fails to compile).
@Test(.enabled(if: canTypecheck(module: "MetalUI"), metalUISkipReason))
func theSheetSpellingsCompileFromAPlainImport() throws {
    let spellings = try typecheckFile("""
        struct Note: Identifiable { let id: Int }

        struct Closer: Component {
            @Environment(\\.dismiss) var dismiss
            var content: some ElementGroup { Button("Close") { dismiss() } }
        }

        @MainActor func styled(shown: Binding<Bool>) -> some ElementGroup {
            Box().frame(width: Pixels(10), height: Pixels(10)).sheet(isPresented: shown) { Closer() }
        }

        @MainActor func withDismiss(shown: Binding<Bool>) -> some ElementGroup {
            Box().sheet(isPresented: shown, onDismiss: { print("gone") }) { Text("Sheet") }
        }

        @MainActor func item(note: Binding<Note?>) -> some ElementGroup {
            Box().sheet(item: note) { note in Text("Note \\(note.id)") }
        }

        @MainActor func itemWithDismiss(note: Binding<Note?>) -> some ElementGroup {
            Box().sheet(item: note, onDismiss: {}) { note in Text("Note \\(note.id)") }
        }

        @MainActor func proposal(shown: Binding<Bool>) -> some ProposalElementGroup {
            VStack { Text("A") }.sheet(isPresented: shown) { Text("P") }.padding(Pixels(8))
        }

        @MainActor func proposalItem(note: Binding<Note?>) -> some ProposalElementGroup {
            VStack { Text("A") }.sheet(item: note) { note in Text("\\(note.id)") }
        }
        """, importing: "MetalUI")
    let negative = try typecheckFile("""
        @MainActor func view(shown: Binding<Int>) -> some ElementGroup {
            Box().sheet(isPresented: shown) { Text("A") }
        }
        """, importing: "MetalUI")
    print("""
        SV-AU sheet spellings: succeeded=\(spellings.succeeded) messages=[\(spellings.messages)]; \
        negative succeeded=\(negative.succeeded)
        """)
    try #require(spellings.succeeded && !negative.succeeded,
                 """
                 the spellings must compile and an Int binding must not, or this guard cannot fail:
                 spellings:
                 \(spellings.output)
                 negative:
                 \(negative.output)
                 """)
}
