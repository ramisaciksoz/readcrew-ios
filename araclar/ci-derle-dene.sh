#!/bin/bash
# Bulutta (GitHub Actions, macOS): birim testleri, simülatör için derleme, uygulama paketinin içeriği,
# iPhone ve iPad simülatöründe açılış denemeleri (ekran görüntüsü + sayfadan ölçüm). Sonuçlar sonuc/ klasörüne.
set -uo pipefail

KOK="$(cd "$(dirname "$0")/.." && pwd)"
SONUC="${SONUC:-$KOK/sonuc}"
ayar() { sed -n "s/^ *$1: *\"\{0,1\}\([^ #\"]*\).*/\1/p" "$KOK/project.yml" | head -1; }
PAKET="$(ayar READCREW_KIMLIK)"
ALAN="$(ayar READCREW_ALAN_ADI)"
ESKI="$(ayar READCREW_ESKI_ALAN_ADI)"
BEKLE="${BEKLE:-20}"
mkdir -p "$SONUC"
cd "$KOK" || exit 1

DURUM_DERLEME=0
DURUM_TEST=0
DURUM_PAKET=0

{
  echo "== Xcode =="
  xcodebuild -version
  echo
  echo "== Runner =="
  sw_vers
} > "$SONUC/ortam.txt" 2>&1

CIHAZLAR="$(xcrun simctl list devices available -j)"
IPHONE_SATIR="$(echo "$CIHAZLAR" | python3 araclar/cihaz-sec.py iPhone)"
IPAD_SATIR="$(echo "$CIHAZLAR" | python3 araclar/cihaz-sec.py iPad)"
IPHONE="${IPHONE_SATIR%%|*}"
IPAD="${IPAD_SATIR%%|*}"
{
  echo
  echo "== Simülatörler =="
  echo "iPhone: $IPHONE_SATIR"
  echo "iPad:   $IPAD_SATIR"
} >> "$SONUC/ortam.txt"
cat "$SONUC/ortam.txt"

if [ -z "$IPHONE" ]; then
  echo "iPhone simülatörü bulunamadı" | tee "$SONUC/HATA.txt"
  exit 1
fi

echo "== Ses ve dosya betikleri (sahte WebKit ortamında) =="
DURUM_SES=0
node araclar/ses-betigi-dene.js > "$SONUC/ses-betigi.txt" 2>&1 || DURUM_SES=$?
node araclar/dosya-betigi-dene.js >> "$SONUC/ses-betigi.txt" 2>&1 || DURUM_SES=$?
node araclar/kopru-betigi-dene.js >> "$SONUC/ses-betigi.txt" 2>&1 || DURUM_SES=$?
cat "$SONUC/ses-betigi.txt"

echo "== Birim testleri =="
xcodebuild test \
  -project Readcrew.xcodeproj -scheme Readcrew \
  -destination "platform=iOS Simulator,id=$IPHONE" \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO > "$SONUC/birim-testleri.txt" 2>&1
DURUM_TEST=$?
grep -E "error:|Test Case .*(passed|failed)|Executed|\*\* TEST" "$SONUC/birim-testleri.txt" | tail -n 80

echo "== Derleme =="
xcodebuild build \
  -project Readcrew.xcodeproj -scheme Readcrew -configuration Debug \
  -destination "platform=iOS Simulator,id=$IPHONE" \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO > "$SONUC/derleme.txt" 2>&1
DURUM_DERLEME=$?
grep -E "error:|warning:|\*\* BUILD" "$SONUC/derleme.txt" | sort -u | tail -n 80

UYGULAMA="build/Build/Products/Debug-iphonesimulator/Readcrew.app"
if [ "$DURUM_DERLEME" -ne 0 ] || [ ! -d "$UYGULAMA" ]; then
  echo "derleme=$DURUM_DERLEME test=$DURUM_TEST paket=atlandı" > "$SONUC/OZET.txt"
  exit 1
fi

echo "== Uygulama paketi =="
{
  for oge in "GoogleSignIn_GoogleSignIn.bundle/google@3x.png" "PrivacyInfo.xcprivacy" "tr.lproj/InfoPlist.strings" "en.lproj/InfoPlist.strings" "Assets.car"; do
    if [ -e "$UYGULAMA/$oge" ]; then echo "var: $oge"; else echo "YOK: $oge"; echo "eksik" > "$SONUC/.paket-eksik"; fi
  done
  if grep -q '^firebase=var' "$SONUC/firebase.txt" 2>/dev/null; then
    if [ -e "$UYGULAMA/GoogleService-Info.plist" ]; then echo "var: GoogleService-Info.plist"; else echo "YOK: GoogleService-Info.plist"; echo "eksik" > "$SONUC/.paket-eksik"; fi
  else
    echo "bildirim yok: Firebase ayar dosyası yok (GitHub › Secrets › FIREBASE_IOS_PLIST)"
  fi
  for anahtar in CFBundleIdentifier GIDClientID ReadcrewAlanAdi ReadcrewEskiAlanAdi WKAppBoundDomains CFBundleURLTypes:0:CFBundleURLSchemes:0 \
      FirebaseMessagingInstallationIdEnabled FirebaseMessagingAutoInitEnabled FirebaseAppDelegateProxyEnabled; do
    deger="$(/usr/libexec/PlistBuddy -c "Print :$anahtar" "$UYGULAMA/Info.plist" 2>&1 | tr '\n' ' ')"
    echo "$anahtar = $deger"
    case "$deger" in *'$('*|*"Does Not Exist"*) echo "çözülmemiş: $anahtar"; echo "eksik" > "$SONUC/.paket-eksik" ;; esac
  done
} | tee "$SONUC/paket.txt"
[ -f "$SONUC/.paket-eksik" ] && DURUM_PAKET=1 && rm -f "$SONUC/.paket-eksik"

