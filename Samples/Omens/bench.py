#!/usr/bin/env python3
"""Run from the repo root after building omens-gpu in release mode."""
import argparse
import hashlib
import json
import os
import platform
import shlex
import statistics
import subprocess as sp
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from time import perf_counter

SOURCE = Path(os.environ.get("OMENS_SOURCE", "../cpp-3d-styles/out/omens-aura/source")).expanduser()
GPU = Path(".build/release/omens-gpu")
X264 = [
    "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p",
    "-colorspace", "bt709", "-color_trc", "bt709", "-color_primaries", "bt709",
    "-c:v", "libx264", "-x264-params", "colorprim=bt709:transfer=bt709:colormatrix=bt709",
    "-crf", "15", "-preset", "fast", "-g", "24",
]


def shaders(binary):
    # A relocated SwiftPM executable can fall back to its original build directory.
    folder = binary.parent / "MetalVideoEngine_omens-gpu.bundle/Contents/Resources/Shaders"
    files = [folder / f"{name}.metal" for name in ("Effects", "Paint", "Print", "Resolve", "Surface")]
    if not all(path.is_file() for path in files):
        raise ValueError(f"Keep the shader bundle beside {binary}")
    return files


def verify(path, width, height, count):
    # Asking for frames forces a decode of both tracks. Reject recoverable errors too.
    result = sp.run(["ffprobe", "-v", "error", "-show_frames", "-show_streams",
                     "-show_entries", "frame=media_type,best_effort_timestamp_time,nb_samples",
                     "-of", "json", path], capture_output=True, check=True)
    if result.stderr:
        raise RuntimeError(result.stderr.decode())
    probe = json.loads(result.stdout)
    tracks = {s["codec_type"]: s for s in probe["streams"]}
    v, a = tracks["video"], tracks["audio"]
    pts = [float(f["best_effort_timestamp_time"]) for f in probe["frames"] if f["media_type"] == "video"]
    samples = sum(f["nb_samples"] for f in probe["frames"] if f["media_type"] == "audio")
    if (len(probe["streams"]) != 2 or v["codec_name"] != "h264" or (v["width"], v["height"]) != (width, height)
            or v["color_space"] != "bt709" or v["pix_fmt"] != "yuv420p"
            or len(pts) != count or any(abs(t - i / 24) > .001 for i, t in enumerate(pts))
            or a["codec_name"] != "aac" or a["sample_rate"] != "48000" or a["channels"] != 2
            or abs(float(a["start_time"])) > .001 or abs(samples - count * 2000) >= 1024
            or any(abs(float(s["duration"]) - count / 24) > .001 for s in (v, a))):
        raise RuntimeError(f"{path}: unexpected video or audio: {tracks}, {pts}, {samples} samples")
    audio = sp.check_output(["ffmpeg", "-v", "error", "-xerror", "-i", path, "-map", "0:a:0",
                             "-f", "hash", "-hash", "sha256", "-"], text=True).strip()
    return {"videoFrames": len(pts), "audioSamples": samples, "audioHash": audio, "bytes": path.stat().st_size}


