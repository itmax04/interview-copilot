#!/usr/bin/env python3
"""COPILOT-19 STT bake-off: compare Parakeet v3 and Whisper variants on live-call question audio (spec R-06, R-08, R-09).

Commands (Python 3 standard library only; models are run through `copilot-eval`):
  collect [--source scripted|real]   copy new WAV+sidecar pairs from question-audio/ into stt-bakeoff/clips/ and append
                                     draft references to stt-bakeoff/references.tsv (verified=no until the owner sets yes)
  run [--profile DIR] [--synthetic-only] [--candidates a,b] [--date YYYY-MM-DD]
                                     decode every verified clip (and the synthetic sets) with every candidate, write per-clip
                                     results (WITH texts) into stt-bakeoff/results/ and a numbers-only report into
                                     evals/results/stt-bakeoff-<date>.md
  self-test                          WER, bootstrap and decision-rule checks on toy data (no models needed)

Everything with text or audio stays in ~/Library/Application Support/InterviewCopilot/stt-bakeoff/ (override with
INTERVIEWCOPILOT_HOME). Nothing from there is printed; the report carries numbers and synthetic script ids only (R-11).
"""
import argparse
import csv
import datetime
import json
import math
import os
import random
import re
import shutil
import statistics
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LANGS = ["uk", "ru", "en"]
MIN_LIVE_CLIPS = 15           # R-09
REL_IMPROVEMENT = 0.15        # R-09 (a)
MIN_BOOTSTRAP_SHARE = 0.95    # R-09 (b)
BUDGET_P90_MS = {"F": 500, "P": 3000}   # R-09 (c)
MAX_PEAK_MEM_MB = 1200        # R-09 (d)
BOOTSTRAP_RESAMPLES = 10_000
BOOTSTRAP_SEED = 19


# ---------------------------------------------------------------- WER (mirrors Sources/CopilotCore/STT/WordErrorRate.swift)
def words(text):
    t = text.lower().replace("ё", "е").replace("’", "'").replace("ʼ", "'")
    return re.findall(r"(?:[^\W_]|')+", t)


def errors(reference, hypothesis):
    r, h = words(reference), words(hypothesis)
    if not r:
        return len(h)
    if not h:
        return len(r)
    previous = list(range(len(h) + 1))
    for i in range(1, len(r) + 1):
        row = [i] + [0] * len(h)
        for j in range(1, len(h) + 1):
            row[j] = min(previous[j] + 1, row[j - 1] + 1, previous[j - 1] + (0 if r[i - 1] == h[j - 1] else 1))
        previous = row
    return previous[len(h)]


def wer(rows):
    ref = sum(r["words"] for r in rows)
    return sum(r["errors"] for r in rows) / ref if ref else float("nan")


def term_found(term, hypothesis):
    t, h = words(term), words(hypothesis)
    return bool(t) and any(h[i:i + len(t)] == t for i in range(len(h) - len(t) + 1))


# ---------------------------------------------------------------- statistics
def percentile90(values):
    s = sorted(values)
    return s[max(0, math.ceil(0.9 * len(s)) - 1)] if s else float("nan")


def bootstrap_share(cand_errors, base_errors, resamples=BOOTSTRAP_RESAMPLES, seed=BOOTSTRAP_SEED):
    """Paired bootstrap over clips: share of resamples where the candidate has strictly fewer word errors than the baseline
    (same clips, so the reference word count is the same on both sides)."""
    n = len(cand_errors)
    assert n == len(base_errors) and n > 0
    rng = random.Random(seed)
    wins = 0
    for _ in range(resamples):
        c = b = 0
        for _ in range(n):
            i = rng.randrange(n)
            c += cand_errors[i]
            b += base_errors[i]
        wins += c < b
    return wins / resamples


