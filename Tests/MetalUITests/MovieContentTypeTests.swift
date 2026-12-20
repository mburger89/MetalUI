import Foundation
import Testing
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif
@testable import MetalUI

// The movie family of `ContentType` (ruling `SV-BE`, record 514): identifiers,
// parents and filename extensions as probe `docs/probes/uttype-movie-family.swift`
// recorded them. MetalUI has no `public.content`, so `audiovisualContent`
// conforms to `data` alone.

private let family: [(ContentType, String, [String])] = [
    (.audiovisualContent, "public.audiovisual-content", []),
    (.movie, "public.movie", []),
    (.video, "public.video", []),
    (.mpeg4Movie, "public.mpeg-4", ["mp4", "mpg4"]),
    (.quickTimeMovie, "com.apple.quicktime-movie", ["mov", "qt"])
]

@Suite struct MovieContentTypeTests {
    @Test func eachConstantHasItsIdentifierAndExtensions() {
        for (type, identifier, extensions) in family {
            #expect(type.identifier == identifier)
            #expect(type.filenameExtensions == extensions, "\(identifier)")
            #expect(type.preferredFilenameExtension == extensions.first, "\(identifier)")
        }
        #expect(ContentType.mpeg4Movie.preferredFilenameExtension == "mp4")
        #expect(ContentType.quickTimeMovie.preferredFilenameExtension == "mov")
    }

    @Test func theChainIsAudiovisualContentMovieThenTheThreeFormats() {
        for (type, identifier, _) in family {
            #expect(type.conforms(to: .audiovisualContent), "\(identifier)")
            #expect(type.conforms(to: .data) && type.conforms(to: .item), "\(identifier)")
            #expect(!type.conforms(to: .text) && !type.conforms(to: .image), "\(identifier)")
        }
        for type in [ContentType.mpeg4Movie, .quickTimeMovie, .video] {
            #expect(type.conforms(to: .movie))
        }
        #expect(ContentType.movie.conforms(to: .audiovisualContent))
        #expect(!ContentType.audiovisualContent.conforms(to: .movie))
        #expect(!ContentType.movie.conforms(to: .video))
        #expect(!ContentType.video.conforms(to: .mpeg4Movie) && !ContentType.mpeg4Movie.conforms(to: .video))
        #expect(!ContentType.mpeg4Movie.conforms(to: .quickTimeMovie))
        #expect(ContentType.mpeg4Movie.conformance == ["public.movie", "public.audiovisual-content",
                                                       "public.data", "public.item"])
    }

    @Test func anImageIsNotAMovieNorAMovieAnImage() {
        #expect(!ContentType.image.conforms(to: .movie))
        #expect(!ContentType.png.conforms(to: .audiovisualContent))
        #expect(!ContentType.movie.conforms(to: .image))
        #expect(!ContentType.data.conforms(to: .movie))
    }

    @Test func constantsEqualTheTypeBuiltFromTheSameIdentifierOnly() {
        #expect(ContentType.movie != .video)
        #expect(ContentType.mpeg4Movie != .quickTimeMovie)
    }

    #if canImport(UniformTypeIdentifiers)
    @Test func eachMatchesUTTypesConformanceWhereTheMappingIsDirect() throws {
        let direct: [(ContentType, UTType)] = [
            (.audiovisualContent, .audiovisualContent), (.movie, .movie), (.video, .video),
            (.mpeg4Movie, .mpeg4Movie), (.quickTimeMovie, .quickTimeMovie)
        ]
        for (ours, theirs) in direct {
            #expect(ours.identifier == theirs.identifier)
            #expect(ours.preferredFilenameExtension == theirs.preferredFilenameExtension, "\(ours)")
            #expect(ours.filenameExtensions == (theirs.tags[.filenameExtension] ?? []), "\(ours)")
            for (other, otherUT) in direct {
                #expect(ours.conforms(to: other) == theirs.conforms(to: otherUT), "\(ours) to \(other)")
            }
            #expect(ours.conforms(to: .data) == theirs.conforms(to: .data))
            #expect(ours.conforms(to: .item) == theirs.conforms(to: .item))
            #expect(ours.conforms(to: .image) == theirs.conforms(to: .image))
        }
    }
    #endif
}
