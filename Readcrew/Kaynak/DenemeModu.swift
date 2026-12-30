import AVFoundation
import Foundation
import os
import WebKit

/// Bulutta (simülatörde) deneme: uygulama `-readcrewDeneme YES -readcrewTur <ad> [-readcrewYol <yol>]` ile açılır,
/// sayfa yüklenince ölçüm betiği çalışır, sonuç Documents/deneme-<ad>.json'a yazılır. Dışarı açma ve pencereler kaydedilir.
final class DenemeModu {
    let tur: String
    let yol: String?
    let sesBandi: String?  // vitrinde ekran görüntüsü için ses bandı: bekliyor | uyari | cokKisik
    let sesBandiYeri: String?  // ust | ustAlti | alt
    private var calisti = false
    private var olaylar: [[String: String]] = []
    private let gunluk = Logger(subsystem: Ayarlar.kimlik, category: "deneme")

    init(tur: String, yol: String? = nil, sesBandi: String? = nil, sesBandiYeri: String? = nil) {
        self.tur = tur
        self.yol = yol
        self.sesBandi = sesBandi
        self.sesBandiYeri = sesBandiYeri
    }

    static func argumanlardan() -> DenemeModu? {
        let ayar = UserDefaults.standard
        guard ayar.bool(forKey: "readcrewDeneme") else { return nil }
        let tur = ayar.string(forKey: "readcrewTur") ?? "canli"
        let yol = ayar.string(forKey: "readcrewYol").flatMap { $0.isEmpty ? nil : $0 }
        let bant = ayar.string(forKey: "readcrewSesBandi").flatMap { $0.isEmpty ? nil : $0 }
        let bantYeri = ayar.string(forKey: "readcrewSesBandiYeri").flatMap { $0.isEmpty ? nil : $0 }
        return DenemeModu(tur: tur, yol: yol, sesBandi: bant, sesBandiYeri: bantYeri)
    }

    func kaydet(olay: String, deger: String) {
        gunluk.info("\(olay, privacy: .public): \(deger, privacy: .public)")
        olaylar.append(["olay": olay, "deger": deger])
    }

    /// Mağaza görüntüsü için vitrin kipi (`-readcrewTur vitrin`): ölçüm betiği çalışmaz (dışarı açma, pencere yok);
    /// sayfa `data-vitrin-hazir="1"` diyene kadar beklenir, sonra kısa bir kayıt yazılır (görüntüyü betik alır).
    var vitrinMi: Bool { tur.hasPrefix("vitrin") }
    static let vitrinEnCokDeneme = 80 // 80 × 0,5 sn = 40 sn

