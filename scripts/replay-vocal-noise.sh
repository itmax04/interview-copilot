#!/usr/bin/env bash
# COPILOT-32 R-13: fixtures for `copilot-eval noise-bench` (and the P-04 replay test).
# Downloads six ESC-50 clips (cough, laughter, breathing) from GitHub at a pinned commit into a fresh temporary
# folder, checks each file against the SHA256 in evals/noise-bench/cases.json, then moves them to
# evals/audio/noise-bench/ (git-ignored). Questions are synthesised with macOS `say` (Milena / Lesya / Samantha).
# Usage: scripts/replay-vocal-noise.sh            fixtures + bench (policy current)
#        scripts/replay-vocal-noise.sh --fixtures fixtures only
#        scripts/replay-vocal-noise.sh --replay-test  fixtures + the VocalNoiseReplayTests replay (needs ffmpeg)
set -euo pipefail
cd "$(dirname "$0")/.."
manifest=evals/noise-bench/cases.json
out=evals/audio/noise-bench
mkdir -p "$out"
base=https://raw.githubusercontent.com/karolpiczak/ESC-50/33c8ce9eb2cf0b1c2f8bcf322eb349b6be34dbb6/audio
download="$(mktemp -d)"
trap 'rm -rf "$download"' EXIT

# id sha256 pairs from the manifest (python -I: no imports from the working directory).
python3 -I -c 'import json,sys; [print(n["id"], n["sha256"]) for n in json.load(open(sys.argv[1]))["noise"]]' "$manifest" |
while read -r id sum; do
    if [ -f "$out/$id.wav" ] && [ "$(shasum -a 256 "$out/$id.wav" | cut -d' ' -f1)" = "$sum" ]; then continue; fi
    curl -fsSL --retry 2 "$base/$id.wav" -o "$download/$id.wav"
    got="$(shasum -a 256 "$download/$id.wav" | cut -d' ' -f1)"
    if [ "$got" != "$sum" ]; then echo "SHA256 mismatch for $id: $got" >&2; exit 1; fi
    mv "$download/$id.wav" "$out/$id.wav"
done

python3 -I -c 'import json,sys; [print(s["id"], s["voice"], s["text"]) for s in json.load(open(sys.argv[1]))["speech"]]' "$manifest" |
while read -r id voice text; do
    [ -f "$out/$id.wav" ] || say -v "$voice" --file-format=WAVE --data-format=LEI16@16000 -o "$out/$id.wav" "$text"
done
echo "noise-bench fixtures: $(ls "$out" | wc -l | tr -d ' ') files in $out"

case "${1:-}" in
--fixtures) ;;
--replay-test)
    say -v Milena -o "$download/question.aiff" 'Как вас зовут?'
    say -v Lesya -o "$download/followup.aiff" 'А чому?'
    for id in question followup; do
        ffmpeg -loglevel error -y -i "$download/$id.aiff" -af 'volume=-28dB' -ar 16000 "$out/$id.wav"
    done
    VOCAL_NOISE_FIXTURES="$PWD/$out" swift test --filter VocalNoiseReplayTests ;;
*) swift run -c release copilot-eval noise-bench ;;
esac
