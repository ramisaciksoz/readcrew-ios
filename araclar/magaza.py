#!/usr/bin/env python3
"""App Store Connect (API anahtarıyla): mağaza bilgilerini okur, yazar, incelemeye gönderir. (LiveInk'ten, aynı yol.)

Kullanım:  magaza.py oku | yaz | gonder <derleme-no> | yetenek | surum <x.y>
           (surum: mağazada yeni sürümü açar, ör. 1.1; açık bir sürüm varsa dokunmaz)
           (yetenek: uygulama kimliğinin yeteneklerini yazar, bildirim (PUSH_NOTIFICATIONS) kapalıysa açar)
Gizli bilgiler yalnız ortam değişkeninden gelir: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (GitHub Secrets).
Çıktıya (sonuc/) gizli bilgi, inceleme iletişim bilgisi ya da deneme hesabının şifresi yazılmaz.
Yazılacak bilgiler: magaza/bilgiler.json, ekran görüntüleri: magaza/ekran/<görüntü türü>/<dil>/*.png
"""
import hashlib
import json
import os
import pathlib
import sys
import time

import jwt
import requests

API = 'https://api.appstoreconnect.apple.com'
KOK = pathlib.Path(__file__).resolve().parent.parent
SONUC = pathlib.Path(os.environ.get('SONUC', KOK / 'sonuc'))
SONUC.mkdir(parents=True, exist_ok=True)
KIMLIK = next(l.split(':', 1)[1].split('#')[0].strip().strip('"') for l in (KOK / 'project.yml').read_text().splitlines() if l.strip().startswith('READCREW_KIMLIK:'))
GIZLI_ALANLAR = {'demoAccountPassword', 'demoAccountName', 'contactPhone', 'contactEmail', 'contactFirstName', 'contactLastName'}
gunluk = []
_belirtec = {'deger': None, 'zaman': 0}


def yaz_gunluk(*parca):
    satir = ' '.join(str(p) for p in parca)
    print(satir, flush=True)
    gunluk.append(satir)


def belirtec():
    simdi = int(time.time())
    if _belirtec['deger'] and simdi - _belirtec['zaman'] < 900:
        return _belirtec['deger']
    anahtar = os.environ['ASC_KEY_P8']
    deger = jwt.encode({'iss': os.environ['ASC_ISSUER_ID'], 'iat': simdi, 'exp': simdi + 1100, 'aud': 'appstoreconnect-v1'},
                       anahtar, algorithm='ES256', headers={'kid': os.environ['ASC_KEY_ID'], 'typ': 'JWT'})
    _belirtec.update(deger=deger, zaman=simdi)
    return deger


def istek(yontem, yol, govde=None, sessiz=False):
    url = yol if yol.startswith('http') else API + yol
    for deneme in range(4):
        y = requests.request(yontem, url, json=govde, headers={'Authorization': 'Bearer ' + belirtec()}, timeout=60)
        if y.status_code in (429, 500, 502, 503, 504) and deneme < 3:
            time.sleep(3 * (deneme + 1))
            continue
        break
    try:
        veri = y.json() if y.content else {}
    except ValueError:
        veri = {'ham': y.text[:500]}
    if y.status_code >= 400 and not sessiz:
        hatalar = [f"{h.get('code')}: {h.get('detail') or h.get('title')}" for h in veri.get('errors', [])] if isinstance(veri, dict) else []
        yaz_gunluk(f'  ! {yontem} {yol.split("?")[0]} → {y.status_code}', '; '.join(hatalar)[:1500])
    return y.status_code, veri


def nitelikli(yontem, yol, tur, nitelikler, kimlik=None, iliskiler=None):
    """POST/PATCH; Apple bir alanı reddederse o alan(lar)ı çıkarıp bir kez daha dener."""
    for deneme in range(3):
        veri = {'type': tur, 'attributes': nitelikler}
        if kimlik:
            veri['id'] = kimlik
        if iliskiler:
            veri['relationships'] = iliskiler
        d, v = istek(yontem, yol, {'data': veri})
        if d < 400:
            return d, v
        kotu = {((h.get('source') or {}).get('pointer') or '').split('/')[-1] for h in v.get('errors', [])} & set(nitelikler)
        if not kotu:
            return d, v
        yaz_gunluk('  çıkarılan alanlar:', sorted(kotu))
        nitelikler = {k: x for k, x in nitelikler.items() if k not in kotu}
    return d, v


