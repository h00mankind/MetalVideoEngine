# Bundled subtitle renderer

SwiftPM links the local `CLibass.xcframework` into the engine. Its only slice is macOS 14 or later for Apple Silicon. Build for arm64 when using Xcode. The archive uses CoreText to find fonts. It includes the following libraries.

| Library | Version | License |
| --- | --- | --- |
| [libass](https://github.com/libass/libass) | 0.17.5 | [ISC](Licenses/libass.txt) |
| [FreeType](https://freetype.org/) | 2.15.0 | [FreeType License](Licenses/FreeType.txt) |
| [HarfBuzz](https://github.com/harfbuzz/harfbuzz) | 15.1.0 | [MIT](Licenses/HarfBuzz.txt) |
| [GNU FriBidi](https://github.com/fribidi/fribidi/releases/tag/v1.0.18) | 1.0.18 | [LGPL 2.1 or later](Licenses/FriBidi.txt) |
| [libunibreak](https://github.com/adah1972/libunibreak) | 8.0 | [zlib](Licenses/libunibreak.txt) |

This software is based in part on the work of the FreeType Team. The build supports the engine's TTF and OTF fonts. FreeType uses system zlib and bzip2. It omits optional Brotli and PNG support.

## Rebuild or replace the libraries

Only maintainers rebuilding the archive need CMake, pkg-config and network access in addition to Xcode. Use an Apple Silicon Mac and a checkout path without spaces for the upstream configure scripts. From the repository root, run the following commands.

```sh
./scripts/rebuild-subtitles.sh
swift package clean
swift test -c release
```

The [build script](https://github.com/h00mankind/MetalVideoEngine/blob/main/scripts/rebuild-subtitles.sh) pins each source release by SHA-256. It uses the included [FriBidi source](fribidi-1.0.18.tar.xz) and downloads the other four archives. It builds the FriBidi library without its command-line tools. It hides the supporting libraries' symbols so other packages can link their own copies.

To modify FriBidi and relink the engine, extract the source, edit it and specify that directory for the rebuild.

```sh
mkdir -p .build
tar -xf Vendor/fribidi-1.0.18.tar.xz -C .build
# Edit .build/fribidi-1.0.18 before rebuilding.
FRIBIDI_SOURCE="$PWD/.build/fribidi-1.0.18" ./scripts/rebuild-subtitles.sh
swift package clean
swift build -c release
```

## Distribute a build

FriBidi is statically linked. Include these notices, licenses and the complete matching source checkout with engine binaries. The checkout includes the build script and FriBidi source. For a modified build, include the modified sources. Users can modify FriBidi and relink the executable. They may reverse engineer the executable to debug these modifications. If you link the engine into another application, review [LGPL 2.1 section 6](Licenses/FriBidi.txt) for the materials needed to relink that application.