# ---------------------------------------------------------------- decision rule R-09 (pure)
def decide_slot(slot, baseline, candidates, n_live_clips):
    """baseline: {name, wer}. candidates: [{name, wer, share, p90_ms, peak_mem_mb}] (live clips only).
    Returns {winner, reason, checks}. Footprint of the built app (<= 1.5 GB) is checked by the owner at H-2."""
    if n_live_clips < MIN_LIVE_CLIPS:
        return {"winner": None, "reason": f"too few verified live clips ({n_live_clips} < {MIN_LIVE_CLIPS}): report only", "checks": {}}
    checks, passing = {}, []
    for c in candidates:
        a = c["wer"] <= baseline["wer"] * (1 - REL_IMPROVEMENT)
        b = c["share"] >= MIN_BOOTSTRAP_SHARE
        cc = c["p90_ms"] <= BUDGET_P90_MS[slot]
        d = c["peak_mem_mb"] <= MAX_PEAK_MEM_MB
        checks[c["name"]] = {"a_wer_15pct": a, "b_bootstrap": b, "c_p90": cc, "d_mem": d}
        if a and b and cc and d:
            passing.append(c)
    if not passing:
        return {"winner": None, "reason": "no candidate passes all of (a)-(d)", "checks": checks}
    best = min(passing, key=lambda c: c["wer"])
    return {"winner": best["name"], "reason": "passes (a)-(d); lowest WER among passing", "checks": checks}


def decide_cross(language, parakeet, whisper_candidates, n_live_clips):
    """Whisper vs Parakeet in ru/en: never applied automatically (R-09); returns names held for the owner at H-2."""
    if language not in ("ru", "en") or n_live_clips < MIN_LIVE_CLIPS:
        return []
    held = []
    for c in whisper_candidates:
        if (c["wer"] <= parakeet["wer"] * (1 - REL_IMPROVEMENT) and c["share"] >= MIN_BOOTSTRAP_SHARE
                and c["p90_ms"] <= BUDGET_P90_MS["P"] and c["peak_mem_mb"] <= MAX_PEAK_MEM_MB):
            held.append(c["name"])
    return held


# ---------------------------------------------------------------- paths
def home():
    env = os.environ.get("INTERVIEWCOPILOT_HOME")
    return Path(env) if env else Path.home() / "Library/Application Support/InterviewCopilot"


def bake_dir():
    return home() / "stt-bakeoff"


def models_dir():
    env = os.environ.get("INTERVIEWCOPILOT_MODELS_DIR")
    return Path(env) if env else home() / "models"


def ensure_private_dir(path):
    path.mkdir(parents=True, exist_ok=True, mode=0o700)
    os.chmod(path, 0o700)


