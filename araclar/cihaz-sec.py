import json
import re
import sys

tur = sys.argv[1] if len(sys.argv) > 1 else "iPhone"
desen_istek = sys.argv[2] if len(sys.argv) > 2 else None  # örn. "Pro$": Pro Max değil, Pro (Apple'ın zorunlu orta boyu)
veri = json.load(sys.stdin)


def surum_anahtari(calisma):
    bulunan = re.search(r"iOS-(\d+)-(\d+)(?:-(\d+))?", calisma)
    if not bulunan:
        return (-1, -1, -1)
    return tuple(int(x) if x else 0 for x in bulunan.groups())


adaylar = []
for calisma, cihazlar in veri.get("devices", {}).items():
    if "iOS" not in calisma:
        continue
    for cihaz in cihazlar:
        if not cihaz.get("isAvailable", False):
            continue
        ad = cihaz.get("name", "")
        if not ad.startswith(tur):
            continue
        adaylar.append((surum_anahtari(calisma), calisma, ad, cihaz["udid"]))

if not adaylar:
    sys.exit(1)

en_yeni = max(a[0] for a in adaylar)
adaylar = [a for a in adaylar if a[0] == en_yeni]

if desen_istek:
    tercihler = [desen_istek]
elif tur == "iPhone":
    tercihler = [r"Pro Max", r"Pro", r"."]
else:
    tercihler = [r"iPad Pro 13", r"iPad Pro", r"iPad Air", r"."]

for desen in tercihler:
    uyan = sorted([a for a in adaylar if re.search(desen, a[2])], key=lambda a: a[2], reverse=True)
    if uyan:
        secilen = uyan[0]
        print(f"{secilen[3]}|{secilen[2]}|{secilen[1].split('.')[-1]}")
        sys.exit(0)
sys.exit(1)