    func sayfaYuklendi(_ denetleyici: AnaGorunumDenetleyici) {
        guard !calisti else { return }
        calisti = true
        if vitrinMi {
            vitrinBekle(denetleyici, deneme: 0)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self, weak denetleyici] in
            guard let self = self, let gorunum = denetleyici?.webView else { return }
            self.olc(gorunum)
        }
    }

    static let olcumEnCokSure: TimeInterval = 25  // ölçüm bitmezse o ana kadarki kayıt yine yazılır
    static let konusmaEnCokSure: TimeInterval = 70  // "konusma" ölçümü (telefonun sesiyle okuma denemeleri) daha uzun

    private func olc(_ gorunum: WKWebView) {
        var yazildi = false
        let enCok = tur == "konusma" || tur == "yerel" ? DenemeModu.konusmaEnCokSure : DenemeModu.olcumEnCokSure
        // Ölçüm betiği bir yerde takılırsa (cevap vermeyen köprü yöntemi) sonuç yine yazılsın: neyin takıldığı görünür.
        DispatchQueue.main.asyncAfter(deadline: .now() + enCok) { [weak self] in
            guard let self = self, !yazildi else { return }
            yazildi = true
            self.yaz(["tur": self.tur, "surum": Ayarlar.surum, "zaman": ISO8601DateFormatter().string(from: Date()),
                      "hata": "olcum-bitmedi (\(Int(enCok)) sn)", "olaylar": self.olaylar])
        }
        gorunum.callAsyncJavaScript(DenemeModu.olcumBetigi, arguments: ["tur": tur], in: nil, in: .page) { [weak self] sonuc in
            guard let self = self, !yazildi else { return }
            yazildi = true
            var kayit: [String: Any] = [
                "tur": self.tur,
                "surum": Ayarlar.surum,
                "cikisSesi": Double(AVAudioSession.sharedInstance().outputVolume),  // 0 ise kabuk sesleri bekletir
                "zaman": ISO8601DateFormatter().string(from: Date()),
                "yakinlastirma": [
                    "en_az": Double(gorunum.scrollView.minimumZoomScale),
                    "en_cok": Double(gorunum.scrollView.maximumZoomScale),
                    "kistirma": gorunum.scrollView.pinchGestureRecognizer.map { $0.isEnabled ? "acik" : "kapali" } ?? "yok",
                    "yatay_esneme": gorunum.scrollView.alwaysBounceHorizontal,
                    "buyutme_esnemesi": gorunum.scrollView.bouncesZoom,
                ] as [String: Any],
            ]
            switch sonuc {
            case let .success(deger):
                kayit["sayfa"] = deger
            case let .failure(hata):
                kayit["hata"] = String(describing: hata)
            }
            kayit["olaylar"] = self.olaylar
            self.yaz(kayit)
        }
    }

    private func vitrinBekle(_ denetleyici: AnaGorunumDenetleyici, deneme: Int) {
        guard let gorunum = denetleyici.webView else { return }
        gorunum.evaluateJavaScript("document.documentElement.dataset.vitrinHazir === '1'") { [weak self, weak denetleyici] sonuc, _ in
            guard let self = self, let denetleyici = denetleyici else { return }
            let hazir = (sonuc as? Bool) == true
            if hazir || deneme >= DenemeModu.vitrinEnCokDeneme {
                if let bant = self.sesBandi { denetleyici.denemeSesBandi(bant, yer: self.sesBandiYeri) }  // ses bandının görüntüsü için
                // Çizim ve yazı tipleri otursun diye kısa bir pay.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self, weak denetleyici] in
                    self?.vitrinYaz(denetleyici?.webView, hazir: hazir, bekleme: Double(deneme) * 0.5)
                }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self, weak denetleyici] in
                    guard let denetleyici = denetleyici else { return }
                    self?.vitrinBekle(denetleyici, deneme: deneme + 1)
                }
            }
        }
    }

    private func vitrinYaz(_ gorunum: WKWebView?, hazir: Bool, bekleme: Double) {
        var kayit: [String: Any] = [
            "tur": tur,
            "vitrin_hazir": hazir,
            "bekleme_sn": bekleme,
            "surum": Ayarlar.surum,
            "zaman": ISO8601DateFormatter().string(from: Date()),
        ]
        let betik = "JSON.stringify({adres: location.href, gen: innerWidth, yuk: innerHeight, dpr: devicePixelRatio, sinif: document.documentElement.className, hata: document.documentElement.dataset.vitrinHata || ''})"
        guard let gorunum = gorunum else {
            kayit["olaylar"] = olaylar
            yaz(kayit)
            return
        }
        gorunum.evaluateJavaScript(betik) { [weak self] sonuc, _ in
            guard let self = self else { return }
            if let metin = sonuc as? String {
                kayit["sayfa"] = metin
                // Sayfa bir şey ters gidince data-vitrin-hata koyar: o görüntü kullanılmaz.
                if let veri = metin.data(using: .utf8),
                   let sayfa = (try? JSONSerialization.jsonObject(with: veri)) as? [String: Any],
                   let hata = sayfa["hata"] as? String, !hata.isEmpty {
                    kayit["vitrin_hata"] = hata
                }
            }
            kayit["olaylar"] = self.olaylar
            self.yaz(kayit)
        }
    }

    private func yaz(_ kayit: [String: Any]) {
        let klasor = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let yol = klasor.appendingPathComponent("deneme-\(tur).json")
        let gecerli = JSONSerialization.isValidJSONObject(kayit) ? kayit : ["ham": String(describing: kayit)]
        if let veri = try? JSONSerialization.data(withJSONObject: gecerli, options: [.prettyPrinted, .sortedKeys]) {
            try? veri.write(to: yol, options: .atomic)
            gunluk.info("deneme sonucu yazıldı: \(yol.path, privacy: .public)")
        }
    }

    static let olcumBetigi = """
    const r = {};
    const zamanli = (p, ms = 5000) => Promise.race([Promise.resolve(p), new Promise(res => setTimeout(() => res('zaman-asimi'), ms))]);
    r.ua = navigator.userAgent;
    r.uaEki = /ReadcrewUygulama\\/\\S+ \\((android|ios)\\)/.test(navigator.userAgent);
    r.adres = location.href;
    r.viewport = (document.querySelector('meta[name="viewport"]') || {}).content || '';
    r.baslik = document.title;
    const K = window.ReadcrewUygulama;
    const simgeDeseni = /^data:image\\/(png|svg\\+xml|webp);base64,[A-Za-z0-9+/=]+$/;
    r.kopru = (K && typeof K === 'object') ? {
      platform: K.platform, surum: K.surum, yontemler: Object.keys(K), donmus: Object.isFrozen(K),
      simgeler: K.simgeler ? Object.fromEntries(Object.entries(K.simgeler).map(([a, v]) => [a, { uzunluk: String(v).length, gecerli: simgeDeseni.test(v) }])) : null
    } : null;
    try { r.kopruDene = (K && K._dene) ? await zamanli(K._dene('merhaba')) : 'yok'; } catch (e) { r.kopruDene = 'HATA: ' + e; }
    try { r.bildirimJetonu = K ? await zamanli(K.bildirimJetonu()) : 'yok'; } catch (e) { r.bildirimJetonu = 'HATA: ' + e; }
    try {
      r.bildirim = (K && K.bildirim) ? { yontemler: Object.keys(K.bildirim), donmus: Object.isFrozen(K.bildirim), durum: await zamanli(K.bildirim.durum()), ayarlar: await zamanli(K.bildirim.ayarlar()) } : 'yok';
    } catch (e) { r.bildirim = 'HATA: ' + e; }
    r.sesKancasi = { kurulu: window.__readcrewSesKancasi === true, durum: typeof window.__readcrewSes === 'function', oynat: String(HTMLMediaElement.prototype.play).indexOf('[native code]') < 0, konus: !!(window.speechSynthesis && String(Object.getPrototypeOf(speechSynthesis).speak).indexOf('[native code]') < 0) };
    // Kilit ekranı kartı (medya): kabuk kartı kurar, denemede bir kez sayfaya "sonraki" yollar; aynı komut iki kez gelmez.
    if (tur === 'canli' && K && typeof K.medya === 'function') {
      const gelen = [];
      const dinle = e => gelen.push(e.detail && e.detail.komut);
      window.addEventListener('readcrew-medya', dinle);
      try {
        r.medya = { mediaSession: 'mediaSession' in navigator, mediaMetadata: typeof window.MediaMetadata };
        r.medya.caliyor = await zamanli(K.medya(JSON.stringify({ durum: 'caliyor', kitap: 'Walden', bolum: 'Economy', kapak: '' })));
        await new Promise(res => setTimeout(res, 1200));
        r.medya.gelenKomutlar = gelen.slice();
        r.medya.ikiKez = [window.__readcrewMedyaKomutu('onceki'), window.__readcrewMedyaKomutu('onceki')];
        r.medya.webkitBilgi = navigator.mediaSession ? { baslik: navigator.mediaSession.metadata ? navigator.mediaSession.metadata.title : null, durum: navigator.mediaSession.playbackState } : null;
        r.medya.gecersiz = await zamanli(K.medya('{"durum":"bilinmez"}'));
        r.medya.kapandi = await zamanli(K.medya({ durum: 'kapandi' }));
        r.medya.webkitSonra = navigator.mediaSession ? { baslik: navigator.mediaSession.metadata ? navigator.mediaSession.metadata.title : null, durum: navigator.mediaSession.playbackState } : null;
      } catch (e) { r.medya = 'HATA: ' + e; }
      window.removeEventListener('readcrew-medya', dinle);
    }
    try { r.disAcGecersiz = K ? await zamanli(K.disAc('javascript:alert(1)')) : 'yok'; } catch (e) { r.disAcGecersiz = 'HATA: ' + e; }
    try { r.disAc = K ? await zamanli(K.disAc('https://example.com/kopru')) : 'yok'; } catch (e) { r.disAc = 'HATA: ' + e; }
    try { r.googleBosIstemci = K ? await zamanli(K.googleGiris({})) : 'yok'; } catch (e) { r.googleBosIstemci = 'HATA: ' + e; }
    const dugme = (secici) => { const d = document.querySelector(secici); if (!d) return null; const img = d.querySelector('img'); return { gorunur: !!(d.offsetWidth || d.offsetHeight), yazi: (d.textContent || '').trim(), simge: img ? img.src.slice(0, 22) : '' }; };
    r.girisDugmeleri = { google: dugme('.gr-uyg-google'), apple: dugme('.gr-uyg-apple'), gisBetigi: !!document.querySelector('script[src*="accounts.google.com/gsi"]'), appleBetigi: !!document.querySelector('script[src*="appleid.cdn-apple.com"]') };
    r.swApi = 'serviceWorker' in navigator;
    if (r.swApi) {
      try {
        const kayit = await Promise.race([navigator.serviceWorker.getRegistration(), new Promise(res => setTimeout(() => res('zaman-asimi'), 4000))]);
        r.swKayit = kayit === 'zaman-asimi' ? kayit : (kayit ? { aktif: !!kayit.active, bekleyen: !!kayit.waiting, kuruluyor: !!kayit.installing, kapsam: kayit.scope } : 'yok');
        r.swDenetleyici = !!navigator.serviceWorker.controller;
      } catch (e) { r.swKayit = 'HATA: ' + e; }
    }
    r.cacheApi = 'caches' in window;
    if (r.cacheApi) { try { r.cacheAdlari = await zamanli(caches.keys()); } catch (e) { r.cacheAdlari = 'HATA: ' + e; } }
    r.indexedDB = typeof indexedDB;
    try { localStorage.setItem('rcDeneme', '1'); r.localStorage = localStorage.getItem('rcDeneme') === '1'; localStorage.removeItem('rcDeneme'); } catch (e) { r.localStorage = 'HATA: ' + e; }
    r.ekran = { gen: innerWidth, yuk: innerHeight, dpr: devicePixelRatio };
    try {
      const d = document.createElement('div');
      d.style.cssText = 'position:fixed;top:env(safe-area-inset-top);left:env(safe-area-inset-left);bottom:env(safe-area-inset-bottom);right:env(safe-area-inset-right);visibility:hidden';
      document.documentElement.appendChild(d);
      const cs = getComputedStyle(d);
      r.guvenliAlan = { ust: cs.top, sol: cs.left, alt: cs.bottom, sag: cs.right };
      d.remove();
    } catch (e) { r.guvenliAlan = 'HATA: ' + e; }
    r.getUserMedia = !!(navigator.mediaDevices && navigator.mediaDevices.getUserMedia);
    r.mediaRecorder = typeof MediaRecorder;
    r.speechSynthesis = 'speechSynthesis' in window;
    if (r.speechSynthesis) { try { r.sesSayisi = speechSynthesis.getVoices().length; } catch (e) { r.sesSayisi = 'HATA: ' + e; } }
    r.share = typeof navigator.share;
    r.dil = navigator.language;
    // Ses'teki "Telefon" seçeneği (30 Ara: Ramis iPhone'da görmüyor, Android'de görüyor). Sayfanın kendi kararı:
    // telefonSecenegi('') ["telefon"] ise seçenek görünür; telefonSesi() null ise (okuma sesi yok) görünmez.
    try {
      const t = typeof telefonSesi === 'function' ? telefonSesi() : 'tanımsız';
      r.telefonSecenegi = {
        uygulama: typeof UYGULAMA === 'undefined' ? 'tanımsız' : (UYGULAMA ? UYGULAMA.platform : null),
        ad: typeof telefonAdi === 'function' ? telefonAdi() : 'tanımsız',
        secenek: typeof telefonSecenegi === 'function' ? telefonSecenegi('') : 'tanımsız',
        ses: t === null ? 'null' : t === false ? 'false' : typeof t === 'object' ? 'lang=' + t.lang + (t.ses ? ' ses=' + t.ses.name : '') : t,
        utterance: typeof window.SpeechSynthesisUtterance
      };
    } catch (e) { r.telefonSecenegi = 'HATA: ' + e; }
    if (tur === 'canli' && K && typeof K.sesAyarlari === 'function') {
      try { r.sesAyarlari = await zamanli(K.sesAyarlari()); } catch (e) { r.sesAyarlari = 'HATA: ' + e; }
    } else { r.sesAyarlari = K ? typeof K.sesAyarlari : 'yok'; }
    // Okuyan ses köprüsü (30 Ara: rozet ve basit ses sayfası): {ad, kalite, dil} ya da null; sesOner denemede açmaz.
    if (tur === 'canli' && K && typeof K.telefonSesi === 'function') {
      try { r.telefonSesiBilgisi = await zamanli(K.telefonSesi('en-US'), 8000); } catch (e) { r.telefonSesiBilgisi = 'HATA: ' + e; }
      try { r.sesOner = await zamanli(K.sesOner('en-US'), 8000); } catch (e) { r.sesOner = 'HATA: ' + e; }
    } else { r.telefonSesiBilgisi = K ? typeof K.telefonSesi : 'yok'; }
    // Sayfanın sürümü (parça adlarında içeriğin özeti) ve hizmet çalışanının sakladığı kopya: canlıyla aynı mı.
    r.sayfaParcalari = Array.from(document.querySelectorAll('script[src], link[rel="stylesheet"][href]'))
      .map(e => e.src || e.href).filter(a => /\\/oku-[0-9a-f]{16}\\./.test(a)).map(a => a.split('/').pop());
    if (r.cacheApi) {
      try {
        const d = await zamanli(caches.open('rf-sayfa-2'));
        const c = d && d.match ? await zamanli(d.match('/oku')) : null;
        r.saklananSayfa = c && c.headers ? { etag: c.headers.get('ETag'), parcalar: c.headers.get('X-Sayfa-Parcalari') } : 'yok';
      } catch (e) { r.saklananSayfa = 'HATA: ' + e; }
    }
    if (tur === 'konusma' || tur === 'yerel') {
      // Telefonun sesi (WKWebView speechSynthesis; ana chat 7.3: getVoices, onboundary, cancel). Kabuğun ses
      // beklemesi pause/resume'a dayandığı için onlar da denenir. "yerel": aynı denemeler iPhone'un kendi ses motoruyla
      // (YerelSes; getVoices atlanır: WebKit 304944 simülatörde bekletebiliyor).
      const ss = window.speechSynthesis;
      const k = { var: !!ss };
      if (tur === 'yerel') {
        k.yerelKurulu = !!window.__readcrewYerelSesKurulu;
        if (typeof window.__readcrewYerelSesAc === 'function') window.__readcrewYerelSesAc(true);
        k.yerelAcik = window.__readcrewYerelSesAcik === true;
      }
      if (ss) {
        let sesler = tur === 'yerel' ? [] : ss.getVoices();
        k.ilkSesSayisi = sesler.length;
        if (!sesler.length && tur !== 'yerel') {
          await new Promise(res => { const t = setTimeout(res, 3000); ss.addEventListener('voiceschanged', () => { clearTimeout(t); res(); }, { once: true }); });
          sesler = ss.getVoices();
        }
        k.sesSayisi = sesler.length;
        const diller = {};
        for (const v of sesler) { const d = String(v.lang || '?').slice(0, 2); diller[d] = (diller[d] || 0) + 1; }
        k.diller = diller;
        const ornek = l => { const v = sesler.find(x => String(x.lang || '').toLowerCase().startsWith(l)); return v ? { ad: v.name, dil: v.lang, yerel: v.localService, varsayilan: v.default } : null; };
        k.ornek = { tr: ornek('tr'), en: ornek('en'), de: ornek('de'), ar: ornek('ar') };
        k.varsayilan = (sesler.find(v => v.default) || {}).lang || null;
        const konus = (metin, dil, ms, ara) => new Promise(res => {
          const s = { olaylar: [], sinirlar: [] };
          const bas = performance.now();
          const an = () => Math.round(performance.now() - bas);
          let bitti = false;
          const bitir = neden => {
            if (bitti) return;
            bitti = true;
            s.bitis = neden; s.sure = an(); s.sonraKonusuyor = ss.speaking; s.sonraBekleyen = ss.pending;
            res(s);
          };
          const u = new SpeechSynthesisUtterance(metin);
          u.lang = dil;
          u.onstart = () => { s.olaylar.push('start@' + an()); if (ara) ara(s, bitir); };
          u.onboundary = e => { if (s.sinirlar.length < 40) s.sinirlar.push([e.name, e.charIndex, e.charLength === undefined ? null : e.charLength, an()]); };
          u.onpause = () => s.olaylar.push('pause@' + an());
          u.onresume = () => s.olaylar.push('resume@' + an());
          u.onend = () => { s.olaylar.push('end@' + an()); if (!ara) bitir('end'); };
          u.onerror = e => { s.olaylar.push('error:' + e.error + '@' + an()); if (!ara) bitir('error:' + e.error); };
          setTimeout(() => bitir('zaman-asimi'), ms);
          ss.speak(u);
        });
        k.ingilizce = await konus('Hello world, this is a short test.', 'en-US', 6000);
        k.turkce = await konus('Merhaba dünya, bu kısa bir denemedir.', 'tr-TR', 6000);
        // cancel: başladıktan 0,6 sn sonra; ardından 1,5 sn olaylar beklenir.
        k.iptal = await konus('This is a much longer sentence that keeps speaking for several seconds, so cancel can stop it in the middle.', 'en-US', 5000, (s, bitir) => {
          setTimeout(() => { s.iptalOncesi = ss.speaking; ss.cancel(); s.olaylar.push('cancel()'); setTimeout(() => bitir('iptal-sonrasi'), 1500); }, 600);
        });
        k.iptalSonrasiYeniden = await konus('Hello again.', 'en-US', 4000);
        // pause / resume: duraklarken yeni kelime sınırı gelmemeli, sürünce gelmeli.
        k.durakla = await konus('Now we test pause and resume on one long sentence, which should go on after the pause ends.', 'en-US', 10000, (s, bitir) => {
          setTimeout(() => {
            ss.pause(); s.olaylar.push('pause()'); s.sinirDurakladiginda = s.sinirlar.length;
            setTimeout(() => {
              s.duraklamadaYeniSinir = s.sinirlar.length - s.sinirDurakladiginda; s.duraklamadaPaused = ss.paused;
              ss.resume(); s.olaylar.push('resume()'); s.sinirSurdugunde = s.sinirlar.length;
              setTimeout(() => { s.surunceYeniSinir = s.sinirlar.length - s.sinirSurdugunde; bitir('bekleme-bitti'); }, 4000);
            }, 1200);
          }, 700);
        });
      }
      r.konusma = k;
    }
    if (tur === 'medya') {
      // Ana sohbet, 30 Ara: Edge ve Gemini (<audio>) 1 cümlede duruyordu. Kart "çalıyor"ken sesli bir <audio> (1 sn ton)
      // üç kez art arda çalınır: kabuktan sayfaya komut (duraklat, kesinti) gitmemeli, her biri sonuna dek çalmalı.
      const m = { komutlar: [], sonuc: [] };
      const dinle = e => m.komutlar.push(e.detail && e.detail.komut);
      window.addEventListener('readcrew-medya', dinle);
      try { m.kart = await zamanli(K.medya(JSON.stringify({ durum: 'caliyor', kitap: 'Deneme', bolum: 'Ses', kapak: '' }))); }
      catch (e) { m.kart = 'HATA: ' + e; }
      const ton = (() => {
        const hz = 8000, n = hz, v = new DataView(new ArrayBuffer(44 + n * 2));
        const yaz = (o, t) => { for (let i = 0; i < t.length; i++) v.setUint8(o + i, t.charCodeAt(i)); };
        yaz(0, 'RIFF'); v.setUint32(4, 36 + n * 2, true); yaz(8, 'WAVEfmt '); v.setUint32(16, 16, true);
        v.setUint16(20, 1, true); v.setUint16(22, 1, true); v.setUint32(24, hz, true); v.setUint32(28, hz * 2, true);
        v.setUint16(32, 2, true); v.setUint16(34, 16, true); yaz(36, 'data'); v.setUint32(40, n * 2, true);
        for (let i = 0; i < n; i++) v.setInt16(44 + i * 2, Math.round(Math.sin(i / hz * 2 * Math.PI * 440) * 6000), true);
        let s = ''; const b = new Uint8Array(v.buffer);
        for (let i = 0; i < b.length; i++) s += String.fromCharCode(b[i]);
        return 'data:audio/wav;base64,' + btoa(s);
      })();
      for (let i = 0; i < 3; i++) {
        const a = new Audio(ton);
        const bas = performance.now();
        try { await a.play(); } catch (e) { m.sonuc.push('play-hata:' + e.name); continue; }
        const son = await new Promise(res => {
          a.onended = () => res('bitti'); a.onpause = () => res(a.ended ? 'bitti' : 'durdu');
          setTimeout(() => res('zaman-asimi'), 4000);
        });
        m.sonuc.push(son + '@' + Math.round(performance.now() - bas));
        await new Promise(res => setTimeout(res, 300));
      }
      await new Promise(res => setTimeout(res, 800));
      window.removeEventListener('readcrew-medya', dinle);
      try { await zamanli(K.medya(JSON.stringify({ durum: 'kapandi' }))); } catch (e) {}
      r.medya = m;
    }
    if (tur === 'dis') {
      const a1 = Object.assign(document.createElement('a'), { href: 'https://example.com/yeni-pencere', target: '_blank' });
      const a2 = Object.assign(document.createElement('a'), { href: 'https://example.com/ayni-pencere' });
      document.body.append(a1, a2);
      a1.click();
      await new Promise(res => setTimeout(res, 800));
      a2.click();
      await new Promise(res => setTimeout(res, 800));
      a1.remove(); a2.remove();
      r.adresSonra = location.href;
    }
    return r;
    """
}
