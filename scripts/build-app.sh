#!/usr/bin/env bash
# Сборка dist/InterviewCopilot.app (ADR-0001 п. 2–3, plan.md P-01).
# Подпись — постоянным локальным сертификатом «InterviewCopilot Dev» (точка H-1),
# чтобы разрешения macOS не сбрасывались при пересборке.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="InterviewCopilot"
# Имя по ADR-0001 — «InterviewCopilot Dev»; при H-1 сертификат был создан как «InterviewCopilot» — принимаются оба.
if [ -n "${CODESIGN_IDENTITY:-}" ]; then
  CANDIDATES=("$CODESIGN_IDENTITY")
else
  CANDIDATES=("InterviewCopilot Dev" "InterviewCopilot")
fi
IDENTITY=""
for c in "${CANDIDATES[@]}"; do
  if security find-identity -p codesigning | grep -q "\"$c\""; then IDENTITY="$c"; break; fi
done
DIST="$ROOT/dist"
FINAL_APP="$DIST/$APP_NAME.app"
# Бандл собирается и подписывается во временной папке вне iCloud Drive: если «Рабочий стол» синхронизируется,
# File Provider добавляет расширенные атрибуты, и codesign падает («detritus not allowed»).
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/interviewcopilot-build.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/$APP_NAME.app"

if [ -z "$IDENTITY" ]; then
  IDENTITY="${CANDIDATES[0]}"
  cat >&2 <<MSG
error: сертификат подписи «${IDENTITY}» не найден в Связке ключей.
Создайте его по инструкции точки H-1 (docs/changes/COPILOT-01/plan.md):
«Связка ключей» → меню «Связка ключей» → «Ассистент сертификации» → «Создать сертификат…»,
имя «${IDENTITY}», тип удостоверения «Самоподписанный корневой», тип сертификата «Подписание кода».
MSG
  exit 1
fi

echo "==> swift build -c release"
swift build -c release --product "$APP_NAME"
BIN="$(swift build -c release --show-bin-path)/$APP_NAME"

echo "==> упаковка"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
# COPILOT-37 R-20: различимая сборка — CFBundleVersion «<базовый>.<число коммитов>» и короткий SHA (+ -dirty).
PB=/usr/libexec/PlistBuddy
BASE_BUILD="$($PB -c 'Print :CFBundleVersion' "$ROOT/Resources/Info.plist")"
COMMITS="$(git -C "$ROOT" rev-list --count HEAD)"
COMMIT="$(git -C "$ROOT" rev-parse --short=12 HEAD)"
git -C "$ROOT" diff --quiet HEAD -- 2>/dev/null || COMMIT="$COMMIT-dirty"
$PB -c "Set :CFBundleVersion ${BASE_BUILD%%.*}.$COMMITS" "$APP/Contents/Info.plist"
$PB -c "Add :ICGitCommit string $COMMIT" "$APP/Contents/Info.plist"
echo "==> сборка ${BASE_BUILD%%.*}.$COMMITS ($COMMIT)"

# Ресурсы приложения (pricing.json и т.п.) и пример профиля для первого запуска (R-21).
# Скрытые файлы (.DS_Store и т.п.) в пакет не попадают (COPILOT-37 R-21).
find "$ROOT/Resources" -maxdepth 1 -type f ! -name Info.plist ! -name '.*' -exec cp {} "$APP/Contents/Resources/" \;
# Язык интерфейса (COPILOT-10): en.lproj — перевод, ru.lproj — ключи как есть.
for lproj in "$ROOT"/Resources/*.lproj; do cp -R "$lproj" "$APP/Contents/Resources/"; done
cp -R "$ROOT/Resources/TestCall" "$APP/Contents/Resources/TestCall"
cp -R "$ROOT/Resources/Interviewer" "$APP/Contents/Resources/Interviewer"
mkdir -p "$APP/Contents/Resources/TestCall/audio"
cp "$ROOT/evals/audio/test-call/"*.wav "$APP/Contents/Resources/TestCall/audio/"
cp -R "$ROOT/profile.example" "$APP/Contents/Resources/profile.example"
cp "$ROOT/models.sha256" "$APP/Contents/Resources/models.sha256"
cp "$ROOT/parakeet-models.json" "$APP/Contents/Resources/parakeet-models.json"

# Иконка рисуется самим приложением (ParrotIcon), затем iconutil собирает .icns.
"$BIN" --export-iconset "$STAGE/AppIcon.iconset"
iconutil -c icns "$STAGE/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

# Нативные библиотеки (whisper/llama XCFramework), если есть, кладутся в Frameworks.
BIN_DIR="$(dirname "$BIN")"
# Ресурсы FluidAudio относятся к синтезу речи LuxTTS. Parakeet их не использует;
# модели ASR находятся в Application Support, поэтому bundle TTS сюда не копируется.
if compgen -G "$BIN_DIR/*.framework" > /dev/null; then
  mkdir -p "$APP/Contents/Frameworks"
  cp -R "$BIN_DIR"/*.framework "$APP/Contents/Frameworks/"
fi

# Служебные файлы Finder из скопированных папок (lproj, TestCall, profile.example) — тоже вон (R-21).
find "$APP" -name '.DS_Store' -delete
if find "$APP" -name '.DS_Store' | grep -q .; then echo "ОШИБКА: .DS_Store в пакете" >&2; exit 1; fi

echo "==> подпись «${IDENTITY}»"
xattr -cr "$APP"
if [ -d "$APP/Contents/Frameworks" ]; then
  find "$APP/Contents/Frameworks" -maxdepth 1 -name "*.framework" -exec \
    codesign --force --sign "$IDENTITY" --timestamp=none {} \;
fi
codesign --force --sign "$IDENTITY" --timestamp=none \
  --identifier com.itmax04.interviewcopilot "$APP"
codesign --verify --strict "$APP"

mkdir -p "$DIST"
rm -rf "$FINAL_APP"
ditto --noextattr --noqtn "$APP" "$FINAL_APP"
# COPILOT-37 R-16: строгая глубокая проверка — по фактическому пути после копирования. Посторонние атрибуты
# (com.apple.FinderInfo от Finder / iCloud Drive) снимаются перед проверкой; если они вернулись — сборка падает.
xattr -cr "$FINAL_APP"
codesign --verify --deep --strict "$FINAL_APP"
codesign -dvv "$FINAL_APP" 2>&1 | grep -E "^Identifier|^Authority" || true

echo "OK: $FINAL_APP"
