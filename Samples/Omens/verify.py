#!/usr/bin/env python3
"""Check the release sample against CPU output, before and after encoding."""
import argparse
import json
import math
import os
import subprocess as sp
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np

from bench import GPU, SOURCE, shaders, verify

W, H = 1920, 1080


def check_frame_order(folder):
    # Exercise the initial fill, buffer reuse and final drain around the flash.
    with TemporaryDirectory(dir=folder) as tmp:
        for count in (1, 2, 3, 5):
            start = 74 - count
            movie = Path(tmp) / f"{count}.mp4"
            sp.check_output([GPU, "640", str(start), str(count), movie])
            data = sp.check_output(["ffmpeg", "-v", "error", "-xerror", "-i", movie,
                                    "-vf", "scale=in_color_matrix=bt709", "-pix_fmt", "bgra",
                                    "-f", "rawvideo", "-"])
            decoded = np.frombuffer(data, np.uint8).reshape(count, 360, 640, 4)[:, :, :, :3]
            for i in range(count):
                probe = sp.check_output([GPU, "640", str(start + i), "1", "--probe"])
                ref = np.frombuffer(probe, np.uint8).reshape(360, 640, 4)[:, :, :3].astype(np.float32)
                mse = [float(np.mean((frame - ref)**2)) for frame in decoded]
                if np.argmin(mse) != i or mse[i] > 160:
                    raise RuntimeError(f"Wrong frame {i} in {count}-frame export, errors {mse}")


def previous_frame(baseline, frame):
    def read(binary):
        bgra = sp.check_output([binary, str(W), str(frame), "1", "--probe"])
        return np.frombuffer(bgra, np.uint8).reshape(H, W, 4)[:, :, 2::-1]
    return errors(read(baseline), read(GPU), frame)


def raw_frame(cpu, frame):
    args = [str(W), str(H), str(frame), "1"]
    rgb = sp.check_output([cpu, *args])
    command = [GPU, str(W), str(frame), "1", "--probe"]
    bgra = sp.check_output(command)
    if bgra != sp.check_output(command):
        raise RuntimeError(f"GPU frame {frame} changed on repeat")
    a = np.frombuffer(rgb, np.uint8).reshape(H, W, 3)
    b = np.frombuffer(bgra, np.uint8).reshape(H, W, 4)[:, :, 2::-1]
    return errors(a, b, frame)


def errors(a, b, frame):
    err = np.abs(a.astype(np.float32) - b)
    mse = float(np.mean(err * err))
    return {"frame": frame, "mae": float(err.mean()), "max": int(err.max()),
            "p99": float(np.percentile(err, 99)), "psnr": 10 * math.log10(255**2 / max(1e-12, mse))}


def compare(movie, reference, folder):
    metrics = {}
    for measure, key in [("ssim", "All"), ("psnr", "psnr_avg")]:
        # Paths with filter syntax characters are avoided by running in the report directory.
        sp.run(["ffmpeg", "-v", "error", "-xerror", "-i", movie.resolve(), "-i", reference.resolve(),
                "-filter_complex", f"[0:v][1:v]{measure}=stats_file={measure}.txt:shortest=1",
                "-an", "-f", "null", "-"], cwd=folder, check=True)
        rows = (folder / f"{measure}.txt").read_text().splitlines()
        if len(rows) != 96:
            raise RuntimeError(f"Expected 96 {measure} measurements")
        values = [float(line.split(key + ":")[1].split()[0]) for line in rows]
        metrics[measure] = {"meanOfFrames": float(np.mean(values)), "min": min(values),
                            "worstFrame": int(np.argmin(values))}
    return metrics


def motion(movie):
    data = sp.check_output(["ffmpeg", "-v", "error", "-xerror", "-i", movie, "-vf",
                            "scale=480:270:flags=area,format=gray", "-f", "rawvideo", "-"])
    frames = np.frombuffer(data, np.uint8).reshape(96, 270, 480).astype(np.float32)
    return np.diff(frames, axis=0)


def similarity(a, b):
    energy = np.sqrt((a*a).sum(axis=(1, 2)) * (b*b).sum(axis=(1, 2)))
    return (a*b).sum(axis=(1, 2)) / np.maximum(energy, 1e-9)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("film", type=Path, help="output of bench.py --full at 1920")
    parser.add_argument("--original", type=Path, default=SOURCE.parent / "omens-aura.mp4")
    parser.add_argument("--baseline-gpu", type=Path, help="compare all 96 raw frames with a previous omens-gpu")
    args = parser.parse_args()
    os.environ.pop("PLAIN", None)
    shaders(GPU)
    if args.baseline_gpu:
        shaders(args.baseline_gpu)
    folder = args.film
    gpu = folder / "gpu-full.mp4"
    cpu = folder / "cpu-full.mp4"
    tracks = {k: verify(p, W, H, 96) for k, p in
              [("original", args.original), ("cpu", cpu), ("gpu", gpu)]}
    if len({t["audioHash"] for t in tracks.values()}) != 1:
        raise RuntimeError("Decoded score mismatch")
    check_frame_order(folder)
    metrics = compare(gpu, args.original, folder)
    ref = motion(args.original)
    candidate = motion(gpu)
    agreement = similarity(ref, candidate)
    shifted = similarity(ref, np.roll(candidate, 1, axis=0))
    probes = [raw_frame(folder / "omens-cpu", i) for i in (0, 13, 24, 41, 56, 68, 72, 73, 76, 95)]
    report = {"tracks": tracks, "decoded": metrics, "rawRGB": probes,
              "motion": {"cosineByTransition": agreement.tolist(), "mean": float(agreement.mean()),
                         "min": float(agreement.min()), "worstEndFrame": int(agreement.argmin()) + 1,
                         "oneFrameOffsetMean": float(shifted.mean())}}
    if args.baseline_gpu:
        old = [previous_frame(args.baseline_gpu, i) for i in range(96)]
        report["againstPreviousGPU"] = old
    (folder / "comparison.json").write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2))
    if args.baseline_gpu and any(p["mae"] > 0.35 or p["psnr"] < 50 for p in old):
        raise RuntimeError("Raw image differs from the previous GPU renderer")
    if (min(p["psnr"] for p in probes) < 42 or max(p["mae"] for p in probes) > 0.6
            or metrics["ssim"]["min"] < 0.90 or metrics["psnr"]["min"] < 30
            or agreement.mean() < 0.90 or agreement.mean() < shifted.mean() + 0.2):
        raise RuntimeError("Image or motion differs from the reference")
    comparison = folder / "cpu-left-gpu-right.mp4"
    with TemporaryDirectory(dir=folder) as tmp:
        movie = Path(tmp) / comparison.name
        sp.run(["ffmpeg", "-v", "error", "-xerror", "-i", args.original, "-i", gpu,
                "-filter_complex", "[0:v][1:v]hstack=inputs=2,scale=1920:540[out]",
                "-map", "[out]", "-map", "1:a", "-c:v", "libx264", "-preset", "fast", "-crf", "14",
                "-c:a", "copy", movie], check=True)
        movie.replace(comparison)


if __name__ == "__main__":
    main()
