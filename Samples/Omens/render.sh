#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'HELP'
Usage: render.sh [OUTPUT.mp4]

Build omens-gpu and render all 96 frames at 1920x1080 with stereo sound.
The default output is ./omens-aura.mp4. Choose a new file in an existing directory.
Requires an Apple silicon Mac, macOS 14 or later and the Swift toolchain.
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

root=$(CDPATH= cd "$(dirname "$0")/../.." && pwd)
swift build --package-path "$root" -c release --product omens-gpu
"$root/.build/release/omens-gpu" "$output"
echo "Wrote $output"