def exclude_from_backup(path):
    subprocess.run(["tmutil", "addexclusion", str(path)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def write_private(path, data, binary=False):
    old = os.umask(0o077)
    try:
        with open(path, "wb" if binary else "w", **({} if binary else {"encoding": "utf-8"})) as f:
            f.write(data)
        os.chmod(path, 0o600)
    finally:
        os.umask(old)


def prepare_bake_dir():
    root = bake_dir()
    existed = root.exists()
    ensure_private_dir(root)
    for sub in ("clips", "results"):
        ensure_private_dir(root / sub)
    if not existed:
        exclude_from_backup(root)
    return root


# ---------------------------------------------------------------- candidates
WHISPER_FILES = {
    "whisper-small": "ggml-small-q5_1.bin",
    "whisper-medium": "ggml-medium-q5_0.bin",
    "whisper-turbo": "ggml-large-v3-turbo-q5_0.bin",
    "whisper-large-v3": "ggml-large-v3-q5_0.bin",
}
PARAKEET_DIR = "parakeet-tdt-0.6b-v3"
BASE_F, BASE_P = "parakeet", "whisper-turbo"


def candidate_spec(name):
    """name -> (command, model path, slot, vocab?) ; slot F = Parakeet whole-clip decode, P = Whisper precise text."""
    if name == "parakeet":
        return "stt-parakeet", models_dir() / PARAKEET_DIR, "F", False
    vocab = name.endswith("+vocab")
    base = name[:-6] if vocab else name
    return "stt", models_dir() / WHISPER_FILES[base], "P", vocab


def build_cli():
    subprocess.run(["swift", "build", "-c", "release", "--product", "copilot-eval"], cwd=ROOT, check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    out = subprocess.check_output(["swift", "build", "-c", "release", "--show-bin-path"], cwd=ROOT, text=True).strip()
    return Path(out) / "copilot-eval"


LINE = re.compile(r"(.+?) audio_s=([\d.]+) elapsed_ms=([\d.]+) lang=(\w+) .*?text=(.*)")


def decode(cli, command, model, clips, language, vocab_dir):
    """One copilot-eval invocation (model loaded once). The first clip is decoded twice and the first result dropped (warm-up),
    so latency numbers are model-loaded decodes. Returns (rows, peak_mem_mb)."""
    args = [str(cli), command, str(model)] + [str(c["path"]) for c in [clips[0]] + clips] + ["--lang", language]
    if command == "stt":
        args.append("--full-context")
        if vocab_dir:
            args += ["--vocab-profile", str(vocab_dir)]
    log = subprocess.run(args, cwd=ROOT, capture_output=True, text=True)
    if log.returncode != 0:
        raise RuntimeError(f"copilot-eval exit {log.returncode}: {log.stderr.strip()[-200:]}")
    parsed, peak = [], None
    for line in log.stdout.splitlines():
        m = LINE.match(line)
        if m:
            parsed.append((float(m[2]), float(m[3]), m[5].strip()))
        m2 = re.match(r"peak_mem_mb=(\d+)", line)
        if m2:
            peak = float(m2[1])
    if len(parsed) != len(clips) + 1 or peak is None:
        raise RuntimeError(f"incomplete output: {len(parsed)} results for {len(clips) + 1} decodes")
    rows = []
    for clip, (audio_s, elapsed, text) in zip(clips, parsed[1:]):
        rows.append({"clip": clip["id"], "language": language, "source": clip["source"], "audio_s": audio_s, "elapsed_ms": elapsed,
                     "text": text, "reference": clip["reference"], "errors": errors(clip["reference"], text),
                     "words": len(words(clip["reference"])), "terms": clip.get("terms", [])})
    return rows, peak


# ---------------------------------------------------------------- clip sets
def read_references():
    path = bake_dir() / "references.tsv"
    if not path.exists():
        return []
    with open(path, encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f, delimiter="\t"))


def script_items():
    return json.loads((ROOT / "evals/stt-bakeoff/script.json").read_text(encoding="utf-8"))


def live_clips():
    clips = []
    script = {s["id"]: s for s in script_items()}
    for r in read_references():
        if r.get("verified", "").strip().lower() != "yes":
            continue
        path = bake_dir() / "clips" / r["file"]
        if not path.exists():
            continue
        terms = script.get(r.get("script_id", ""), {}).get("terms", []) if r["source"] == "scripted" else []
        clips.append({"id": r["file"], "path": path, "language": r["language"], "source": r["source"],
                      "reference": r["reference"], "terms": terms})
    return clips


def synthetic_clips():
    clips = []
    fixtures = (ROOT / "scripts/make-audio-fixtures.sh").read_text(encoding="utf-8")
    for name, text in re.findall(r'^make\s+(\S+)\s+\S+\s+"(.*)"\s*$', fixtures, re.M):
        path = ROOT / "evals/audio" / f"{name}.wav"
        if path.exists():
            clips.append({"id": f"audio/{name}", "path": path, "language": name.split("-")[0], "source": "synthetic",
                          "reference": text, "terms": []})
    dense = ROOT / "evals/stt-dense/texts.json"
    if dense.exists():
        for id_, _voice, text in json.loads(dense.read_text(encoding="utf-8")):
            path = ROOT / "evals/audio/stt-dense" / f"{id_}-full.wav"
            if path.exists():
                clips.append({"id": f"dense/{id_}", "path": path, "language": id_[:2], "source": "synthetic",
                              "reference": text, "terms": []})
    names = [c["path"].name for c in clips]
    assert len(names) == len(set(names)), "clip file names must be unique"
    return clips


# ---------------------------------------------------------------- collect
def cmd_collect(args):
    src = home() / "question-audio"
    root = prepare_bake_dir()
    if not src.exists():
        print("collect: NOT RUN — question-audio/ does not exist (nothing saved yet)")
        return 2
    refs = read_references()
    known = {r["file"] for r in refs}
    # COPILOT-32 R-12: discarded noise segments (`…-d<utt>.wav`) live in the same folder but are not questions.
    new = sorted(p for p in src.glob("*.wav") if p.name not in known and not p.stem.rsplit("-", 1)[-1].startswith("d"))
    if not new:
        print("collect: no new clips")
        return 0
    cli = build_cli()
    script = script_items()
    for p in new:
        side = p.with_suffix(".json")
        lang = "en"
        if side.exists():
            lang = json.loads(side.read_text()).get("language", "en")
            shutil.copy(side, root / "clips" / side.name)
            os.chmod(root / "clips" / side.name, 0o600)
        write_private(root / "clips" / p.name, p.read_bytes(), binary=True)
        # draft: scripted -> closest script line to the whisper-turbo text; real -> the strongest engine's text
        engine = "whisper-large-v3" if args.source == "real" and candidate_spec("whisper-large-v3")[1].exists() else BASE_P
        _, model, _, _ = candidate_spec(engine)
        clip = {"id": p.name, "path": root / "clips" / p.name, "source": args.source, "reference": ""}
        text = decode(cli, "stt", model, [clip], lang if lang in LANGS else "en", None)[0][0]["text"]
        reference, script_id = text, ""
        if args.source == "scripted":
            pool = [s for s in script if s["language"] == lang] or script
            best = min(pool, key=lambda s: errors(s["text"], text) / max(1, len(words(s["text"]))))
            if errors(best["text"], text) / max(1, len(words(best["text"]))) <= 0.5:
                reference, script_id = best["text"], best["id"]
        refs.append({"file": p.name, "language": lang, "source": args.source, "verified": "no",
                     "reference": " ".join(reference.split()), "script_id": script_id})
    out = ["file\tlanguage\tsource\tverified\treference\tscript_id"]
    out += ["\t".join(r[k] for k in ("file", "language", "source", "verified", "reference", "script_id")) for r in refs]
    write_private(root / "references.tsv", "\n".join(out) + "\n")
    counts = {l: sum(1 for r in refs if r["language"] == l) for l in LANGS}
    print(f"collect: added {len(new)} clips; total per language {counts}; set verified=yes in references.tsv after checking")
    return 0


# ---------------------------------------------------------------- run
def stats_for(rows):
    ok = [r for r in rows]
    elapsed = [r["elapsed_ms"] for r in ok]
    term_rows = [r for r in ok if r["terms"]]
    found = sum(term_found(t, r["text"]) for r in term_rows for t in r["terms"])
    total_terms = sum(len(r["terms"]) for r in term_rows)
    with_terms = [r for r in ok if r["terms"]]
    without = [r for r in ok if not r["terms"]]
    return {
        "clips": len(ok), "ref_words": sum(r["words"] for r in ok), "wer": wer(ok),
        "term_recall": (found / total_terms) if total_terms else None,
        "wer_with_terms": wer(with_terms) if with_terms else None, "wer_without_terms": wer(without) if without else None,
        "median_ms": statistics.median(elapsed) if elapsed else float("nan"), "p90_ms": percentile90(elapsed),
        "rtf": (sum(elapsed) / 1000) / sum(r["audio_s"] for r in ok) if ok else float("nan"),
    }


def fmt(v, pct=False, nd=1):
    if v is None:
        return "–"
    if isinstance(v, float) and math.isnan(v):
        return "n/a"
    return f"{v * 100:.{nd}f}%" if pct else f"{v:.{nd}f}"


def cmd_run(args):
    cli = build_cli()
    live = [] if args.synthetic_only else live_clips()
    clips = live + synthetic_clips()
    if not clips:
        print("run: NOT RUN — no clips")
        return 2
    vocab_dir = Path(args.profile) if args.profile else ROOT / "profile.example"
    wanted = args.candidates.split(",") if args.candidates else ["parakeet", "whisper-small", "whisper-medium", "whisper-turbo",
                                                                  "whisper-large-v3", "whisper-turbo+vocab"]
    results, status, peaks = {}, {}, {}

    def run_candidate(name):
        command, model, _slot, vocab = candidate_spec(name)
        if not model.exists():
            status[name] = f"NOT RUN — model file missing ({model.name})"
            return
        rows = []
        for lang in LANGS:
            batch = [c for c in clips if c["language"] == lang]
            if not batch:
                continue
            try:
                r, peak = decode(cli, command, model, batch, lang, vocab_dir if vocab else None)
            except Exception as e:  # noqa: BLE001 — recorded, run goes on
                status[name] = f"FAILED ({lang}): {str(e)[:120]}"
                return
            rows += r
            peaks[(name, lang)] = peak
        results[name] = rows
        status[name] = "ok"

    for name in wanted:
        print(f"run: {name} …", flush=True)
        run_candidate(name)
    # "<best Whisper by WER>+vocab" (R-03): best plain Whisper overall on live clips (all clips when there are no live ones)
    plain = [n for n in results if n.startswith("whisper-") and not n.endswith("+vocab")]
    if plain and not args.candidates:
        pool = lambda n: [r for r in results[n] if r["source"] != "synthetic"] or results[n]  # noqa: E731
        best = min(plain, key=lambda n: wer(pool(n)))
        if best == BASE_P:
            status[f"{best}+vocab (best Whisper)"] = f"same as {BASE_P}+vocab"
        else:
            print(f"run: {best}+vocab …", flush=True)
            run_candidate(f"{best}+vocab")

    stamp = args.date or datetime.date.today().isoformat()
    root = prepare_bake_dir()
    raw = [dict(r, candidate=n, peak_mem_mb=peaks.get((n, r["language"]))) for n, rows in results.items() for r in rows]
    write_private(root / "results" / f"run-{stamp}.json", json.dumps(raw, ensure_ascii=False, indent=1))
    report = build_report(stamp, results, status, peaks, live, args.synthetic_only)
    out = ROOT / "evals/results"
    out.mkdir(parents=True, exist_ok=True)
    (out / f"stt-bakeoff-{stamp}.md").write_text(report, encoding="utf-8")
    print(report)
    return 0


def build_report(stamp, results, status, peaks, live, synthetic_only):
    lines = [f"# STT bake-off {stamp} (COPILOT-19)", "",
             "Numbers only. Texts, references and audio stay in `stt-bakeoff/` on the Mac.", ""]
    n_live = {l: sum(1 for c in live if c["language"] == l) for l in LANGS}
    lines += [f"Verified live clips per language: {n_live} (R-09 needs ≥ {MIN_LIVE_CLIPS} per language)." if not synthetic_only
              else "Synthetic-only run: no live clips, no decisions (D1).", "", "## Candidates", "",
              "| Candidate | Status |", "|---|---|"] + [f"| {n} | {s} |" for n, s in status.items()] + [""]
    groups = ["live", "synthetic"]
    for group in groups:
        lines += [f"## {group} clips", "",
                  "| Candidate | Lang | Clips | Ref words | WER | WER with terms | WER no terms | Term recall | Median ms | p90 ms | RTF | Peak MB |",
                  "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|"]
        for name, rows in results.items():
            for lang in LANGS:
                sel = [r for r in rows if r["language"] == lang and ((r["source"] != "synthetic") == (group == "live"))]
                if not sel:
                    continue
                s = stats_for(sel)
                lines.append(f"| {name} | {lang} | {s['clips']} | {s['ref_words']} | {fmt(s['wer'], True)} | {fmt(s['wer_with_terms'], True)} | "
                             f"{fmt(s['wer_without_terms'], True)} | {fmt(s['term_recall'], True)} | {fmt(s['median_ms'], nd=0)} | "
                             f"{fmt(s['p90_ms'], nd=0)} | {fmt(s['rtf'], nd=2)} | {fmt(peaks.get((name, lang)), nd=0)} |")
        lines.append("")
    lines += ["## Decision (R-09)", ""]
    for lang in LANGS:
        live_rows = {n: sorted([r for r in rows if r["language"] == lang and r["source"] != "synthetic"], key=lambda r: r["clip"])
                     for n, rows in results.items()}
        count = n_live[lang]
        if not count or BASE_P not in live_rows or not live_rows[BASE_P]:
            lines.append(f"- {lang}: {count} verified live clips — report only, no change.")
            continue
        base_rows = live_rows[BASE_P]
        cands = []
        for n, rows in live_rows.items():
            if n in (BASE_P, "parakeet") or not rows:
                continue
            share = bootstrap_share([r["errors"] for r in rows], [r["errors"] for r in base_rows])
            s = stats_for(rows)
            cands.append({"name": n, "wer": s["wer"], "share": share, "p90_ms": s["p90_ms"], "peak_mem_mb": peaks.get((n, lang), float("inf"))})
        d = decide_slot("P", {"name": BASE_P, "wer": wer(base_rows)}, cands, count)
        lines.append(f"- {lang}, slot P (baseline {BASE_P}, WER {fmt(wer(base_rows), True)}, {count} clips): "
                     f"**{d['winner'] or 'no change'}** — {d['reason']}")
        for c in cands:
            lines.append(f"  - {c['name']}: WER {fmt(c['wer'], True)} ({fmt(1 - c['wer'] / wer(base_rows), True)} better), bootstrap {c['share']:.3f}, "
                         f"p90 {fmt(c['p90_ms'], nd=0)} ms, peak {fmt(c['peak_mem_mb'], nd=0)} MB → {d['checks'].get(c['name'])}")
        if live_rows.get("parakeet"):
            pk = live_rows["parakeet"]
            wc = []
            for c in cands:
                rows = live_rows[c["name"]]
                wc.append(dict(c, share=bootstrap_share([r["errors"] for r in rows], [r["errors"] for r in pk])))
            held = decide_cross(lang, {"name": "parakeet", "wer": wer(pk)}, wc, count)
            lines.append(f"  - vs Parakeet (WER {fmt(wer(pk), True)}): " + (f"HOLD for the owner at H-2: {', '.join(held)}" if held else "no Whisper candidate qualifies"))
    lines += ["", "App footprint with a new model (≤ 1.5 GB, R-09 d) is checked at H-2 with `scripts/footprint-monitor.sh`.", ""]
    return "\n".join(lines)


# ---------------------------------------------------------------- self-test
def self_test():
    ok = True

    def check(name, cond):
        nonlocal ok
        print(("PASS " if cond else "FAIL ") + name)
        ok &= bool(cond)

    # WER (same normalisation as WordErrorRate.swift)
    check("wer identical", errors("Hello, World!", "hello world") == 0)
    check("wer substitution", errors("a b c d", "a x c d") == 1)
    check("wer deletion+insertion", errors("a b c", "a c d") == 2)
    check("wer empty hypothesis", errors("a b c", "") == 3)
    check("wer empty reference", errors("", "a b") == 2)
    check("wer yo/ye and apostrophe", errors("Всё pam’yat", "все pam'yat") == 0)
    check("wer uses words not chars", words("Don't stop-now_x") == ["don't", "stop", "now", "x"])
    check("wer aggregate", abs(wer([{"errors": 1, "words": 4}, {"errors": 0, "words": 6}]) - 0.1) < 1e-9)
    check("term found multiword", term_found("GitHub Actions", "налаштувати github actions швидше"))
    check("term missing", not term_found("Kubernetes", "кубернетес"))
    check("p90", percentile90(list(range(1, 11))) == 9)

    # Bootstrap
    win = bootstrap_share([0] * 20, [3] * 20)
    check("bootstrap clear win >= 0.95", win >= 0.95)
    tie = bootstrap_share([1, 2, 0, 3] * 5, [1, 2, 0, 3] * 5)
    check("bootstrap tie < 0.95", tie < 0.95)
    rng = random.Random(1)
    base = [rng.randint(0, 5) for _ in range(15)]
    noisy = [max(0, b + rng.choice([-1, 0, 1])) for b in base]
    check("bootstrap noise < 0.95", bootstrap_share(noisy, base) < 0.95)
    check("bootstrap deterministic", bootstrap_share(noisy, base) == bootstrap_share(noisy, base))

    # Decision rule
    base_t = {"name": "whisper-turbo", "wer": 0.20}
    good = {"name": "whisper-large-v3", "wer": 0.10, "share": 0.99, "p90_ms": 2500, "peak_mem_mb": 1100}
    d = decide_slot("P", base_t, [good], 20)
    check("rule: win", d["winner"] == "whisper-large-v3")
    check("rule: too few clips", decide_slot("P", base_t, [good], 14)["winner"] is None)
    check("rule: only 10% better", decide_slot("P", base_t, [dict(good, wer=0.18)], 20)["winner"] is None)
    check("rule: bootstrap below 0.95", decide_slot("P", base_t, [dict(good, share=0.90)], 20)["winner"] is None)
    check("rule: over latency budget", decide_slot("P", base_t, [dict(good, p90_ms=3500)], 20)["winner"] is None)
    check("rule: slot F budget 500", decide_slot("F", base_t, [dict(good, p90_ms=600)], 20)["winner"] is None)
    check("rule: over memory", decide_slot("P", base_t, [dict(good, peak_mem_mb=1300)], 20)["winner"] is None)
    two = decide_slot("P", base_t, [good, dict(good, name="whisper-medium+vocab", wer=0.08)], 20)
    check("rule: lowest WER among passing", two["winner"] == "whisper-medium+vocab")
    check("rule: exactly 15% passes", decide_slot("P", base_t, [dict(good, wer=0.17)], 15)["winner"] == "whisper-large-v3")
    pk = {"name": "parakeet", "wer": 0.20}
    check("cross: whisper beats parakeet in ru -> hold", decide_cross("ru", pk, [good], 20) == ["whisper-large-v3"])
    check("cross: en -> hold", decide_cross("en", pk, [good], 20) == ["whisper-large-v3"])
    check("cross: uk never held", decide_cross("uk", pk, [good], 20) == [])
    check("cross: too few clips", decide_cross("ru", pk, [good], 10) == [])
    check("cross: not better -> nothing", decide_cross("ru", pk, [dict(good, wer=0.19)], 20) == [])
    print("self-test:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("collect")
    c.add_argument("--source", choices=["scripted", "real"], default="scripted")
    r = sub.add_parser("run")
    r.add_argument("--profile", help="profile folder for the vocabulary prompt (default: profile.example)")
    r.add_argument("--synthetic-only", action="store_true")
    r.add_argument("--candidates")
    r.add_argument("--date")
    sub.add_parser("self-test")
    args = ap.parse_args()
    sys.exit({"collect": cmd_collect, "run": cmd_run, "self-test": lambda a: self_test()}[args.cmd](args))


if __name__ == "__main__":
    main()