def hepsi(yol):
    """Sayfalı listeyi sonuna kadar okur."""
    out, url = [], yol
    while url:
        d, v = istek('GET', url)
        if d >= 400:
            break
        out += v.get('data', [])
        url = (v.get('links') or {}).get('next')
    return out


def temiz(nitelik):
    return {k: ('<dolu>' if v else '<boş>') if k in GIZLI_ALANLAR else v for k, v in (nitelik or {}).items()}


def uygulama():
    d, v = istek('GET', f'/v1/apps?filter[bundleId]={KIMLIK}')
    if d >= 400 or not v.get('data'):
        sys.exit(f'Uygulama bulunamadı: {KIMLIK}')
    return v['data'][0]


def duzenlenebilir_bilgi(app_id):
    bilgiler = hepsi(f'/v1/apps/{app_id}/appInfos')
    for b in bilgiler:
        durum = b['attributes'].get('appStoreState') or b['attributes'].get('state')
        if durum in ('PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED', 'WAITING_FOR_REVIEW', 'READY_FOR_REVIEW'):
            return b
    return bilgiler[0] if bilgiler else None


def duzenlenebilir_surum(app_id):
    surumler = hepsi(f'/v1/apps/{app_id}/appStoreVersions?filter[platform]=IOS')
    for s in surumler:
        durum = s['attributes'].get('appStoreState') or s['attributes'].get('appVersionState')
        if durum in ('PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED', 'READY_FOR_REVIEW'):
            return s
    return surumler[0] if surumler else None


# ---------------------------------------------------------------- oku
def oku():
    app = uygulama()
    aid = app['id']
    rapor = {'uygulama': {'id': aid, **app['attributes']}}
    bilgi = duzenlenebilir_bilgi(aid)
    if bilgi:
        rapor['uygulamaBilgisi'] = {'id': bilgi['id'], **bilgi['attributes']}
        rapor['uygulamaBilgisiDilleri'] = [{'id': l['id'], **l['attributes']} for l in hepsi(f"/v1/appInfos/{bilgi['id']}/appInfoLocalizations")]
        d, v = istek('GET', f"/v1/appInfos/{bilgi['id']}/ageRatingDeclaration")
        rapor['yasDerecesi'] = v.get('data', {}).get('attributes') if d < 400 else f'HTTP {d}'
        rapor['yasDerecesiId'] = v.get('data', {}).get('id') if d < 400 else None
        for ad in ('primaryCategory', 'secondaryCategory'):
            d, v = istek('GET', f"/v1/appInfos/{bilgi['id']}/{ad}", sessiz=True)
            rapor[ad] = (v.get('data') or {}).get('id') if d < 400 else f'HTTP {d}'
    surum = duzenlenebilir_surum(aid)
    if surum:
        sid = surum['id']
        rapor['surum'] = {'id': sid, **surum['attributes']}
        diller = hepsi(f'/v1/appStoreVersions/{sid}/appStoreVersionLocalizations')
        rapor['surumDilleri'] = []
        for l in diller:
            kayit = {'id': l['id'], **l['attributes']}
            kayit['ekranlar'] = {s['attributes']['screenshotDisplayType']: len(hepsi(f"/v1/appScreenshotSets/{s['id']}/appScreenshots"))
                                 for s in hepsi(f"/v1/appStoreVersionLocalizations/{l['id']}/appScreenshotSets")}
            rapor['surumDilleri'].append(kayit)
        d, v = istek('GET', f'/v1/appStoreVersions/{sid}/appStoreReviewDetail', sessiz=True)
        rapor['inceleme'] = temiz((v.get('data') or {}).get('attributes')) if d < 400 else f'HTTP {d}'
        d, v = istek('GET', f'/v1/appStoreVersions/{sid}/build', sessiz=True)
        rapor['surumDerlemesi'] = ((v.get('data') or {}).get('attributes') or {}).get('version') if d < 400 else f'HTTP {d}'
    rapor['derlemeler'] = [{'id': b['id'], **{k: b['attributes'].get(k) for k in ('version', 'uploadedDate', 'processingState', 'expired', 'usesNonExemptEncryption', 'minOsVersion')}}
                           for b in istek('GET', f'/v1/builds?filter[app]={aid}&sort=-uploadedDate&limit=6')[1].get('data', [])]
    d, v = istek('GET', f'/v1/apps/{aid}/appPriceSchedule', sessiz=True)
    rapor['fiyat'] = {'takvim': True, 'elleFiyat': len(hepsi(f"/v1/appPriceSchedules/{v['data']['id']}/manualPrices"))} if d < 400 and v.get('data') else f'yok (HTTP {d})'
    d, v = istek('GET', f'/v1/apps/{aid}/appAvailabilityV2', sessiz=True)
    if d < 400 and v.get('data'):
        rapor['ulkeler'] = {'yeniUlkeler': v['data']['attributes'].get('availableInNewTerritories'),
                            'sayi': len(hepsi(f"/v2/appAvailabilities/{v['data']['id']}/territoryAvailabilities"))}
    else:
        rapor['ulkeler'] = f'yok (HTTP {d})'
    rapor['incelemeGonderimleri'] = [{'id': r['id'], **r['attributes']} for r in hepsi(f'/v1/apps/{aid}/reviewSubmissions?filter[platform]=IOS')]
    (SONUC / 'durum.json').write_text(json.dumps(rapor, ensure_ascii=False, indent=2))
    yaz_gunluk(json.dumps(rapor, ensure_ascii=False, indent=2)[:20000])
    return rapor


