#!/bin/bash
# TestFlight: arşivle (geçici imza, yetkiler gömülü), App Store Connect anahtarıyla bulutta imzala ve yükle.
# Gizli bilgiler yalnız ortam değişkeninden gelir (GitHub Secrets); hiçbir dosyaya ya da çıktıya yazılmaz.
set -uo pipefail

KOK="$(cd "$(dirname "$0")/.." && pwd)"
SONUC="${SONUC:-$KOK/sonuc}"
GECICI="${RUNNER_TEMP:-$(mktemp -d)}"
mkdir -p "$SONUC"
cd "$KOK" || exit 1

ayar() { sed -n "s/^ *$1: *\"\{0,1\}\([^ #\"]*\).*/\1/p" project.yml | head -1; }
KIMLIK="$(ayar READCREW_KIMLIK)"
ALAN="$(ayar READCREW_ALAN_ADI)"
DERLEME_NO="${DERLEME_NO:-1}"
INCELENEBILIR="${INCELENEBILIR:-YES}"
ARSIV="$GECICI/Readcrew.xcarchive"
UYGULAMA="$ARSIV/Products/Applications/Readcrew.app"
DURUM_ARSIV=0
DURUM_YETKI=0
DURUM_YUKLEME="atlandı"

{
  echo "Kimlik: $KIMLIK"
  echo "Derleme no: $DERLEME_NO"
  echo "Safari Web Inspector: $INCELENEBILIR"
  xcodebuild -version
} > "$SONUC/ortam.txt" 2>&1

xcodebuild -project Readcrew.xcodeproj -scheme Readcrew -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$ARSIV" archive \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- AD_HOC_CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=NO \
  PROVISIONING_PROFILE_SPECIFIER= DEVELOPMENT_TEAM="${APPLE_TEAM_ID:-}" \
  CURRENT_PROJECT_VERSION="$DERLEME_NO" READCREW_INCELENEBILIR="$INCELENEBILIR" \
  > "$SONUC/arsiv.txt" 2>&1 || DURUM_ARSIV=$?

if [ "$DURUM_ARSIV" -eq 0 ]; then
  codesign -d --entitlements - --xml "$UYGULAMA" > "$SONUC/yetkiler.plist" 2>/dev/null || true
  plutil -p "$SONUC/yetkiler.plist" > "$SONUC/yetkiler.txt" 2>&1 || true
  grep -q "com.apple.developer.applesignin" "$SONUC/yetkiler.txt" || DURUM_YETKI=1
  grep -q "applinks:$ALAN" "$SONUC/yetkiler.txt" || DURUM_YETKI=1
  grep -q '"aps-environment" => "production"' "$SONUC/yetkiler.txt" || DURUM_YETKI=1
  /usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" -c "Print :CFBundleShortVersionString" -c "Print :CFBundleVersion" -c "Print :GIDClientID" \
    -c "Print :FirebaseMessagingInstallationIdEnabled" -c "Print :FirebaseMessagingAutoInitEnabled" "$UYGULAMA/Info.plist" > "$SONUC/surum.txt" 2>&1 || true
  if [ -e "$UYGULAMA/GoogleService-Info.plist" ]; then echo "Firebase ayar dosyası: var" >> "$SONUC/surum.txt"; else echo "Firebase ayar dosyası: YOK (bildirim yok)" >> "$SONUC/surum.txt"; fi
fi

