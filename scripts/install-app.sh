#!/usr/bin/env bash
# Копия собранного пакета в другое место (например, ~/Desktop) — COPILOT-37 R-16.
# Копирует без расширенных атрибутов и карантина, снимает остатки и проверяет подпись строго и глубоко
# именно по пути назначения. Ненулевой код — копия не прошла `codesign --verify --deep --strict`.
#   scripts/install-app.sh [назначение]   (по умолчанию ~/Desktop/InterviewCopilot.app)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/dist/InterviewCopilot.app"
DEST="${1:-$HOME/Desktop/InterviewCopilot.app}"

[ -d "$SRC" ] || { echo "Нет $SRC — сначала scripts/build-app.sh" >&2; exit 1; }
if pgrep -xq InterviewCopilot; then echo "Закройте InterviewCopilot перед заменой копии" >&2; exit 1; fi

rm -rf "$DEST"
ditto --noextattr --noqtn "$SRC" "$DEST"
xattr -cr "$DEST"
codesign --verify --deep --strict "$DEST"
echo "OK: $DEST (codesign --verify --deep --strict)"
