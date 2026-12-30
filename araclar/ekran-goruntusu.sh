#!/bin/bash
# Mağaza ekran görüntüleri (LiveInk'teki betikten): iPhone orta boy (Apple'ın zorunlu iPhone boyu, 6.3") ve iPad 13"
# simülatöründe uygulama sitenin vitrin kipini açar (https://readcrew.app/oku?vitrin=<ekran>&dil=<dil>&tema=<tema>).
# Giriş yok, şifre yok: vitrin örnek verilerle çizilir. Uygulama sayfa data-vitrin-hazir="1" deyince kayıt yazar,
# betik ondan sonra tam çözünürlüklü PNG alır. Adlar magaza.yml'nin beklediği gibi: <cihaz>-<dil>-<sıra>.png
set -uo pipefail

KOK="$(cd "$(dirname "$0")/.." && pwd)"
SONUC="${SONUC:-$KOK/sonuc}"
ayar() { sed -n "s/^ *$1: *\"\{0,1\}\([^ #\"]*\).*/\1/p" "$KOK/project.yml" | head -1; }
PAKET="$(ayar READCREW_KIMLIK)"
EKRANLAR="${EKRANLAR:-kitaplik kelime cumle dinle sohbet pratik ilerleme}"
DILLER="${DILLER:-tr en}"
TEMA="${TEMA:-koyu}"
CIHAZ_TURLERI="${CIHAZ_TURLERI:-iphone63 ipad13}"
EN_COK_BEKLE="${EN_COK_BEKLE:-75}"
mkdir -p "$SONUC"
cd "$KOK" || exit 1

{
  xcodebuild -version
  sw_vers
  echo "ekranlar: $EKRANLAR | diller: $DILLER | tema: $TEMA | cihazlar: $CIHAZ_TURLERI"
} > "$SONUC/ortam.txt" 2>&1

xcodebuild build -project Readcrew.xcodeproj -scheme Readcrew -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build CODE_SIGNING_ALLOWED=NO \
  > "$SONUC/derleme.txt" 2>&1 || { echo "derleme olmadı" | tee "$SONUC/HATA.txt"; tail -n 40 "$SONUC/derleme.txt"; exit 1; }
UYGULAMA="build/Build/Products/Debug-iphonesimulator/Readcrew.app"

CIHAZLAR="$(xcrun simctl list devices available -j)"
echo "$CIHAZLAR" | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"]; print("\n".join(sorted({c["name"] for k,v in d.items() if "iOS" in k for c in v})))' > "$SONUC/simulatorler.txt" 2>&1 || true
cihaz_bul() {
  case "$1" in
    iphone69) echo "$CIHAZLAR" | python3 araclar/cihaz-sec.py iPhone 'Pro Max$' ;;
    iphone63) echo "$CIHAZLAR" | python3 araclar/cihaz-sec.py iPhone 'Pro$' ;;
    ipad13) echo "$CIHAZLAR" | python3 araclar/cihaz-sec.py iPad 'iPad Pro 13' ;;
  esac
}

case "$TEMA" in acik) GORUNUM=light ;; *) GORUNUM=dark ;; esac

hazirla() {
  local cihaz="$1"
  xcrun simctl boot "$cihaz" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$cihaz" -b >/dev/null 2>&1 || true
  xcrun simctl ui "$cihaz" appearance "$GORUNUM" >/dev/null 2>&1 || true
  xcrun simctl status_bar "$cihaz" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 --operatorName " " --batteryState discharging --batteryLevel 100 >/dev/null 2>&1 || true
  xcrun simctl install "$cihaz" "$UYGULAMA"
}

