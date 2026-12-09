#!/usr/bin/env bash
# Самопроверка scripts/secret-scan.sh (COPILOT-37 R-15): во временном Git-репозитории — вымышленные значения каждого
# поддерживаемого формата ключа, email и телефон. Сканер должен найти каждое и не напечатать ни одного значения.
# Значения собираются во время запуска, поэтому в этом файле их нет (сам репозиторий проверку проходит).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

rnd() { python3 -c 'import secrets, string, sys; print("".join(secrets.choice(string.ascii_letters + string.digits) for _ in range(int(sys.argv[1]))), end="")' "$1"; }
values=(
  "AI""za$(rnd 35)"
  "sk-""ant-$(rnd 40)"
  "sk""-$(rnd 40)"
  "gsk""_$(rnd 52)"
  "csk""-$(rnd 48)"
  "fake.person""@""mail-$(rnd 6).test"
  "+380 ""(67) ""123 45 67"
)

mkdir -p "$TMP/repo/scripts"
cp "$ROOT/scripts/secret-scan.sh" "$TMP/repo/scripts/"
cd "$TMP/repo"
git init -q
i=0
for v in "${values[@]}"; do i=$((i + 1)); printf 'value = "%s"\n' "$v" > "file$i.txt"; done

set +e
out="$(scripts/secret-scan.sh --no-history 2>&1)"
code=$?
set -e

fail=0
[ "$code" -ne 0 ] || { echo "FAIL: сканер вернул 0"; fail=1; }
i=0
for v in "${values[@]}"; do
  i=$((i + 1))
  grep -q "file$i.txt:" <<<"$out" || { echo "FAIL: не найдено значение формата #$i"; fail=1; }
  if grep -qF -- "$v" <<<"$out"; then echo "FAIL: значение формата #$i напечатано без маски"; fail=1; fi
  # Хвост значения (последние 8 символов) тоже не должен появиться.
  if grep -qF -- "${v: -8}" <<<"$out"; then echo "FAIL: хвост значения формата #$i напечатан"; fail=1; fi
done
[ "$fail" -eq 0 ] && echo "PASS: ${#values[@]} форматов найдены и замаскированы"
exit "$fail"