resim() {
  local cihaz="$1" ad="$2"
  xcrun simctl io "$cihaz" screenshot "$SONUC/$ad.png" >/dev/null 2>&1 || return 0
  sips -s format jpeg -s formatOptions 72 -Z 1500 "$SONUC/$ad.png" --out "$SONUC/$ad.jpg" >/dev/null 2>&1 && rm -f "$SONUC/$ad.png"
}

dene() {
  local cihaz="$1" etiket="$2"
  shift 2
  echo "== $etiket simülatörü =="
  xcrun simctl boot "$cihaz" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$cihaz" -b >/dev/null 2>&1 || true
  xcrun simctl install "$cihaz" "$UYGULAMA"
  xcrun simctl privacy "$cihaz" grant microphone "$PAKET" >/dev/null 2>&1 || true
  xcrun simctl privacy "$cihaz" grant camera "$PAKET" >/dev/null 2>&1 || true
  local oge tur yol
  for oge in "$@"; do
    tur="${oge%%:*}"
    yol=""
    case "$oge" in *:*) yol="${oge#*:}" ;; esac
    local ek=()
    [ -n "$yol" ] && ek+=(-readcrewYol "$yol")
    xcrun simctl terminate "$cihaz" "$PAKET" >/dev/null 2>&1 || true
    sleep 2
    xcrun simctl launch "$cihaz" "$PAKET" -AppleLanguages "(tr)" -AppleLocale tr_TR \
      -readcrewDeneme YES -readcrewTur "$tur" ${ek[@]+"${ek[@]}"} >/dev/null
    # konusma: telefonun sesiyle okuma denemeleri (sesler, kelime sınırları, cancel, pause/resume) uzun sürer.
    case "$tur" in
      konusma|yerel) sleep $((BEKLE + 80)) ;;
      medya) sleep $((BEKLE + 15)) ;;   # kart "çalıyor"ken üç <audio> (kesinti denemesi)
      *) sleep "$BEKLE" ;;
    esac
    # Yavaş makinede (Intel) kayıt geç yazılabiliyor (30 Ara: iPhone'da "canli" iki kez kayıtsız kaldı): gelmediyse
    # en çok 60 sn daha bekle.
    local kap kayit ek_sure=0
    kap="$(xcrun simctl get_app_container "$cihaz" "$PAKET" data 2>/dev/null)"
    kayit="$kap/Documents/deneme-$tur.json"
    while [ -n "$kap" ] && [ ! -f "$kayit" ] && [ "$ek_sure" -lt 60 ]; do sleep 2; ek_sure=$((ek_sure + 2)); done
    [ "$ek_sure" -gt 0 ] && echo "$etiket $tur: kayıt için $ek_sure sn fazladan beklendi"
    resim "$cihaz" "$etiket-$tur"
  done
  sleep 3
  local veri
  veri="$(xcrun simctl get_app_container "$cihaz" "$PAKET" data 2>/dev/null)"
  for dosya in "$veri"/Documents/deneme-*.json; do
    [ -f "$dosya" ] && cp "$dosya" "$SONUC/$etiket-$(basename "$dosya")"
  done
  xcrun simctl spawn "$cihaz" log show --last 20m --info --debug --style compact --predicate "subsystem == \"$PAKET\"" > "$SONUC/$etiket-gunluk.txt" 2>&1 || true
  xcrun simctl shutdown "$cihaz" >/dev/null 2>&1 || true
}

ADRES="https://$ALAN" PAKET="$PAKET" bash araclar/sunucu-kontrol.sh > "$SONUC/sunucu-kontrol.txt" 2>&1 || true

# "yerel": aynı denemeler iPhone'un kendi ses motoruyla (YerelSes). İkisi de derle.yml'nin "denemeler" girdisiyle istenir.
# "konusma" (telefonun sesi: sesler, kelime sınırları, cancel, pause/resume) istenince eklenir: simülatörde
# 29 Ara 2026'da iki kez kayıt yazamadan takıldı (WebKit 304944: initializeVoiceList bekletebiliyor).
IPHONE_DENEMELER="${IPHONE_DENEMELER:-canli dis gizlilik:/gizlilik davet:/oku?davet=DENEME${ESKI:+ eskiad:https://$ESKI/oku}}"
IPAD_DENEMELER="${IPAD_DENEMELER:-canli}"
# shellcheck disable=SC2086
dene "$IPHONE" iphone $IPHONE_DENEMELER
if [ -n "$IPAD" ]; then
  # shellcheck disable=SC2086
  dene "$IPAD" ipad $IPAD_DENEMELER
fi

echo "derleme=$DURUM_DERLEME test=$DURUM_TEST paket=$DURUM_PAKET ses=$DURUM_SES" > "$SONUC/OZET.txt"
ls -la "$SONUC"
[ "$DURUM_TEST" -eq 0 ] && [ "$DURUM_PAKET" -eq 0 ] && [ "$DURUM_SES" -eq 0 ] || exit 1
exit 0
