#!/usr/bin/env bash
# Прогон evals (evals/README.md): scripts/run-evals.sh [bank|turn|turn-glue|turn-manual|filter-text|exam-followup|memory|gluing|materials|materials-law|materials-tech|materials-<set>-<level>|filter|voice|stt-dense]  (без аргумента — все наборы).
# Результат: сводка в stdout и JSON-лог в evals/results/ (в Git не попадает). Код возврата 1, если порог не выполнен.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
swift build -c release --product copilot-eval >/dev/null
BIN="$(swift build -c release --show-bin-path)/copilot-eval"
mkdir -p evals/results
STAMP="$(date +%Y-%m-%d-%H%M%S)"
# materials-law / materials-tech (COPILOT-35 R-06): `materials --set law|tech`, report-only (exit 0) until thresholds are recorded in evals/README.md; not in the default list.
# materials-<it|law|tech>-<free|standard|strict|materialsOnly> (COPILOT-36 AC-03): `materials --set S --level L`, adds a `materials-level` line with the level's R-06 hint budget; not in the default list.
# gluing (COPILOT-41 R-06): the glued-word detector on evals/gluing/catalog.jsonl with the macOS uk + ru spell checker.
# filter-text — без моделей; filter (Parakeet + Silero), voice (CAM++) и stt-dense (Parakeet) — отдельно: scripts/run-evals.sh filter voice stt-dense
suites=("${@:-turn turn-glue turn-manual bank filter-text exam-followup memory materials gluing}")
status=0
for suite in ${suites[@]}; do
  out="evals/results/$suite-$STAMP.txt"
  # turn-glue (COPILOT-22): the same `turn` eval on evals/turn/glue.jsonl; every case must pass.
  # turn-manual (COPILOT-26 R-14): manual mode on evals/turn/manual.jsonl (presses and «?» safety net); every case must pass.
  if [ "$suite" = "turn-glue" ]; then cmd=("$BIN" turn evals/turn/glue.jsonl); elif [ "$suite" = "turn-manual" ]; then cmd=("$BIN" turn evals/turn/manual.jsonl); elif [ "$suite" = "materials-law" ]; then cmd=("$BIN" materials --set law); elif [ "$suite" = "materials-tech" ]; then cmd=("$BIN" materials --set tech); elif [[ "$suite" =~ ^materials-(it|law|tech)-(free|standard|strict|materialsOnly)$ ]]; then cmd=("$BIN" materials --set "${BASH_REMATCH[1]}" --level "${BASH_REMATCH[2]}"); else cmd=("$BIN" "$suite"); fi
  if "${cmd[@]}" | tee "$out"; then :; else status=1; fi
done
exit $status
