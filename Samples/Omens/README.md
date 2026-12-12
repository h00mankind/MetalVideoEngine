# Render Omens Aura on Metal

Start in a MetalVideoEngine checkout on an Apple Silicon Mac. Use macOS 14 or later and Xcode 15.3 or later.

## Make the film

```sh
./Samples/Omens/render.sh
open omens-aura.mp4
```

The script builds the release target and writes 96 frames at 1920 × 1080 and 24 frames per second. Metal writes directly to the H.264 encoder buffers. Apple’s media frameworks encode the original stereo score as AAC in the same file. The film needs no extra software or downloads.

You can also run `swift run -c release omens-gpu movie.mp4` from the checkout. To run the built sample elsewhere, keep `MetalVideoEngine_omens-gpu.bundle` beside `omens-gpu`.

To save another copy, pass a new path such as `./Samples/Omens/render.sh ~/Movies/omens.mp4`. Choose an existing folder you can write to. The script leaves existing files intact. Run `./Samples/Omens/render.sh --help` for usage.

The renderer uses a hidden `.omens.<UUID>` folder beside the output file. If a render stops unexpectedly, it can leave this folder behind. Check that the render has stopped before removing its temporary folder.

## Preview a shot

To try a change without sound, render the flash and the return to the wide shot.

```sh
swift run -c release omens-gpu 1280 68 18 .build/flash.mp4
open .build/flash.mp4
```

The arguments are the width, first frame, frame count and output. Use a multiple of 32 from 64 through 4096 for the width. Frame numbers start at zero and end at 95. Use a new MP4 path for each export.

- Use `-` as the output to time rendering without an encoder.
- Use `--probe` as the output with a frame count of one to write raw BGRA pixels to standard output.
- Run `.build/release/omens-gpu --sound` only with redirected output. It emits interleaved stereo samples as 32-bit floats at 48 kHz.

## Edit the scene

Change an actor's `dye` in the `cast` array in [Scene.cpp](Scene/Scene.cpp). Render the preview again with a new filename. The glow and iris color change together.

- [Scene.cpp](Scene/Scene.cpp) builds each actor, camera, light and spark list. [Geometry.hpp](Scene/Geometry.hpp) contains the original studio, nib and atelier geometry routines.
- [PanelSource.swift](Renderer/PanelSource.swift) owns one C++ stage per actor. [Renderer.swift](Renderer/Renderer.swift) submits the three meshes and runs the effects.
- [Paint.metal](Renderer/Shaders/Paint.metal) shades faces and materials. [Resolve.metal](Renderer/Shaders/Resolve.metal) draws the outlines. [Effects.metal](Renderer/Shaders/Effects.metal) controls the aura and panel edges. [Print.metal](Renderer/Shaders/Print.metal) handles glow and final color.
- Keep the panel layout in [Omens.h](Scene/include/Omens.h) and [Surface.metal](Renderer/Shaders/Surface.metal) in sync. If you change the gutters, update `panelXBounds` in the renderer too.

## Use your own triangles

Import the `MetalVideoEngine` library from a revision that includes this sample. The library works independently of the film. Pass two Metal buffers to `TriangleMesh`.

| Buffer | Layout per element |
| --- | --- |
| Vertices | Four packed triples of 32-bit floats for position, color, local coordinates and normal. The stride is 48 bytes. |
| Faces | Three zero-based vertex indices and a material number. Each value is a 32-bit unsigned integer. The stride is 16 bytes. |

Use reversed depth for both projection matrices. Near surfaces have larger depth values. The optional camera scissor leaves the shadow pass intact.

```swift
import Metal
import MetalVideoEngine
import simd

func draw(mesh: TriangleMesh, camera: simd_float4x4, light: simd_float4x4,
          raster: TriangleRasterizer, commands: MTLCommandBuffer) throws {
    try raster.encode(in: commands, mesh: mesh,
                      worldToClip: camera, worldToShadow: light)
    // Encode your shading pass here. Read raster.visibility and raster.shadow.
}
```

Create the rasterizer once with `TriangleRasterizer(ctx:width:height:shadowSize:)`. In the default format, visibility stores reciprocal clip W, two barycentric weights and the one-based face index. Index zero means background. The shadow texture holds the closest depth from the light. Encode shading before you reuse the attachments. Keep mesh buffers unchanged until the command buffer completes.

