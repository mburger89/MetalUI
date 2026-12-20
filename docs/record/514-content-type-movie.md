# 514 — The movie `ContentType`s (`feat/content-type-movie`)

Date 2026-12-20, master `fc403b3f`. Ruling `SV-BE` (class A; next `SV-BF`), divergence 129 as `SV-E`'s (off Apple a dialog matches by extension alone), no new label. Probe `docs/probes/uttype-movie-family.swift`, two identical runs.

## Request
Bismuth (peer app) shows video frames in chat rows and builds the movie types through `ContentType`'s public initialiser; it asked for the constants.

## Probe (UTType, macOS 27.2)
`public.audiovisual-content` has the direct parents `public.content` and `public.data`; `public.movie` sits under it; `public.video`, `public.mpeg-4` (extensions `mp4`, `mpg4`) and `com.apple.quicktime-movie` (`mov`, `qt`) each sit directly under `public.movie`. `video` is not an mp4 or a mov.

## Design
`Sources/MetalUI/Transferable.swift`: `ContentType.audiovisualContent`, `.movie`, `.video`, `.mpeg4Movie`, `.quickTimeMovie`, with UTType's identifiers, parents and extensions in the probe's order (the request named `mp4` and `mov`; UTType's tags carry a second each, mirrored). MetalUI has no `public.content`, so `audiovisualContent` conforms to `data` alone, as `image` did (`SOC-F`). Each doc comment says a file importing UniformTypeIdentifiers too spells `ContentType.movie`. Inventory: family row `content-type-movie` and a member row.

## Tests
`MovieContentTypeTests` (5): identifiers, extensions and preferred extension; the chain and the sibling non-conformances; an image is not a movie; the constants differ; on Apple each equals `UTType`'s identifier, extensions and conformance over the five types and `.data`, `.item`, `.image`. Mutations: `mp4` to `m4v` reddened the extension and UTType tests; the others are in the Counts line's run notes.

## Cost
Static constants only; no frame path touched, no pin or ceiling moved.