def trial(backend, output, out, width, start, count, gpu, score):
    cpu = out / "omens-cpu"
    height = width * 9 // 16
    record = {"backend": backend, "stage": "export" if output else "render", "commands": []}

    def command(*parts, redirect=""):
        args = list(map(str, parts))
        record["commands"].append(shlex.join(args) + redirect)
        return args

    with TemporaryDirectory(dir=out) as folder:
        tmp = Path(folder)
        audio, silent = tmp / "sound.raw", tmp / "silent.mp4"
        begin = perf_counter()
        if output:
            with audio.open("wb") as stream:
                sp.run(command(*score, redirect=" > " + shlex.quote(str(audio))), stdout=stream, check=True)
        if backend == "cpu":
            chunk = (count + 5) // 6
            workers, files = [], []
            for i in range(start, start + count, chunk):
                n = min(chunk, start + count - i)
                path = tmp / f"frame-{i:03d}.rgb" if output else Path(os.devnull)
                files.append(path)
                args = command(cpu, width, height, i, n, redirect=" > " + shlex.quote(str(path)) + " &")
                with path.open("wb") as stream:
                    workers.append(sp.Popen(args, stdout=stream))
            record["commands"].append("wait")
            statuses = [worker.wait() for worker in workers]
            if any(statuses):
                raise RuntimeError(f"CPU worker exits: {statuses}")
            if output and sum(p.stat().st_size for p in files) != width * height * 3 * count:
                raise RuntimeError("Incomplete CPU frame output")
            video = ["-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{width}x{height}", "-r", "24", "-i", "-"]
        else:
            result = sp.check_output(command(gpu, width, start, count, silent if output else "-"))
            record["metal"] = json.loads(result)
            if (record["metal"]["frames"] != count or record["metal"]["gpuSeconds"] <= 0
                    or record["metal"]["triangles"] < count):
                raise RuntimeError(f"Incomplete GPU work: {result}")
            video = ["-i", silent]
        if output:
            trim = f"atrim=start_sample={start * 2000}:end_sample={(start + count) * 2000},asetpts=PTS-STARTPTS"
            codec = X264 if backend == "cpu" else ["-c:v", "copy"]
            mux = command("ffmpeg", "-v", "error", "-n", *video, "-f", "f32le", "-ar", "48000",
                          "-ac", "2", "-i", audio, "-af", trim, *codec, "-c:a", "aac", "-b:a", "224k",
                          "-movflags", "+faststart", "-metadata", "title=Three Omens - Aura", output)
            if backend == "cpu":
                cat = ["cat", *map(str, files)]
                record["commands"][-1] = shlex.join(cat) + " | " + record["commands"][-1]
                with sp.Popen(cat, stdout=sp.PIPE) as pipe:
                    sp.run(mux, stdin=pipe.stdout, check=True)
                if pipe.returncode:
                    raise RuntimeError("CPU frame concatenation failed")
            else:
                sp.run(mux, check=True)
        record["seconds"] = perf_counter() - begin
        if output:
            record["decoded"] = verify(output, width, height, count)
    return record


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="new output directory")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--full", action="store_true", help="export the full paired sample once, without benchmarking")
    mode.add_argument("--benchmark-full", action="store_true", help="time all 96 frames instead of the cut")
    parser.add_argument("--baseline-gpu", type=Path, help="compare with a previous omens-gpu instead of the CPU")
    parser.add_argument("--width", type=int, default=1920)
    args = parser.parse_args()
    if args.baseline_gpu and (args.full or not args.baseline_gpu.is_file()):
        parser.error("--baseline-gpu requires an existing binary and a timed run")
    baseline = "baseline" if args.baseline_gpu else "cpu"
    if not 64 <= args.width <= 4096 or args.width % 32:
        parser.error("width must be a multiple of 32 from 64 through 4096")
    if not GPU.is_file():
        parser.error(f"build {GPU} first")
    resources = shaders(GPU)
    if args.baseline_gpu:
        resources.extend(shaders(args.baseline_gpu))
    os.environ.pop("PLAIN", None)
    start, count = (0, 96) if args.full or args.benchmark_full else (68, 18)
    out = args.directory
    if not args.baseline_gpu and not all((SOURCE / f).is_file() for f in ("omens.cpp", "render.sh")):
        parser.error("Set OMENS_SOURCE to the original film directory containing omens.cpp and render.sh. "
                     "For a standalone GPU export, run ./Samples/Omens/render.sh.")
    out.mkdir(parents=True)
    artifacts = [GPU, *resources]
    if args.baseline_gpu:
        artifacts.append(args.baseline_gpu)
        build = None
        score = [GPU, "--sound"]
    else:
        cpu = out / "omens-cpu"
        build = ["clang++", "-O3", "-std=c++20", str(SOURCE / "omens.cpp"), "-o", str(cpu)]
        sp.run(build, check=True)
        artifacts.extend([cpu, SOURCE / "render.sh"])
        score = [cpu, "sound"]
    metadata = {
        "invocation": shlex.join([sys.executable, *sys.argv]), "cpuBuild": shlex.join(build) if build else None,
        "system": platform.platform(), "cores": os.cpu_count(), "load": os.getloadavg(),
        "chip": sp.check_output(["sysctl", "-n", "machdep.cpu.brand_string"], text=True).strip(),
        "ffmpeg": sp.check_output(["ffmpeg", "-version"], text=True).splitlines()[0],
        "sha256": {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in artifacts},
        "width": args.width, "height": args.width * 9 // 16, "fps": 24, "start": start, "count": count,
    }
    (out / "metadata.json").write_text(json.dumps(metadata, indent=2))
    runs = []
    audio_hash = None
    with (out / "runs.jsonl").open("w") as log:
        for i in ([0] if args.full else range(7)):
            label = "full" if args.full else str(i) if i else "warmup"
            for stage in (["export"] if args.full else ["render", "export"]):
                order = ("gpu", baseline) if i and i % 2 == 0 else (baseline, "gpu")
                for backend in order:
                    path = out / f"{backend}-{label}.mp4" if stage == "export" else None
                    binary = args.baseline_gpu if backend == "baseline" else GPU
                    row = trial(backend, path, out, args.width, start, count, binary, score)
                    if backend != "cpu" and row["metal"]["triangles"] != count * 418484:
                        raise RuntimeError("Unexpected Omens scene triangle count")
                    row["trial"] = label
                    print(json.dumps(row), file=log, flush=True)
                    print(label, backend, stage, round(row["seconds"], 3), flush=True)
                    if path:
                        audio_hash = audio_hash or row["decoded"]["audioHash"]
                        if row["decoded"]["audioHash"] != audio_hash:
                            raise RuntimeError(f"{path}: decoded audio differs from the first export")
                    if i:
                        runs.append(row)
    if args.full:
        return
    summary = {}
    for stage in (["loop", "render", "export"] if args.baseline_gpu else ["render", "export"]):
        pair = {}
        for backend in (baseline, "gpu"):
            source = "render" if stage == "loop" else stage
            samples = [r for r in runs if r["stage"] == source and r["backend"] == backend]
            if stage == "loop":
                times = [r["metal"]["wallSeconds"] - r["metal"]["setupSeconds"] for r in samples]
            else:
                times = [r["seconds"] for r in samples]
            median = statistics.median(times)
            pair[backend] = {"seconds": times, "median": median, "range": [min(times), max(times)], "fps": count / median}
        pair["speedup"] = pair[baseline]["median"] / pair["gpu"]["median"]
        summary[stage] = pair
    report = json.dumps(summary, indent=2)
    (out / "summary.json").write_text(report)
    print(report)


if __name__ == "__main__":
    main()