# Ekran adı "<vitrin>[+<ses bandı>[+<tema>[+<bandın yeri>]]]" olabilir: ör. dinle+bekliyor+acik+alt
# (ses bandı: bekliyor | uyari | cokKisik, sonuna Cubuk: "Sesi aç"a basılmış; yer: oynatici (varsayılan) | ust | ustAlti | alt).
# Bandın yerine: oneri ("Ses robot gibi mi?"), rehber (sesi güzelleştirme rehberi), sesayar (Dinleme ayarları, Telefon seçili).
cek() {
  local cihaz="$1" ad="$2" dil="$3" sira="$4" girdi="$5" yer veri kayit ekran bant="" tema="$TEMA" bantyeri="" parca
  local IFS_ESKI="$IFS"
  IFS='+' read -r -a parca <<< "$girdi"
  IFS="$IFS_ESKI"
  ekran="${parca[0]}"
  [ "${#parca[@]}" -gt 1 ] && bant="${parca[1]}"
  [ "${#parca[@]}" -gt 2 ] && [ -n "${parca[2]}" ] && tema="${parca[2]}"
  [ "${#parca[@]}" -gt 3 ] && bantyeri="${parca[3]}"
  local ek=()
  [ -n "$bant" ] && ek+=(-readcrewSesBandi "$bant")
  [ -n "$bantyeri" ] && ek+=(-readcrewSesBandiYeri "$bantyeri")
  case "$tema" in acik) xcrun simctl ui "$cihaz" appearance light >/dev/null 2>&1 || true ;; *) xcrun simctl ui "$cihaz" appearance dark >/dev/null 2>&1 || true ;; esac
  case "$dil" in tr) yer="tr_TR" ;; *) yer="en_US" ;; esac
  xcrun simctl terminate "$cihaz" "$PAKET" >/dev/null 2>&1 || true
  veri="$(xcrun simctl get_app_container "$cihaz" "$PAKET" data 2>/dev/null)"
  kayit="$veri/Documents/deneme-vitrin.json"
  rm -f "$kayit"
  sleep 1
  xcrun simctl launch "$cihaz" "$PAKET" -AppleLanguages "($dil)" -AppleLocale "$yer" \
    -readcrewDeneme YES -readcrewTur vitrin -readcrewYol "/oku?vitrin=$ekran&dil=$dil&tema=$tema" ${ek[@]+"${ek[@]}"} >/dev/null
  local gecen=0
  while [ ! -f "$kayit" ] && [ "$gecen" -lt "$EN_COK_BEKLE" ]; do sleep 1; gecen=$((gecen + 1)); done
  sleep 1
  xcrun simctl io "$cihaz" screenshot --type=png "$SONUC/$ad-$dil-$sira.png" >/dev/null 2>&1 \
    || echo "$ad-$dil-$sira ($ekran) çekilemedi" >> "$SONUC/HATA.txt"
  if [ -f "$kayit" ]; then
    cp "$kayit" "$SONUC/$ad-$dil-$sira.json"
    grep -q '"vitrin_hazir" : true' "$kayit" || echo "$ad-$dil-$sira ($ekran): sayfa hazır demedi" >> "$SONUC/UYARI.txt"
    grep -q '"vitrin_hata"' "$kayit" && echo "$ad-$dil-$sira ($ekran): sayfa hata dedi (görüntüyü kullanma)" >> "$SONUC/UYARI.txt"
  else
    echo "$ad-$dil-$sira ($ekran): kayıt gelmedi ($EN_COK_BEKLE sn)" >> "$SONUC/UYARI.txt"
  fi
  printf '%s-%s-%s %s\n' "$ad" "$dil" "$sira" "$girdi" >> "$SONUC/sira.txt"
}

for ad in $CIHAZ_TURLERI; do
  satir="$(cihaz_bul "$ad")"
  if [ -z "$satir" ]; then echo "$ad: simülatör yok" | tee -a "$SONUC/UYARI.txt"; continue; fi
  cihaz="${satir%%|*}"
  echo "== $ad: $satir ==" | tee -a "$SONUC/ortam.txt"
  hazirla "$cihaz"
  for dil in $DILLER; do
    sira=0
    for ekran in $EKRANLAR; do
      sira=$((sira + 1))
      cek "$cihaz" "$ad" "$dil" "$sira" "$ekran"
    done
  done
  xcrun simctl shutdown "$cihaz" >/dev/null 2>&1 || true
done

for f in "$SONUC"/*.png; do
  [ -f "$f" ] && printf '%s %s\n' "$(basename "$f")" "$(sips -g pixelWidth -g pixelHeight "$f" | awk '/pixel/ {printf "%s ", $2}')"
done | tee "$SONUC/boyutlar.txt"
[ -f "$SONUC/UYARI.txt" ] && cat "$SONUC/UYARI.txt"
ls -la "$SONUC"
exit 0
