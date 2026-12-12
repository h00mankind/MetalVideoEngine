**Omens Aura on Metal**

Run these commands from the MetalVideoEngine root on an Apple Silicon Mac. Use the engine build dependencies, Python 3.9 or later, NumPy, clang++, FFmpeg with libx264 and AAC, and ffprobe. Set `OMENS_SOURCE` if the original film has a different location. The scripts only read the original project.

```sh
export OMENS_SOURCE="$HOME/Documents/h00man.code/cpp-3d-styles/out/omens-aura/source"
swift build -c release --product omens-gpu
swift test -c release
python3 Samples/Omens/bench.py .build/film --full
python3 -B Samples/Omens/verify.py .build/film
python3 Samples/Omens/bench.py .build/measure
```

Use new output directories for each run. The full run writes `gpu-full.mp4` and `cpu-full.mp4` with the original stereo score. The verification script compares the GPU film with the original `omens-aura.mp4` next to the source folder. Supply `--original PATH` to select another copy. It writes `comparison.json`, per-frame PSNR and SSIM logs, and a half-size comparison with the CPU film on the left. For the CPU fallback, run the original script with an absolute output path.

```sh
bash "$OMENS_SOURCE/render.sh" "$PWD/.build/cpu-fallback.mp4"
```

For a quick silent preview, use `.build/release/omens-gpu 1920 68 18 .build/flare.mp4`. The arguments give width, first frame, frame count and output. Use widths from 64 through 4096 in steps of 32. The timeline runs from frame 0 through 95 at 24 fps. Use `-` to render to a private texture. Use `--probe` with one frame to read BGRA pixels on stdout for tests. Only the probe reads pixels back to the CPU.

**Editing**

- `Scene/Scene.cpp` builds each actor, camera, light and spark list. The geometry routines in `Geometry.hpp` come from the original studio, nib and atelier headers. The C interface in `include/Omens.h` exposes the packed mesh and panel parameters.
- `Renderer/Renderer.swift` submits each panel to the engine's TriangleRasterizer. It uses a 2 by 2 grid of samples per pixel. Each face shares one material evaluation across its visible samples. Shading skips pixels outside the panel. The source uses zero aperture, so this film needs no depth-of-field pass.
- `Renderer/PanelSource.swift` owns each actor's C++ stage. Mesh buffers stay in use until Metal completes the frame. The camera pass clips each panel with room for outlines. The shadow pass sees the entire mesh.
- The film selects compact visibility. It stores a one-based face index, a material number up to 127, and two 16-bit weights. The film camera uses a constant clip-space Z, so the contour pass can recover reciprocal W from depth. Use the default full format for other projections that need reciprocal W.
- `Renderer/Shaders` contains the film's material, shadow filter, ink, particle, aura and print equations. Stroke coverage uses 11 bits. Equal coverage favors the larger packed ink value. Metal edge rules, floating-point math and half-float plates also differ from the CPU. The optimized shaders use fast math and filtered shadow comparisons. The second glow still uses the result of the first. The two glow reductions use full 16 by 16 threadgroups. Maintain the layout of Panel in both the C header and Surface.metal.
- The final kernel writes the encoder's BGRA texture. For a separate grade, render into a readable color texture and call `FilterGraph.encodeColor` with the encoder texture as destination. The ungraded film skips that intermediate texture.

**Measurements**

The benchmark uses frames 68 through 85 at 1920 by 1080. It excludes builds and warms up each combination of renderer and output. Five pairs follow with alternating order. Process wall time includes startup, scene generation, renderer setup and completion. Metal reports GPU execution and CPU scene preparation separately in `runs.jsonl`. The renderer prepares the three panels in parallel. It queues up to two frames. It waits for the oldest frame before it reuses mesh buffers or passes the image to the encoder. It drains the queue before it reports wall time. CPU and GPU times overlap.

The CPU path uses the same six adjacent chunks as render.sh. Render-only discards RGB24 on the CPU and waits for the final texture on the GPU. Export includes score synthesis, encoding and muxing. The CPU path stages RGB files and uses libx264 CRF 15 fast. The GPU path passes Metal buffers to VideoEncoder for H.264 at 49.77 Mb/s at 1080p. FFmpeg copies that video and encodes the same AAC track at 224 kb/s. Each export is decoded outside the timer. Use the render-only result to compare rendering speed.

`summary.json` gives the medians, ranges, frames per second and ratios. `metadata.json` records the machine and binary hashes. `runs.jsonl` records every command and output check. The full-film check compares ten uncompressed frame pairs, repeats each GPU probe, and compares all 95 successive changes in downscaled luma against a one-frame timing error.

**Comparing two Metal builds**

Save the earlier release executable and its shader bundle together before rebuilding. Use the same machine and toolchain for both builds.

```sh
mkdir .build/baseline
cp -R .build/release/omens-gpu .build/release/MetalVideoEngine_omens-gpu.bundle .build/baseline/
# After building the new release and exporting the full film
python3 -B Samples/Omens/bench.py .build/cut --baseline-gpu .build/baseline/omens-gpu
python3 -B Samples/Omens/bench.py .build/full --baseline-gpu .build/baseline/omens-gpu --benchmark-full
python3 -B Samples/Omens/verify.py .build/film --baseline-gpu .build/baseline/omens-gpu
```

Run verification once per full export. It checks frame order on short exports and compares all 96 raw frames with the previous build when supplied. The raw comparison requires at least 50 dB PSNR per frame and at most 0.35 mean absolute error on the 8-bit scale.

The Metal comparison adds a render loop measurement. This is render-only wall time inside the executable after renderer setup. It includes the final GPU wait. The process measurement also includes launch and setup. Both exports use the same encoder and sound settings.