# ---------------------------------------------------------------- yaz
def yerel(dil_listesi, locale):
    return next((l for l in dil_listesi if l['attributes']['locale'] == locale), None)


def yaz():
    B = json.loads((KOK / 'magaza' / 'bilgiler.json').read_text())
    app = uygulama()
    aid = app['id']
    yaz_gunluk('Uygulama', aid, app['attributes'].get('primaryLocale'))

    if B.get('icerikHaklari'):
        istek('PATCH', f'/v1/apps/{aid}', {'data': {'type': 'apps', 'id': aid, 'attributes': {'contentRightsDeclaration': B['icerikHaklari']}}})

    bilgi = duzenlenebilir_bilgi(aid)
    bid = bilgi['id']
    kat = B.get('kategori', {})
    iliski = {}
    if kat.get('birincil'):
        iliski['primaryCategory'] = {'data': {'type': 'appCategories', 'id': kat['birincil']}}
    if kat.get('ikincil'):
        iliski['secondaryCategory'] = {'data': {'type': 'appCategories', 'id': kat['ikincil']}}
    if iliski:
        d, _ = istek('PATCH', f'/v1/appInfos/{bid}', {'data': {'type': 'appInfos', 'id': bid, 'relationships': iliski}})
        yaz_gunluk('Kategori', d)

    diller = hepsi(f'/v1/appInfos/{bid}/appInfoLocalizations')
    for locale, alanlar in B.get('uygulamaBilgisi', {}).items():
        mevcut = yerel(diller, locale)
        if mevcut:
            d, _ = istek('PATCH', f"/v1/appInfoLocalizations/{mevcut['id']}", {'data': {'type': 'appInfoLocalizations', 'id': mevcut['id'], 'attributes': alanlar}})
        else:
            d, _ = istek('POST', '/v1/appInfoLocalizations', {'data': {'type': 'appInfoLocalizations', 'attributes': {'locale': locale, **alanlar},
                                                                        'relationships': {'appInfo': {'data': {'type': 'appInfos', 'id': bid}}}}})
        yaz_gunluk('Uygulama bilgisi', locale, d)

    if B.get('yas'):
        d, v = istek('GET', f'/v1/appInfos/{bid}/ageRatingDeclaration')
        yid = (v.get('data') or {}).get('id')
        if yid:
            d, v = nitelikli('PATCH', f'/v1/ageRatingDeclarations/{yid}', 'ageRatingDeclarations', dict(B['yas']), kimlik=yid)
            yaz_gunluk('Yaş derecesi', d)

    surum = duzenlenebilir_surum(aid)
    sid = surum['id']
    if B.get('surum'):
        d, _ = istek('PATCH', f'/v1/appStoreVersions/{sid}', {'data': {'type': 'appStoreVersions', 'id': sid, 'attributes': B['surum']}})
        yaz_gunluk('Sürüm', d)
    sdiller = hepsi(f'/v1/appStoreVersions/{sid}/appStoreVersionLocalizations')
    for locale, alanlar in B.get('surumBilgisi', {}).items():
        mevcut = yerel(sdiller, locale)
        if mevcut:
            d, _ = istek('PATCH', f"/v1/appStoreVersionLocalizations/{mevcut['id']}", {'data': {'type': 'appStoreVersionLocalizations', 'id': mevcut['id'], 'attributes': alanlar}})
        else:
            d, _ = istek('POST', '/v1/appStoreVersionLocalizations', {'data': {'type': 'appStoreVersionLocalizations', 'attributes': {'locale': locale, **alanlar},
                                                                                'relationships': {'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': sid}}}}})
        yaz_gunluk('Sürüm bilgisi', locale, d)
    sdiller = hepsi(f'/v1/appStoreVersions/{sid}/appStoreVersionLocalizations')

    if B.get('incelemeNotu'):
        d, v = istek('GET', f'/v1/appStoreVersions/{sid}/appStoreReviewDetail', sessiz=True)
        nit = {'notes': B['incelemeNotu'], 'demoAccountRequired': bool(B.get('denemeHesabiGerekli', True))}
        if d < 400 and v.get('data'):
            rid = v['data']['id']
            d, _ = nitelikli('PATCH', f'/v1/appStoreReviewDetails/{rid}', 'appStoreReviewDetails', nit, kimlik=rid)
        else:
            d, _ = nitelikli('POST', '/v1/appStoreReviewDetails', 'appStoreReviewDetails', nit,
                             iliskiler={'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': sid}}})
        yaz_gunluk('İnceleme notu', d)

    if B.get('ucretsiz'):
        fiyat_ucretsiz(aid)
    if B.get('ulkeler'):
        ulkeleri_ayarla(aid, B['ulkeler'])

    ekranlari_yukle(sdiller)
    oku()


