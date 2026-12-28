#!/bin/bash
# Firebase'in iOS ayar dosyası (GoogleService-Info.plist) depoda durmaz (depo herkese açık). Bulut derlemede
# GitHub › Settings › Secrets › Actions › FIREBASE_IOS_PLIST'ten yazılır: değer dosyanın kendisi ya da base64'ü.
# İçerik hiçbir çıktıya yazılmaz; sonuc/firebase.txt'ye yalnız denetimin sonucu ve gizli olmayan kimlikler gider.
# Gizli bilgi yoksa derleme bildirimsiz sürer (köprüde bildirim nesnesi olmaz).
set -uo pipefail

KOK="$(cd "$(dirname "$0")/.." && pwd)"
SONUC="${SONUC:-$KOK/sonuc}"
HEDEF="$KOK/Readcrew/Destek/GoogleService-Info.plist"
mkdir -p "$SONUC"
ayar() { sed -n "s/^ *$1: *\"\{0,1\}\([^ #\"]*\).*/\1/p" "$KOK/project.yml" | head -1; }
KIMLIK="$(ayar READCREW_KIMLIK)"
rm -f "$HEDEF"

if [ -z "${FIREBASE_IOS_PLIST:-}" ]; then
  echo "firebase=yok (GitHub'da FIREBASE_IOS_PLIST yok: bu derlemede bildirim yok)" | tee "$SONUC/firebase.txt"
  exit 0
fi

GECICI="$(mktemp)"
trap 'rm -f "$GECICI"' EXIT
if grep -q -E '<\?xml|<plist' <<< "${FIREBASE_IOS_PLIST:0:200}"; then
  printf '%s' "$FIREBASE_IOS_PLIST" > "$GECICI"
else
  printf '%s' "$FIREBASE_IOS_PLIST" | tr -d ' \r\n\t' | base64 --decode > "$GECICI" 2>/dev/null || true
fi

oku() { /usr/libexec/PlistBuddy -c "Print :$1" "$GECICI" 2>/dev/null; }
HATA=""
plutil -lint "$GECICI" >/dev/null 2>&1 || HATA="dosya bir plist değil (yapıştırılan yazı eksik ya da bozuk)"
if [ -z "$HATA" ]; then
  [ "$(oku BUNDLE_ID)" = "$KIMLIK" ] || HATA="BUNDLE_ID '$(oku BUNDLE_ID)', uygulamanınki '$KIMLIK'"
  [ -n "$(oku API_KEY)" ] || HATA="${HATA:+$HATA; }API_KEY yok"
  case "$(oku GOOGLE_APP_ID)" in *:ios:*) ;; *) HATA="${HATA:+$HATA; }GOOGLE_APP_ID bir iOS uygulamasının değil" ;; esac
  [ "$(oku IS_GCM_ENABLED)" = "true" ] || HATA="${HATA:+$HATA; }IS_GCM_ENABLED true değil"
fi

if [ -n "$HATA" ]; then
  echo "firebase=HATA ($HATA)" | tee "$SONUC/firebase.txt"
  exit 1
fi

cp "$GECICI" "$HEDEF"
echo "firebase=var (paket: $(oku BUNDLE_ID), proje: $(oku PROJECT_ID), uygulama: $(oku GOOGLE_APP_ID), gönderen: $(oku GCM_SENDER_ID))" | tee "$SONUC/firebase.txt"
