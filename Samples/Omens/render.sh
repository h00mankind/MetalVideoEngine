#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'HELP'
Usage: render.sh [OUTPUT.mp4]

Build omens-gpu and render all 96 frames at 1920x1080 with stereo sound.
The default output is ./omens-aura.mp4. Choose a new file in an existing directory.
Requires the MetalVideoEngine build dependencies and FFmpeg with AAC support.
HELP
}

fail() { echo "render.sh: $*" >&2; exit 1; }

if (( $# > 1 )); then usage >&2; exit 2; fi
case ${1-} in
    -h|--help) usage; exit 0 ;;
esac
output=${1-omens-aura.mp4}
[[ $output == *.mp4 ]] || fail "Choose an output name ending in .mp4."
[[ $output == /* ]] || output="$PWD/$output"
[[ ! -e $output && ! -L $output ]] || fail "Output already exists: $output"
command -v swift >/dev/null || fail "Install the Swift toolchain to build omens-gpu."
command -v ffmpeg >/dev/null || fail "Install FFmpeg with AAC support."

root=$(CDPATH= cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d "${output%/*}/.omens.XXXXXXXX") || fail "Choose a writable output directory."
trap 'rm -rf "$tmp"' EXIT

swift build --package-path "$root" -c release --product omens-gpu
renderer="$root/.build/release/omens-gpu"
"$renderer" 1920 0 96 "$tmp/silent.mp4"
"$renderer" --sound | ffmpeg -v error -n -i "$tmp/silent.mp4" -f f32le -ar 48000 -ac 2 -i pipe:0 \
    -af 'atrim=start_sample=0:end_sample=192000,asetpts=PTS-STARTPTS' \
    -c:v copy -c:a aac -b:a 224k -movflags +faststart -metadata 'title=Three Omens - Aura' "$tmp/film.mp4" ||
    fail "Could not combine the score and video. Check FFmpeg AAC support and available disk space."

# Publish only a complete film. Refuse to replace a file created during the render.
mv -n "$tmp/film.mp4" "$output"
[[ ! -e "$tmp/film.mp4" ]] || fail "Output already exists: $output"
echo "Wrote $output"