def fiyat_ucretsiz(aid):
    d, v = istek('GET', f'/v1/apps/{aid}/appPriceSchedule', sessiz=True)
    if d < 400 and v.get('data') and hepsi(f"/v1/appPriceSchedules/{v['data']['id']}/manualPrices?include=appPricePoint"):
        yaz_gunluk('Fiyat zaten var')
        return
    noktalar = istek('GET', f'/v1/apps/{aid}/appPricePoints?filter[territory]=USA&limit=200')[1].get('data', [])
    bedava = next((p for p in noktalar if float(p['attributes'].get('customerPrice') or 0) == 0.0), None)
    if not bedava:
        yaz_gunluk('Ücretsiz fiyat noktası bulunamadı')
        return
    govde = {'data': {'type': 'appPriceSchedules', 'relationships': {
        'app': {'data': {'type': 'apps', 'id': aid}},
        'baseTerritory': {'data': {'type': 'territories', 'id': 'USA'}},
        'manualPrices': {'data': [{'type': 'appPrices', 'id': '${f0}'}]}}},
        'included': [{'type': 'appPrices', 'id': '${f0}', 'attributes': {'startDate': None},
                      'relationships': {'appPricePoint': {'data': {'type': 'appPricePoints', 'id': bedava['id']}}}}]}
    d, _ = istek('POST', '/v1/appPriceSchedules', govde)
    yaz_gunluk('Fiyat (ücretsiz)', d)


def ulkeleri_ayarla(aid, kural):
    d, v = istek('GET', f'/v1/apps/{aid}/appAvailabilityV2', sessiz=True)
    if d < 400 and v.get('data'):
        yaz_gunluk('Ülkeler zaten ayarlı')
        return
    haric = set(kural.get('haric', []))
    ulkeler = [t['id'] for t in hepsi('/v1/territories?limit=200')]  # Apple hepsini ister; hariç olanlar available: false
    govde = {'data': {'type': 'appAvailabilities', 'attributes': {'availableInNewTerritories': True},
                      'relationships': {'app': {'data': {'type': 'apps', 'id': aid}},
                                        'territoryAvailabilities': {'data': [{'type': 'territoryAvailabilities', 'id': f'${{t{i}}}'} for i, _ in enumerate(ulkeler)]}}},
             'included': [{'type': 'territoryAvailabilities', 'id': f'${{t{i}}}', 'attributes': {'available': u not in haric},
                           'relationships': {'territory': {'data': {'type': 'territories', 'id': u}}}} for i, u in enumerate(ulkeler)]}
    d, _ = istek('POST', '/v2/appAvailabilities', govde)
    yaz_gunluk('Ülkeler', d, len(ulkeler) - len(haric & set(ulkeler)), 'açık, hariç:', sorted(haric))