if [ "$DURUM_ARSIV" -eq 0 ] && [ "$DURUM_YETKI" -eq 0 ] && [ -n "${ASC_KEY_ID:-}" ] && [ -n "${ASC_ISSUER_ID:-}" ] && [ -n "${ASC_KEY_P8:-}" ] && [ -n "${APPLE_TEAM_ID:-}" ]; then
  ANAHTAR_DIZIN="$HOME/private_keys"
  mkdir -p "$ANAHTAR_DIZIN"
  ANAHTAR="$ANAHTAR_DIZIN/AuthKey_${ASC_KEY_ID}.p8"
  printf '%s\n' "$ASC_KEY_P8" > "$ANAHTAR"
  chmod 600 "$ANAHTAR"
  trap 'rm -f "$ANAHTAR"' EXIT
  # Anahtarın biçimi doğru mu (içeriği yazılmaz; yalnız açık anahtarın izinin başı, o da gizli değil).
  {
    echo "Key ID: $ASC_KEY_ID"
    echo "PEM başı: $(grep -c -- '-----BEGIN PRIVATE KEY-----' "$ANAHTAR")  PEM sonu: $(grep -c -- '-----END PRIVATE KEY-----' "$ANAHTAR")  satır: $(grep -c . "$ANAHTAR")"
    if openssl pkey -in "$ANAHTAR" -noout >/dev/null 2>&1; then
      echo "okunabilir: evet, eğri: $(openssl pkey -in "$ANAHTAR" -noout -text 2>/dev/null | grep -m1 -o -E 'NIST CURVE: [A-Z0-9-]+|ASN1 OID: [a-z0-9]+')"
      echo "açık anahtar izi: $(openssl pkey -in "$ANAHTAR" -pubout 2>/dev/null | openssl dgst -sha256 | awk '{print substr($NF,1,16)}')"
    else
      echo "okunabilir: HAYIR (yapıştırılan yazı bir .p8 anahtarı değil ya da eksik)"
    fi
  } > "$SONUC/anahtar-denetimi.txt" 2>&1
  YETKI=(-allowProvisioningUpdates -authenticationKeyPath "$ANAHTAR" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

  secenek() {
    cat > "$GECICI/disa-$1.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>$1</string>
<key>teamID</key><string>$APPLE_TEAM_ID</string>
<key>signingStyle</key><string>automatic</string>
<key>manageAppVersionAndBuildNumber</key><false/>
<key>uploadSymbols</key><true/>
</dict></plist>
PLIST
  }

  secenek upload
  if xcodebuild -exportArchive -archivePath "$ARSIV" -exportPath "$GECICI/yukleme" \
      -exportOptionsPlist "$GECICI/disa-upload.plist" "${YETKI[@]}" > "$SONUC/yukleme.txt" 2>&1; then
    DURUM_YUKLEME="tamam (xcodebuild)"
  else
    secenek export
    if xcodebuild -exportArchive -archivePath "$ARSIV" -exportPath "$GECICI/ipa" \
        -exportOptionsPlist "$GECICI/disa-export.plist" "${YETKI[@]}" > "$SONUC/disa-aktarim.txt" 2>&1; then
      IPA="$(ls "$GECICI"/ipa/*.ipa 2>/dev/null | head -1)"
      if [ -n "$IPA" ] && (cd "$HOME" && xcrun altool --upload-app -f "$IPA" -t ios --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID") > "$SONUC/altool.txt" 2>&1; then
        DURUM_YUKLEME="tamam (altool)"
      else
        DURUM_YUKLEME="HATA (altool)"
      fi
    else
      DURUM_YUKLEME="HATA (imza)"
    fi
  fi
  find "$GECICI" "${TMPDIR:-/tmp}" -maxdepth 2 -name "*.xcdistributionlogs" -type d 2>/dev/null | head -2 | while read -r d; do
    mkdir -p "$SONUC/dagitim-gunlukleri"
    for g in "$d"/*.log; do
      [ -f "$g" ] && cp "$g" "$SONUC/dagitim-gunlukleri/" 2>/dev/null || true
    done
  done
elif [ -z "${ASC_KEY_ID:-}" ]; then
  DURUM_YUKLEME="atlandı (GitHub'da gizli bilgiler yok)"
fi

# Günlüklerde giriş belirteci (JWT) ya da anahtar kalmasın: gizle, gizlenemeyeni sil.
find "$SONUC" -type f \( -name "*.txt" -o -name "*.log" -o -name "*.plist" \) | while read -r g; do
  sed -E -i '' -e 's/(Bearer )[A-Za-z0-9._-]+/\1[gizlendi]/g' -e 's/eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/[gizlendi]/g' "$g" 2>/dev/null || true
  if grep -q -E 'eyJ[A-Za-z0-9_-]{20,}|PRIVATE KEY' "$g" 2>/dev/null; then rm -f "$g"; echo "silindi (gizli bilgi): $(basename "$g")"; fi
done

{
  echo "arsiv=$DURUM_ARSIV"
  echo "yetkiler=$([ "$DURUM_YETKI" -eq 0 ] && echo tamam || echo 'EKSİK (Sign in with Apple, site bağı ya da bildirim)')"
  head -1 "$SONUC/firebase.txt" 2>/dev/null || echo 'firebase=bilinmiyor'
  echo "yukleme=$DURUM_YUKLEME"
} | tee "$SONUC/OZET.txt"

[ "$DURUM_ARSIV" -eq 0 ] && [ "$DURUM_YETKI" -eq 0 ] && case "$DURUM_YUKLEME" in HATA*) exit 1 ;; *) exit 0 ;; esac
exit 1
