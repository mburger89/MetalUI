// UTType probe: the movie family's identifiers, direct supertypes and
// filename extensions, for MetalUI's `ContentType.audiovisualContent`,
// `.movie`, `.video`, `.mpeg4Movie` and `.quickTimeMovie` (Bismuth request,
// 2026-12-20; ruling SV-BE, record 514).
//
// HOW TO RUN (SA-O):
//
//   swift docs/probes/uttype-movie-family.swift
//
// Prints one line per type: identifier, direct supertypes, whether it
// conforms to public.data, public.content and public.item, and its
// filename-extension tag.
//
// RECORDED 2026-12-20, macOS 27.2, Apple Swift 6.4; run twice, stdout
// byte-identical:
//
//   public.audiovisual-content supertypes=["public.content", "public.data"] data=true content=true item=true ext=[]
//   public.movie supertypes=["public.audiovisual-content"] data=true content=true item=true ext=[]
//   public.video supertypes=["public.movie"] data=true content=true item=true ext=[]
//   public.mpeg-4 supertypes=["public.movie"] data=true content=true item=true ext=["mp4", "mpg4"]
//   com.apple.quicktime-movie supertypes=["public.movie"] data=true content=true item=true ext=["mov", "qt"]
//
// FINDINGS: the chain is audiovisual-content > movie > video | mpeg-4 |
// quicktime-movie; video is not an mp4 or a mov. Only audiovisual-content
// names public.content, which MetalUI lacks, so it conforms to data alone
// (as image did). The extension tags are two each, mp4 then mpg4 and mov then
// qt, mirrored in that order.

import Foundation
import UniformTypeIdentifiers

let types: [UTType] = [.audiovisualContent, .movie, .video, .mpeg4Movie, .quickTimeMovie]
for type in types {
    let parents = type.supertypes.filter { candidate in
        candidate != type && !type.supertypes.contains { $0 != candidate && $0 != type && $0.conforms(to: candidate) }
    }.map(\.identifier).sorted()
    print("\(type.identifier) supertypes=\(parents) data=\(type.conforms(to: .data)) content=\(type.conforms(to: .content)) item=\(type.conforms(to: .item)) ext=\(type.tags[.filenameExtension] ?? [])")
}