def ekranlari_yukle(sdiller):
    kok = KOK / 'magaza' / 'ekran'
    if not kok.is_dir():
        return
    for tur_klasoru in sorted(p for p in kok.iterdir() if p.is_dir()):
        tur = tur_klasoru.name
        for dil_klasoru in sorted(p for p in tur_klasoru.iterdir() if p.is_dir()):
            loc = yerel(sdiller, dil_klasoru.name)
            if not loc:
                yaz_gunluk('Ekran: dil yok', dil_klasoru.name)
                continue
            dosyalar = sorted(dil_klasoru.glob('*.png'))
            setler = hepsi(f"/v1/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets")
            takim = next((s for s in setler if s['attributes']['screenshotDisplayType'] == tur), None)
            if not takim:
                d, v = istek('POST', '/v1/appScreenshotSets', {'data': {'type': 'appScreenshotSets', 'attributes': {'screenshotDisplayType': tur},
                                                                         'relationships': {'appStoreVersionLocalization': {'data': {'type': 'appStoreVersionLocalizations', 'id': loc['id']}}}}})
                if d >= 400:
                    continue
                takim = v['data']
            for eski in hepsi(f"/v1/appScreenshotSets/{takim['id']}/appScreenshots"):
                istek('DELETE', f"/v1/appScreenshots/{eski['id']}")
            for dosya in dosyalar:
                veri = dosya.read_bytes()
                d, v = istek('POST', '/v1/appScreenshots', {'data': {'type': 'appScreenshots', 'attributes': {'fileName': dosya.name, 'fileSize': len(veri)},
                                                                     'relationships': {'appScreenshotSet': {'data': {'type': 'appScreenshotSets', 'id': takim['id']}}}}})
                if d >= 400:
                    continue
                ekran = v['data']
                for parca in ekran['attributes'].get('uploadOperations') or []:
                    basliklar = {h['name']: h['value'] for h in parca.get('requestHeaders', [])}
                    p = requests.request(parca['method'], parca['url'], data=veri[parca['offset']:parca['offset'] + parca['length']], headers=basliklar, timeout=120)
                    if p.status_code >= 300:
                        yaz_gunluk('  ! parça yüklenemedi', dosya.name, p.status_code)
                d, _ = istek('PATCH', f"/v1/appScreenshots/{ekran['id']}", {'data': {'type': 'appScreenshots', 'id': ekran['id'],
                                                                                     'attributes': {'uploaded': True, 'sourceFileChecksum': hashlib.md5(veri).hexdigest()}}})
                yaz_gunluk('Ekran', tur, dil_klasoru.name, dosya.name, d)
            time.sleep(5)
            for e in hepsi(f"/v1/appScreenshotSets/{takim['id']}/appScreenshots"):
                durum = (e['attributes'].get('assetDeliveryState') or {})
                if durum.get('state') not in ('COMPLETE', 'UPLOAD_COMPLETE'):
                    yaz_gunluk('  ekran durumu', e['attributes'].get('fileName'), durum.get('state'), [x.get('description') for x in durum.get('errors') or []])


