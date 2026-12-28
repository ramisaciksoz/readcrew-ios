#!/bin/bash
# Bulut derlemenin sonuçlarını (sonuc/) ci-sonuc dalına yazar; her türden son 3 çalışma kalır.
set -uo pipefail

KOK="$(cd "$(dirname "$0")/.." && pwd)"
SONUC="${SONUC:-$KOK/sonuc}"
DAL="ci-sonuc"
ON_EK="${ON_EK:-calisma}"
ETIKET="$ON_EK-$(printf '%04d' "${GITHUB_RUN_NUMBER:-0}")-$(git -C "$KOK" rev-parse --short HEAD)"
UZAK="https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_REPOSITORY}.git"

mkdir -p "$SONUC"
GECICI="$(mktemp -d)"
cd "$GECICI" || exit 1
git init -q -b "$DAL"
git config user.name "readcrew-ci"
git config user.email "readcrew-ci@users.noreply.github.com"
if git fetch -q --depth 1 "$UZAK" "$DAL" 2>/dev/null; then
  git checkout -q FETCH_HEAD -- . 2>/dev/null || true
fi

mkdir -p "$ETIKET"
cp -R "$SONUC"/. "$ETIKET"/
# Son bekçi (depo herkese açık): Google API anahtarı, özel anahtar ya da giriş belirteci içeren dosya gönderilmez.
grep -r -l -I -E 'AIza[0-9A-Za-z_-]{30,}|PRIVATE KEY|eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}\.' "$ETIKET" 2>/dev/null | while read -r g; do
  rm -f "$g"
  echo "gönderilmedi (gizli bilgi olabilir): ${g#"$ETIKET"/}"
done
find "$ETIKET" -name 'GoogleService-Info.plist' -delete 2>/dev/null || true
ESKILER="$(ls -1d "$ON_EK"-* 2>/dev/null | sort)"
SAYI="$(printf '%s\n' "$ESKILER" | grep -c . || true)"
SIL=$((SAYI - 3))
if [ "$SIL" -gt 0 ]; then
  printf '%s\n' "$ESKILER" | head -n "$SIL" | while read -r eski; do rm -rf "$eski"; done
fi
if [ "$ON_EK" = "calisma" ]; then printf '%s\n' "$ETIKET" > SON.txt; else printf '%s\n' "$ETIKET" > "SON-$ON_EK.txt"; fi

git add -A
git commit -q -m "CI sonuçları: $ETIKET"
git push -q -f "$UZAK" "HEAD:refs/heads/$DAL"
echo "Sonuçlar $DAL dalında: $ETIKET"