For a working mesh with two triangles, see [TriangleTests.swift](../../Tests/MetalVideoEngineTests/TriangleTests.swift). The film uses compact visibility and four samples per pixel. In compact mode, use material numbers from 0 through 127. The film camera has a constant clip Z, so the contour pass can recover reciprocal W from depth.

Write the final color into the BGRA texture from `VideoEncoder`. For a separate grade, write to a readable color texture and call `FilterGraph.encodeColor` with the encoder texture as the destination.

## Compare with the original CPU film

Only the CPU comparison needs the separate Omens Aura source. Set `OMENS_SOURCE` to the directory that contains `omens.cpp`, its headers and the original `render.sh`. Use Python 3.9 or later, NumPy, clang++, FFmpeg with libx264 and AAC, and ffprobe.

```sh
export OMENS_SOURCE="/path/to/omens-aura/source"
swift build -c release --product omens-gpu
swift test -c release
python3 -B Samples/Omens/bench.py .build/film --full
python3 -B Samples/Omens/verify.py .build/film
python3 -B Samples/Omens/bench.py .build/measure
```

Use new output directories for each run. The full run writes `gpu-full.mp4` and `cpu-full.mp4` with the original stereo score. The verification script compares the GPU film with the original `omens-aura.mp4` next to the source folder. Supply `--original PATH` to select another copy. It writes `comparison.json`, per-frame PSNR and SSIM logs, and a half-size comparison with the CPU film on the left. For the CPU fallback, run the original script with an absolute output path.

```sh
bash "$OMENS_SOURCE/render.sh" "$PWD/.build/cpu-fallback.mp4"
```

## Read the measurements

The benchmark uses frames 68 through 85 at 1920 by 1080. It excludes builds and warms up each combination of renderer and output. Six pairs follow. Each renderer runs first three times. Process wall time includes startup, scene generation, renderer setup and completion. Metal reports GPU execution and CPU scene preparation separately in `runs.jsonl`. The renderer prepares the three panels in parallel. It queues up to two frames. It waits for the oldest frame before it reuses mesh buffers or passes the image to the encoder. It drains the queue before it reports wall time. CPU and GPU times overlap.

The CPU path uses the same six adjacent chunks as the original CPU script. Render-only discards RGB24 on the CPU and waits for the final texture on the GPU. Export includes score synthesis, encoding and muxing. The CPU path stages RGB files and uses libx264 CRF 15 fast. The GPU path passes Metal buffers to VideoEncoder for H.264 at 49.77 Mb/s at 1080p. For this comparison only, FFmpeg copies that video and encodes the same AAC track at 224 kb/s on both paths. The standalone sample uses Apple’s AAC encoder, so its compressed audio bytes differ. Each export is decoded outside the timer. Use the render-only result to compare rendering speed.

`summary.json` gives the medians, ranges, frames per second and ratios. `metadata.json` records the machine and binary hashes. `runs.jsonl` records every command and output check. The full-film check compares ten uncompressed frame pairs, repeats each GPU probe, and compares all 95 successive changes in downscaled luma against a one-frame timing error.

## Compare two Metal builds

The timed comparison uses the current build to generate sound for both exports. It needs Python and FFmpeg with ffprobe. Save the earlier release executable and its shader bundle together before rebuilding. Use the same machine and toolchain for both builds.

```sh
mkdir .build/baseline
cp -R .build/release/omens-gpu .build/release/MetalVideoEngine_omens-gpu.bundle .build/baseline/
# Rebuild the new release before you run these commands.
python3 -B Samples/Omens/bench.py .build/cut --baseline-gpu .build/baseline/omens-gpu
python3 -B Samples/Omens/bench.py .build/full --baseline-gpu .build/baseline/omens-gpu --benchmark-full
# Optional after a full CPU comparison export
python3 -B Samples/Omens/verify.py .build/film --baseline-gpu .build/baseline/omens-gpu
```

Each successful verification replaces the side-by-side movie. Verification checks frame order on short exports and compares all 96 raw frames with the previous build when supplied. The raw comparison requires at least 50 dB PSNR per frame and at most 0.35 mean absolute error on the 8-bit scale.

The Metal comparison adds a render loop measurement. This is render-only wall time inside the executable after renderer setup. It includes the final GPU wait. The process measurement also includes launch and setup. Both exports use the same encoder and sound settings.