# ---------------------------------------------------------------- gonder
def gonder(derleme_no):
    app = uygulama()
    aid = app['id']
    surum = duzenlenebilir_surum(aid)
    sid = surum['id']
    derlemeler = istek('GET', f'/v1/builds?filter[app]={aid}&filter[version]={derleme_no}&limit=5')[1].get('data', [])
    if not derlemeler:
        sys.exit(f'Derleme bulunamadı: {derleme_no}')
    derleme = derlemeler[0]
    yaz_gunluk('Derleme', derleme_no, derleme['attributes'].get('processingState'))
    d, _ = istek('PATCH', f'/v1/appStoreVersions/{sid}/relationships/build', {'data': {'type': 'builds', 'id': derleme['id']}})
    yaz_gunluk('Derleme sürüme bağlandı', d)
    acik = [r for r in hepsi(f'/v1/apps/{aid}/reviewSubmissions?filter[platform]=IOS') if r['attributes'].get('state') in ('READY_FOR_REVIEW',)]
    if acik:
        rid = acik[0]['id']
    else:
        d, v = istek('POST', '/v1/reviewSubmissions', {'data': {'type': 'reviewSubmissions', 'attributes': {'platform': 'IOS'},
                                                                'relationships': {'app': {'data': {'type': 'apps', 'id': aid}}}}})
        if d >= 400:
            sys.exit('İnceleme gönderimi açılamadı')
        rid = v['data']['id']
    d, _ = istek('POST', '/v1/reviewSubmissionItems', {'data': {'type': 'reviewSubmissionItems', 'relationships': {
        'reviewSubmission': {'data': {'type': 'reviewSubmissions', 'id': rid}},
        'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': sid}}}}})
    yaz_gunluk('Gönderime sürüm eklendi', d)
    d, v = istek('PATCH', f'/v1/reviewSubmissions/{rid}', {'data': {'type': 'reviewSubmissions', 'id': rid, 'attributes': {'submitted': True}}})
    yaz_gunluk('İncelemeye gönderildi', d, (v.get('data') or {}).get('attributes'))


# ---------------------------------------------------------------- surum
def surum_ac(numara):
    app = uygulama()
    aid = app['id']
    surumler = hepsi(f'/v1/apps/{aid}/appStoreVersions?filter[platform]=IOS')
    for s in surumler:
        a = s['attributes']
        yaz_gunluk('Sürüm', a.get('versionString'), a.get('appStoreState') or a.get('appVersionState'))
    if any(s['attributes'].get('versionString') == numara for s in surumler):
        yaz_gunluk(numara, 'zaten var')
        return
    d, v = istek('POST', '/v1/appStoreVersions', {'data': {'type': 'appStoreVersions',
                                                           'attributes': {'platform': 'IOS', 'versionString': numara},
                                                           'relationships': {'app': {'data': {'type': 'apps', 'id': aid}}}}})
    yaz_gunluk(numara, 'açıldı' if d < 400 else f'AÇILAMADI ({d})', ((v.get('data') or {}).get('attributes') or {}).get('appStoreState', ''))
    if d >= 400:
        sys.exit(1)


# ---------------------------------------------------------------- yetenek
GEREKEN_YETENEKLER = ['PUSH_NOTIFICATIONS']  # bildirimler (aps-environment); öbürleri 1.0'dan beri açık


def yetenek():
    d, v = istek('GET', f'/v1/bundleIds?filter[identifier]={KIMLIK}&limit=20')
    kayit = next((b for b in v.get('data', []) if b['attributes'].get('identifier') == KIMLIK), None)
    if not kayit:
        sys.exit(f'Uygulama kimliği bulunamadı: {KIMLIK}')
    bid = kayit['id']
    yaz_gunluk('Uygulama kimliği', KIMLIK, kayit['attributes'].get('name'), kayit['attributes'].get('platform'))
    var = sorted(y['attributes'].get('capabilityType') for y in hepsi(f'/v1/bundleIds/{bid}/bundleIdCapabilities'))
    yaz_gunluk('Açık yetenekler:', ', '.join(var) or '(yok)')
    for tur in GEREKEN_YETENEKLER:
        if tur in var:
            yaz_gunluk(' ', tur, 'zaten açık')
            continue
        d, v = istek('POST', '/v1/bundleIdCapabilities', {'data': {
            'type': 'bundleIdCapabilities', 'attributes': {'capabilityType': tur},
            'relationships': {'bundleId': {'data': {'type': 'bundleIds', 'id': bid}}}}})
        yaz_gunluk(' ', tur, 'açıldı' if d < 400 else f'AÇILAMADI ({d})')
        if d >= 400:
            sys.exit(1)


if __name__ == '__main__':
    islem = sys.argv[1] if len(sys.argv) > 1 else 'oku'
    try:
        if islem == 'oku':
            oku()
        elif islem == 'yaz':
            yaz()
        elif islem == 'gonder':
            gonder(sys.argv[2])
        elif islem == 'yetenek':
            yetenek()
        elif islem == 'surum':
            surum_ac(sys.argv[2])
        else:
            sys.exit('islem: oku | yaz | gonder <derleme-no> | yetenek | surum <x.y>')
    finally:
        (SONUC / f'{islem}.txt').write_text('\n'.join(gunluk))
