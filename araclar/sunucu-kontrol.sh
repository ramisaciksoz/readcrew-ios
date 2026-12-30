#!/bin/bash
# Uygulamanın dayandığı sunucu uçları yerinde mi (yalnız okur; çıktıya gizli bilgi yazmaz).
set -uo pipefail
ADRES="${ADRES:-https://readcrew.app}"
PAKET="${PAKET:-app.readcrew.ios}"

durum() { curl -s -o /dev/null -w '%{http_code}' --max-time 20 "$1"; }

echo "== $ADRES =="
echo "/oku: $(durum "$ADRES/oku")"
echo "/gizlilik: $(durum "$ADRES/gizlilik")"
echo "/kosullar: $(durum "$ADRES/kosullar")"
# Canlı sayfanın sürümü (denemedeki saklananSayfa ve sayfaParcalari ile karşılaştırmak için).
curl -s -o /dev/null -D - --max-time 20 -A "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 ReadcrewUygulama/1.1 (ios)" "$ADRES/oku" \
  | grep -iE '^(etag|x-sayfa-parcalari|cache-control|last-modified):' | sed 's/^/canlı \/oku /'

AASA="$(curl -s --max-time 20 "$ADRES/.well-known/apple-app-site-association")"
printf '%s' "$AASA" | python3 -c '
import json, sys
paket = sys.argv[1]
try:
    j = json.load(sys.stdin)
except Exception as e:
    print("site bağı: JSON değil", e); sys.exit(0)
uygulamalar = [a for d in j.get("applinks", {}).get("details", []) for a in d.get("appIDs", [])]
yollar = [c.get("/") for d in j.get("applinks", {}).get("details", []) for c in d.get("components", [])]
print("site bağı applinks:", [a for a in uygulamalar if a.endswith("." + paket)], "yollar:", yollar)
print("site bağı webcredentials:", [a for a in j.get("webcredentials", {}).get("apps", []) if a.endswith("." + paket)])
' "$PAKET"

curl -s --max-time 20 "$ADRES/ayarlar/giris" | python3 -c '
import json, re, sys
try:
    j = json.load(sys.stdin)
except Exception as e:
    print("/ayarlar/giris: JSON değil", e); sys.exit(0)
web = str(j.get("web_istemci") or "")
print("/ayarlar/giris: web_istemci", "var" if re.fullmatch(r"[0-9]+-[a-z0-9]+\.apps\.googleusercontent\.com", web) else "YOK",
      "| apple_id", "var" if j.get("apple_id") else "YOK", "| kayit_acik", j.get("kayit_acik"))
'
echo "Apple CDN (uygulama kurulana dek boş olabilir): $(durum "https://app-site-association.cdn-apple.com/a/v1/${ADRES#https://}")"
