#!/usr/bin/env python3
"""COPILOT-31 R-02: synthetic audio for `copilot-eval stt-prompt` (macOS `say`, 16 kHz mono WAV).

uk — Lesya, ru — Milena. Text — fictional exam questions from evals/stt-prompt/cases.json.
Output: evals/audio/stt-prompt/<id>.wav (not in Git).
COPILOT-42 R-06: `--cases <json>` reads another case file (evals/stt-prompt/it-cases.json); ids are unique across files.
"""
import json
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
CASES = ROOT / "evals" / "stt-prompt" / "cases.json"
OUT = ROOT / "evals" / "audio" / "stt-prompt"
VOICES = {"uk": "Lesya", "ru": "Milena", "en": "Samantha"}


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    path = pathlib.Path(sys.argv[sys.argv.index("--cases") + 1]) if "--cases" in sys.argv else CASES
    cases = json.loads(path.read_text(encoding="utf-8"))["cases"]
    with tempfile.TemporaryDirectory() as tmp:
        for case in cases:
            aiff = pathlib.Path(tmp) / f"{case['id']}.aiff"
            wav = OUT / f"{case['id']}.wav"
            subprocess.run(["say", "-v", VOICES[case["language"]], "-o", str(aiff), case["text"]], check=True)
            subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1", str(aiff), str(wav)], check=True)
            print(wav.name)


if __name__ == "__main__":
    main()
