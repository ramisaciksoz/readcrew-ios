import AVFoundation
import MediaPlayer
import os
import UIKit
import WebKit

/// Ses kapalıyken uyarı ve ses tamamen kısılınca bekleme (Android'le aynı davranış; sitede değişiklik yok).
/// - Sayfa sesli bir şey çalmaya başlarsa (dinleme, konuşma, kelime sesi, önizleme, sesli mesaj, cihazın okuması)
///   kabuğun betiği haber verir ("caliyor|ses" ya da "caliyor|konusma", her biri 1,5 sn'de en çok bir).
/// - Ses düzeyi izlenir (AVAudioSession.outputVolume). Tamamen kapanınca (0) sayfaya "kapandi" denir: betik çalan
///   sesleri olduğu yerde bekletir (hız 0; pause değil, sayfanın onpause'u işi bitirmesin), cihazın okumasını
///   duraklatır. Açılınca "acildi": kaldığı yerden sürer. Her haberde o anki durum yeniden söylenir: bir olay kaçarsa
///   ses takılı kalmaz. Sayfaya window'da iptal edilebilir "readcrew-ses" olayı gider (preventDefault: dokunulmaz).
/// - Bant: bekletince "Ses kapalı · Ses açılınca devam eder" (ses açılana kadar); sayfa beklemeyi istemezse
///   "Ses kapalı · Dinlemek için sesi aç" (8 sn); ses açılıp hâlâ çok kısıksa (≤ 0,1) "Ses çok kısık" (8 sn).
///   Her basışta yeniden çıkar; açıksa süresi baştan başlar. Sessiz düğmesi sorun değil: oturum .playback.
/// - Yeri (Android'in D'si): oynatıcının tam yerinde; kelime penceresi açıksa onun hemen üstünde; ikisi de yoksa altta.
///   "Sesi aç" düğmesi: iOS'ta uygulama sesi kendisi açamaz, düğmenin yerinde sistemin ses çubuğu (MPVolumeView) çıkar.
final class SesUyarisi: NSObject, WKScriptMessageHandler {
    /// sesOnerisi: telefonun sesiyle okuma başladı, o dilde iPhone'da kaliteli ses yok (TelefonSesi): "Ses robot gibi mi?"
    /// bandı, düğmesi "Nasıl?" (rehberi açar). Ses bandı varken çıkmaz; ses bandı gelirse onun yerini alır.
    enum Bant: Equatable { case bekliyor, uyari, cokKisik, sesOnerisi }

    /// Bandın yeri: oynatici (varsayılan; oynatıcının yerinde, kelime penceresi açıksa onun üstünde, yoksa altta),
    /// ust (durum çubuğunun altı), ustAlti (sitenin üst çubuklarının altı), alt (oynatıcının üstü).
    enum Yer: String { case oynatici, ust, ustAlti, alt }

    /// Sayfadaki yer (window.__readcrewSesYeri): görünen kelime penceresi ya da oynatıcı, CSS pikseli (= nokta).
    struct SayfaYeri: Equatable {
        enum Tur: String { case oynatici, pencere }
        let tur: Tur
        let cerceve: CGRect
        let sayfaGenisligi: CGFloat

        static func coz(_ metin: String?) -> SayfaYeri? {
            guard let veri = metin?.data(using: .utf8),
                  let kok = (try? JSONSerialization.jsonObject(with: veri)) as? [String: Any],
                  let yer = kok["yer"] as? [String: Any],
                  let tur = (yer["tur"] as? String).flatMap(Tur.init(rawValue:)),
                  let x = (yer["x"] as? NSNumber)?.doubleValue, let y = (yer["y"] as? NSNumber)?.doubleValue,
                  let g = (yer["g"] as? NSNumber)?.doubleValue, let h = (yer["h"] as? NSNumber)?.doubleValue,
                  g > 0, h > 0 else { return nil }
            let gen = (kok["gen"] as? NSNumber)?.doubleValue ?? 0
            return SayfaYeri(tur: tur, cerceve: CGRect(x: x, y: y, width: g, height: h), sayfaGenisligi: CGFloat(gen))
        }
    }

    static let ad = "readcrewSes"
    static let gorunmeSuresi: TimeInterval = 8
    static let kisikSiniri: Float = 0.1

    weak var sahip: AnaGorunumDenetleyici?
    var yer: Yer = .oynatici
    private var bant: SesBandi?
    private var yerlesiyor = false  // sayfaya yer soruldu, cevap bekleniyor
    private var cerceveli = false  // bant çerçeveyle yerleşti (oynatıcı/pencere): döndürünce yeniden
    private var bantTuru: Bant?
    private var bantSayaci: DispatchWorkItem?
    private var seviyeGozlemcisi: NSKeyValueObservation?
    private var yoklama: Timer?
    private var kapali = false  // son bilinen: ses tamamen kapalı mı
    private var tutuluyor = false  // betik şu an bir şeyi bekletiyor mu
    private let gunluk = Logger(subsystem: Ayarlar.kimlik, category: "ses")

    override init() {
        super.init()
        let oturum = AVAudioSession.sharedInstance()
        kapali = SesUyarisi.kapaliMi(oturum.outputVolume)
        seviyeGozlemcisi = oturum.observe(\.outputVolume, options: [.new]) { [weak self] _, degisim in
            guard let yeni = degisim.newValue else { return }
            DispatchQueue.main.async { self?.seviyeDegisti(yeni) }
        }
    }

    /// Sayfanın betiklerinden önce (yalnız ana çerçevede) çalışır; kabuk durumu window.__readcrewSes(kapali) ile söyler.
    static let betik = """
(function () {
  var kanal = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(ad);
  if (!kanal || window.__readcrewSesKancasi) return;
  Object.defineProperty(window, '__readcrewSesKancasi', { value: true });
  var yolla = function (h) { try { kanal.postMessage(h); } catch (e) {} };
  // Çalma başlıyor: kabuk ses oturumunu sesin çeşidine göre ayarlar ('ses': WebKit <audio>, 'konusma': telefonun sesi).
  var sonCalma = {};
  var caliyor = function (tur) {
    var t = Date.now();
    if (t - (sonCalma[tur] || 0) < 1500) return;
    sonCalma[tur] = t;
    yolla('caliyor|' + tur);
  };
  // Telefonun sesiyle okunan dil (her dil bir kez): kabuk o dilde kaliteli ses yoksa öneri bandını gösterir.
  var soylenenDiller = {};
  var konusmaDili = function (u) {
    var d = '';
    try { d = String((u && u.lang) || document.documentElement.lang || ''); } catch (e) {}
    var k = d.split('-')[0].toLowerCase();
    if (!k || soylenenDiller[k]) return;
    soylenenDiller[k] = 1;
    yolla('konusma|' + d);
  };
  var sesKapali = false, izinli = true, konusmaTutuldu = false;
  var tutulanlar = [], calarlar = [];
  var sozBekleyen = new WeakSet(), bekcili = new WeakSet();
  var M = window.HTMLMediaElement && window.HTMLMediaElement.prototype;
  var asilCal = M && M.play, asilDur = M && M.pause;
  var kaynak = function (m) { return String(m.currentSrc || m.src || ''); };
  var hazirlik = function (m) { var k = kaynak(m); return /^data:audio\\//i.test(k) && k.length < 4096; };
  var sesli = function (m) { return !m.muted && m.volume !== 0 && !hazirlik(m); };
  var kayit = function (m) { for (var i = 0; i < tutulanlar.length; i++) if (tutulanlar[i].m === m) return tutulanlar[i]; return null; };
  var ekle = function (m) {
    calarlar = calarlar.filter(function (x) { return x !== m && (!x.paused || kayit(x)); });
    calarlar.push(m);
  };
  // Sayfa beklerken hızı geri verirse (ör. yeni kaynakta) yeniden 0.
  var bekci = function () {
    var m = this, x = kayit(m);
    if (sesKapali && izinli && x && x.yol === 'hiz' && m.playbackRate !== 0) { x.hiz = m.playbackRate; m.playbackRate = 0; }
  };
  // Çalanı olduğu yerde beklet: hız 0 (pause değil: sayfanın onpause'u işi bitirmesin). WebKit 0'ı almazsa yedek yol
  // pause, ama yalnız play sözü sonuçlanmışsa (söz beklerken pause, sayfanın play()'ini AbortError'la reddeder).
  // Dönüş: 'yeni' (şimdi tutuldu), 'eski' (zaten tutuluyordu), '' (tutulmadı).
  var tut = function (m) {
    if (!izinli || m.paused || m.ended) return '';
    var x = kayit(m);
    if (x) { if (x.yol === 'hiz' && m.playbackRate !== 0) { x.hiz = m.playbackRate; m.playbackRate = 0; } return 'eski'; }
    var hiz = m.playbackRate || 1;
    try { m.playbackRate = 0; } catch (e) {}
    if (m.playbackRate === 0) {
      tutulanlar.push({ m: m, hiz: hiz, yol: 'hiz' });
      if (!bekcili.has(m)) { bekcili.add(m); m.addEventListener('ratechange', bekci); }
      return 'yeni';
    }
    if (sozBekleyen.has(m)) return '';
    tutulanlar.push({ m: m, hiz: hiz, yol: 'durdur', kaynak: kaynak(m), yer: m.currentTime || 0, sayfaDurdurdu: false });
    asilDur.call(m);
    return 'yeni';
  };
  var konusmayiTut = function () {
    try {
      var s = window.speechSynthesis;
      if (s && s.speaking && !s.paused) { s.pause(); konusmaTutuldu = true; return true; }
    } catch (e) {}
    return false;
  };
  var hepsiniTut = function () {
    var adaylar = calarlar.slice(), yeni = false;
    var belgede = document.querySelectorAll ? document.querySelectorAll('audio, video') : [];
    for (var i = 0; i < belgede.length; i++) if (adaylar.indexOf(belgede[i]) < 0) adaylar.push(belgede[i]);
    adaylar.forEach(function (m) {
      if (!m.paused && !m.ended && sesli(m) && !sozBekleyen.has(m) && tut(m) === 'yeni') yeni = true;
    });
    if (konusmayiTut()) yeni = true;
    return yeni;
  };
  // Açılınca: hâlâ 0 olan hızlar geri, yedek yolda duranlar (kaynak ve yer aynıysa, sayfa kendisi durdurmadıysa) yeniden.
  var birak = function () {
    var liste = tutulanlar;
    tutulanlar = [];
    liste.forEach(function (x) {
      var m = x.m;
      if (x.yol === 'hiz') {
        if (m.playbackRate === 0) m.playbackRate = x.hiz;
      } else if (!x.sayfaDurdurdu && m.paused && kaynak(m) === x.kaynak && Math.abs((m.currentTime || 0) - x.yer) < 1) {
        try { var p = asilCal.call(m); if (p && p.catch) p.catch(function () {}); } catch (e) {}
      }
    });
    var konusma = konusmaTutuldu;
    if (konusmaTutuldu) {
      konusmaTutuldu = false;
      try {
        window.speechSynthesis.resume();
        setTimeout(function () { try { if (window.speechSynthesis.paused) window.speechSynthesis.resume(); } catch (e) {} }, 800);
      } catch (e) {}
    }
    return liste.length > 0 || konusma;
  };
  var olay = function (tur) {
    try { return window.dispatchEvent(new CustomEvent('readcrew-ses', { detail: { tur: tur }, cancelable: true })); } catch (e) { return true; }
  };
  var caldiKapaliyken = function () {
    if (!sesKapali) return;
    if (izinli) yolla('tutuldu'); else yolla('uyar');
  };
  // Kabuk her ses düzeyi haberinde o anki durumu söyler (bir olay kaçarsa ses takılı kalmaz).
  Object.defineProperty(window, '__readcrewSes', { value: function (kapali) {
    kapali = !!kapali;
    if (kapali !== sesKapali) {
      sesKapali = kapali;
      if (kapali) {
        izinli = olay('kapandi');
        if (izinli && hepsiniTut()) yolla('tutuldu');
      } else {
        olay('acildi');
        izinli = true;
        if (birak()) yolla('birakildi');
      }
    } else if (kapali) {
      if (izinli && hepsiniTut()) yolla('tutuldu');
    } else if (tutulanlar.length || konusmaTutuldu) {
      if (birak()) yolla('birakildi');
    }
  } });
  if (M && typeof asilCal === 'function') {
    M.play = function () {
      var m = this, s = false;
      try { s = sesli(m); } catch (e) {}
      if (s) { ekle(m); caliyor('ses'); }
      var p = asilCal.apply(m, arguments);
      if (s && p && typeof p.then === 'function') {
        sozBekleyen.add(m);
        p.then(function () {
          sozBekleyen.delete(m);
          if (sesKapali) { if (izinli) tut(m); caldiKapaliyken(); }
        }, function () { sozBekleyen.delete(m); });
      } else if (s && sesKapali) {
        if (izinli) tut(m);
        caldiKapaliyken();
      }
      return p;
    };
    M.pause = function () {
      var x = kayit(this);
      if (x) x.sayfaDurdurdu = true;
      return asilDur.apply(this, arguments);
    };
  }
  var S = window.speechSynthesis && Object.getPrototypeOf(window.speechSynthesis);
  if (S && typeof S.speak === 'function') {
    var konus = S.speak;
    S.speak = function (u) {
      var s = false;
      try { s = !u || u.volume !== 0; } catch (e) {}
      if (s) { caliyor('konusma'); konusmaDili(u); }
      var sonuc = konus.apply(this, arguments);
      if (s && sesKapali) {
        if (izinli) {
          konusmayiTut();
          try {
            if (u && u.addEventListener) u.addEventListener('start', function () { if (sesKapali && izinli) konusmayiTut(); }, { once: true });
          } catch (e) {}
          konusmaTutuldu = true;
        }
        caldiKapaliyken();
      }
      return sonuc;
    };
  }
  // Bandın yeri (kabuk sorar): görünen kelime penceresi (#panel) ya da oynatıcı (#dinleme_hap); ikisi de yoksa yer: null.
  var gorunen = function (kimlik) {
    var e = document.getElementById ? document.getElementById(kimlik) : null;
    if (!e || e.hidden || !e.getBoundingClientRect) return null;
    try {
      var st = window.getComputedStyle ? window.getComputedStyle(e) : null;
      if (st && (st.display === 'none' || st.visibility === 'hidden' || Number(st.opacity) === 0)) return null;
    } catch (h) {}
    var r = e.getBoundingClientRect();
    if (r.width < 80 || r.height < 24 || r.bottom <= 0 || r.top >= (window.innerHeight || 0) - 4) return null;
    return { x: r.left, y: r.top, g: r.width, h: r.height };
  };
  Object.defineProperty(window, '__readcrewSesYeri', { value: function () {
    var y = gorunen('panel'), tur = 'pencere';
    if (!y) { y = gorunen('dinleme_hap'); tur = 'oynatici'; }
    if (y) y.tur = tur;
    return JSON.stringify({ yer: y, gen: window.innerWidth || 0, yuk: window.innerHeight || 0 });
  } });
})();
"""

    static func kapaliMi(_ seviye: Float) -> Bool { seviye <= 0.001 }

    static func cokKisikMi(_ seviye: Float) -> Bool { !kapaliMi(seviye) && seviye <= kisikSiniri }

    static func durumBetigi(kapali: Bool) -> String { "window.__readcrewSes && window.__readcrewSes(\(kapali))" }

    static func metin(_ bant: Bant) -> (baslik: String, aciklama: String) {
        switch bant {
        case .bekliyor:
            return (Metin.sec(tr: "Ses kapalı", en: "Volume is off", de: "Ton ist aus"),
                    Metin.sec(tr: "Ses açılınca devam eder", en: "Resumes when you turn it up", de: "Geht weiter, wenn du lauter stellst"))
        case .uyari:
            return (Metin.sec(tr: "Ses kapalı", en: "Volume is off", de: "Ton ist aus"),
                    Metin.sec(tr: "Dinlemek için sesi aç", en: "Turn it up to listen", de: "Stell lauter, um zu hören"))
        case .cokKisik:
            return (Metin.sec(tr: "Ses çok kısık", en: "Volume is very low", de: "Sehr leise"),
                    Metin.sec(tr: "Duymak için sesi aç", en: "Turn it up to hear", de: "Stell lauter, um es zu hören"))
        case .sesOnerisi:
            let ipad = UIDevice.current.userInterfaceIdiom == .pad
            return (Metin.sec(tr: "Ses robot gibi mi?", en: "Sounds robotic?", de: "Klingt es roboterhaft?"),
                    Metin.sec(tr: ipad ? "iPad'e doğal bir ses indir" : "iPhone'a doğal bir ses indir",
                              en: ipad ? "Get a natural voice for your iPad" : "Get a natural voice for your iPhone",
                              de: "Lade eine natürliche Stimme"))
        }
    }

    static var oneriDugmesi: String { Metin.sec(tr: "Nasıl?", en: "How?", de: "Wie?") }

    // MARK: - Sayfadan gelen haberler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let koken = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame, koken.protocol.lowercased() == "https", Ayarlar.bizimAd(koken.host),
              let haber = message.body as? String else { return }
        if haber.hasPrefix("konusma|") {
            konusmaBasladi(String(haber.dropFirst("konusma|".count)))
            return
        }
        switch haber {
        case "caliyor", "caliyor|konusma", "caliyor|ses":
            // Çalma başlıyor: ses oturumu etkin olsun ki düzey haberleri gelsin; sonra o anki durum sayfaya. WebKit
            // <audio>'sunda oturum karışan olur (SesOturumu: yoksa WebKit'in sesiyle birbirini keser).
            SesOturumu.calmaBasladi(haber == "caliyor|ses" ? .web : .konusma) { [weak self] seviye in
                self?.seviyeDegisti(seviye)
            }
        case "tutuldu":
            tutuluyor = true
            yoklamayiBaslat()
            goster(.bekliyor)
        case "birakildi":
            tutuluyor = false
            yoklamayiDurdur()
            if bantTuru == .bekliyor { sesGeldi() }
        case "uyar":
            goster(.uyari)
        default:
            break
        }
    }

    /// Yalnız deneme kipinde: bandın ekran görüntüsü için (AnaGorunumDenetleyici.denemeSesBandi). cubuk: "Sesi aç"a
    /// basılmış hâli (simülatörde sistemin çubuğu görünmediği için yerine aynı boyda sıradan çubuk).
    func denemeGoster(_ tur: Bant, yer: Yer? = nil, cubuk: Bool = false) {
        if let yer = yer { self.yer = yer }
        SesBandi.denemeCubugu = true
        goster(tur)
        guard cubuk else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.bant?.sesAcBasildi() }
    }

    /// Bandın dikey yeri (güvenli alana göre; sitenin üst çubukları iPhone'da ~87 nk, iPad'de ~78 nk; alttaki
    /// "Türkçesi" düğmesi ve oynatıcı güvenli alanın altından ~120–135 nk yukarıda). oynatici çerçeveyle yerleşir.
    static func dikeyKisit(_ yer: Yer, bant: UIView, kok: UIView) -> NSLayoutConstraint {
        switch yer {
        case .ust, .oynatici: return bant.topAnchor.constraint(equalTo: kok.safeAreaLayoutGuide.topAnchor, constant: 10)
        case .ustAlti: return bant.topAnchor.constraint(equalTo: kok.safeAreaLayoutGuide.topAnchor, constant: 96)
        case .alt: return bant.bottomAnchor.constraint(equalTo: kok.safeAreaLayoutGuide.bottomAnchor, constant: -150)
        }
    }

    /// oynatici yerinde bandın çerçevesi (kökte). web: web görünümünün kökteki çerçevesi; guvenli: kökün güvenli alanı;
    /// yukseklik: verilen genişlikte bandın sığdığı yükseklik.
    /// - oynatıcı görünüyorsa onu tümüyle örter (kenarlarından 3 nk taşar; yazı sığmazsa ortası aynı kalıp uzar);
    /// - kelime penceresi açıksa onun 10 nk üstünde (yer yoksa en üstte), pencerenin ortasında;
    /// - ikisi de yoksa altta, ev çizgisinin 12 nk üstünde.
    static func cerceve(sayfaYeri: SayfaYeri?, web: CGRect, guvenli: CGRect, kok: CGRect,
                        yukseklik: (CGFloat) -> CGFloat) -> CGRect {
        let enGenis = max(120, min(kok.width - 24, 440))
        let sinirla = { (r: CGRect) -> CGRect in
            var r = r
            r.origin.x = min(max(r.minX, kok.minX + 4), kok.maxX - 4 - r.width)
            return r
        }
        if let yer = sayfaYeri {
            let olcek = yer.sayfaGenisligi > 0 ? web.width / yer.sayfaGenisligi : 1
            let r = CGRect(x: web.minX + yer.cerceve.minX * olcek, y: web.minY + yer.cerceve.minY * olcek,
                           width: yer.cerceve.width * olcek, height: yer.cerceve.height * olcek)
            switch yer.tur {
            case .oynatici:
                let gen = min(r.width + 6, kok.width - 8)
                let yuk = max(r.height + 6, yukseklik(gen))
                return sinirla(CGRect(x: r.midX - gen / 2, y: r.midY - yuk / 2, width: gen, height: yuk))
            case .pencere:
                let gen = min(max(r.width - 16, 120), enGenis)
                let yuk = yukseklik(gen)
                let ust = r.minY - 10 - yuk
                let y = ust >= guvenli.minY + 90 ? ust : guvenli.minY + 10
                return sinirla(CGRect(x: r.midX - gen / 2, y: y, width: gen, height: yuk))
            }
        }
        let yuk = yukseklik(enGenis)
        return CGRect(x: kok.midX - enGenis / 2, y: guvenli.maxY - 12 - yuk, width: enGenis, height: yuk)
    }

    /// Döndürünce ya da pencere boyu değişince: çerçeveyle yerleşen bant yeniden yerleşir.
    func boyutDegisti() {
        yenidenYerlestir(canli: false)
    }

    /// Sayfaya yeniden sorup bandı yeni yerine taşır (canli: kayarak). Biçim değiştiyse (oynatıcı ↔ pencere) yeniden
    /// kurulur; kullanıcı çubukla ayarlıyorsa kurulmaz, yalnız taşınır.
    private func yenidenYerlestir(canli: Bool) {
        guard let bant = bant, cerceveli, let kok = sahip?.view else { return }
        sayfadakiYer { [weak self, weak bant] yer in
            guard let self = self, let bant = bant, self.bant === bant else { return }
            if bant.hap != (yer?.tur == .oynatici), !bant.cubukAcik, let tur = self.bantTuru {
                bant.removeFromSuperview()
                self.bant = nil
                self.bandiKur(tur, kok: kok, sayfaYeri: yer, sonraOlc: false)
            } else {
                self.yerlestir(bant, kok: kok, sayfaYeri: yer, canli: canli)
            }
        }
    }

    /// Yeni sayfa yüklenince: betiğin durumu sıfırdan başlar, kabuğun bildiği durum söylenir.
    func sayfaYuklendi() {
        sayfayaSoyle(kapali: kapali)
    }

    // MARK: - Ses düzeyi

    private func seviyeDegisti(_ seviye: Float) {
        let simdiKapali = SesUyarisi.kapaliMi(seviye)
        let acildi = kapali && !simdiKapali
        let bekliyordu = tutuluyor || bantTuru == .bekliyor
        let cubukla = bant?.cubukAcik == true  // kullanıcı bandın ses çubuğuyla ayarlıyor
        kapali = simdiKapali
        sayfayaSoyle(kapali: simdiKapali)  // her haberde o anki durum
        guard !simdiKapali else {
            if cubukla, bantTuru == .bekliyor { bantSayaci?.cancel(); bantSayaci = nil }  // çubukla yeniden 0'a indi
            return
        }
        if bantTuru == .bekliyor || bantTuru == .uyari || (cubukla && bantTuru == .cokKisik) { sesGeldi() }
        if acildi, bekliyordu, !cubukla, SesUyarisi.cokKisikMi(seviye) { goster(.cokKisik) }
        if !tutuluyor { yoklamayiDurdur() }
    }

    /// Ses geldi: bant kapanır; kullanıcı çubukla ayarlıyorsa son değişiklikten 1,5 sn sonra (parmağın altından kaçmasın).
    private func sesGeldi() {
        guard bant?.cubukAcik == true else { gizle(); return }
        bantSayaci?.cancel()
        let is_ = DispatchWorkItem { [weak self] in self?.gizle() }
        bantSayaci = is_
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: is_)
    }

    /// Sayfaya bandın yerini sorar (en çok 1 sn beklenir; cevap gelmezse yer bilinmiyor sayılır).
    private func sayfadakiYer(_ son: @escaping (SayfaYeri?) -> Void) {
        guard let web = sahip?.webView, Ayarlar.bizimMi(web.url) else {
            DispatchQueue.main.async { son(nil) }  // hep sonradan (çağıran önce durumunu yazsın)
            return
        }
        var bitti = false
        let tamam = { (yer: SayfaYeri?) in
            guard !bitti else { return }
            bitti = true
            son(yer)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { tamam(nil) }
        web.evaluateJavaScript("window.__readcrewSesYeri ? window.__readcrewSesYeri() : ''") { sonuc, _ in
            tamam(SayfaYeri.coz(sonuc as? String))
        }
    }

    private func sayfayaSoyle(kapali: Bool) {
        guard let web = sahip?.webView, Ayarlar.bizimMi(web.url) else { return }
        web.evaluateJavaScript(SesUyarisi.durumBetigi(kapali: kapali), completionHandler: nil)
    }

    /// Beklerken düzey haberi kaçmasın diye saniyede bir bakılır (ses oturumu o sırada etkin olmayabilir).
    private func yoklamayiBaslat() {
        guard yoklama == nil else { return }
        SesOturumu.etkinlestir()
        yoklama = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.seviyeDegisti(AVAudioSession.sharedInstance().outputVolume)
        }
    }

    private func yoklamayiDurdur() {
        yoklama?.invalidate()
        yoklama = nil
    }

    // MARK: - Telefonun sesi önerisi

    /// Her dil (bölgesiyle: en-us, en-gb) bu açılışta bir kez önerilir.
    private var onerilenDiller = Set<String>()

    /// Sayfa telefonun sesiyle okutmaya başladı (dil: "en-US" gibi). Okuyacak ses basitse öneri bandı. Ses, rozet ve
    /// okuma gibi YerelSes'in seçimiyle bulunur (o bölgenin sesi; yoksa dilin en kalitelisi): UK aksanıyla basit İngiliz
    /// sesi okuyorsa, telefonda Amerikan Premium ses olsa da bant çıkar.
    private func konusmaBasladi(_ dil: String) {
        let kok = String(dil.split(separator: "-").first ?? Substring(dil)).lowercased()
        guard !kok.isEmpty, kok.allSatisfy({ $0.isLetter }) else { return }
        TelefonSesi.sonKitapDili = kok
        TelefonSesi.sonOkunanDil = dil
        let anahtar = dil.replacingOccurrences(of: "_", with: "-").lowercased()
        guard !onerilenDiller.contains(anahtar) else { return }
        onerilenDiller.insert(anahtar)
        // Ses listesi arka kuyrukta (ana iş parçacığını bekletebiliyor); sonuç ana iş parçacığında.
        YerelSes.sesBilgisi(dil: dil) { [weak self] bilgi in
            guard let self = self else { return }
            // O dilde hiç ses yoksa da öneri: indirmek gerekir.
            let iyi = bilgi.map { $0["kalite"] != YerelSes.Kalite.basit.rawValue } ?? false
            self.sahip?.denemeModu?.kaydet(olay: "telefonSesi", deger: "\(kok) \(iyi ? "kaliteli" : "basit")")
            guard !iyi else { return }
            // Sayfa kendi "Basit ses" uyarısını oynatıcının üstünde gösteriyorsa (Ramis'in seçimi, Soru 4 › C;
            // window.__readcrewSesHapi) kabuğun bandı çıkmaz. Eski sayfada (bayrak yok) bant yine çıkar.
            self.sayfaUyariyorMu { [weak self] sayfada in
                guard !sayfada else { return }
                // Okuma başlasın, oynatıcı yerine otursun; sonra bant (ses bandı çıktıysa öneri çıkmaz).
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.goster(.sesOnerisi) }
            }
        }
    }

    /// Sayfa "Basit ses" uyarısını kendisi gösteriyor mu (Soru 4 › C)?
    static let sayfaHapBetigi = "!!window.__readcrewSesHapi"

    private func sayfaUyariyorMu(_ son: @escaping (Bool) -> Void) {
        guard let web = sahip?.webView, Ayarlar.bizimMi(web.url) else { return son(false) }
        web.evaluateJavaScript(SesUyarisi.sayfaHapBetigi) { sonuc, _ in son((sonuc as? Bool) == true) }
    }

    // MARK: - Bant

    private func goster(_ tur: Bant) {
        if tur == .sesOnerisi, bant != nil || yerlesiyor { return }   // ses bandı varken öneri çıkmaz
        if tur != .sesOnerisi, bantTuru == .sesOnerisi, let eski = bant {   // ses bandı önerinin yerine (düğmesi başka)
            bantSayaci?.cancel()
            bantSayaci = nil
            eski.removeFromSuperview()
            bant = nil
            bantTuru = nil
        }
        let yazi = SesUyarisi.metin(tur)
        if let deneme = sahip?.denemeModu {
            deneme.kaydet(olay: "sesBandi", deger: "\(tur)")
        }
        if let bant = bant {
            bant.guncelle(baslik: yazi.baslik, aciklama: yazi.aciklama)
            if cerceveli { yenidenYerlestir(canli: true) }  // bu arada pencere açılmış/oynatıcı gelmiş olabilir
        } else if yer == .oynatici {
            if !yerlesiyor {
                yerlesiyor = true
                sayfadakiYer { [weak self] sayfaYeri in
                    guard let self = self else { return }
                    self.yerlesiyor = false
                    // Bu arada kapandıysa kurulmaz; türü değiştiyse son türün yazısıyla.
                    guard self.bant == nil, let tur = self.bantTuru, let kok = self.sahip?.view else { return }
                    self.bandiKur(tur, kok: kok, sayfaYeri: sayfaYeri)
                }
            }
        } else if let kok = sahip?.view {
            bandiKur(tur, kok: kok, sayfaYeri: nil)
        }
        if bantTuru != tur || (bant == nil && !yerlesiyor) {
            UIAccessibility.post(notification: .announcement, argument: "\(yazi.baslik). \(yazi.aciklama)")
        }
        bantTuru = tur
        bantSayaci?.cancel()
        bantSayaci = nil
        guard tur != .bekliyor else { return }  // bekletme bandı ses açılana kadar kalır
        let is_ = DispatchWorkItem { [weak self] in self?.gizle() }
        bantSayaci = is_
        DispatchQueue.main.asyncAfter(deadline: .now() + SesUyarisi.gorunmeSuresi, execute: is_)
    }

    private func bandiKur(_ tur: Bant, kok: UIView, sayfaYeri: SayfaYeri?, sonraOlc: Bool = true) {
        let yazi = SesUyarisi.metin(tur)
        let hap = yer == .oynatici && sayfaYeri?.tur == .oynatici
        let oneri = tur == .sesOnerisi
        var eylem: (() -> Void)?
        if oneri {
            eylem = { [weak self] in
                self?.gizle()
                self?.sahip?.telefonSesiRehberi()
            }
        }
        let yeni = SesBandi(baslik: yazi.baslik, aciklama: yazi.aciklama, hap: hap,
                            simge: oneri ? "waveform" : "speaker.slash.fill",
                            dugmeYazisi: oneri ? SesUyarisi.oneriDugmesi : SesBandi.dugmeYazisi,
                            dugmeEylemi: eylem,
                            kapat: { [weak self] in self?.gizle() },
                            cubukAcildi: { [weak self] in self?.cubukAcildi() })
        kok.addSubview(yeni)
        if yer == .oynatici {
            cerceveli = true
            yeni.translatesAutoresizingMaskIntoConstraints = true
            yerlestir(yeni, kok: kok, sayfaYeri: sayfaYeri)
            if let deneme = sahip?.denemeModu {
                deneme.kaydet(olay: "sesBandiYeri", deger: sayfaYeri?.tur.rawValue ?? "alt")
            }
            // Dinleme yeni başladıysa oynatıcı o an kayarak geliyor olabilir (yeri kayarken ölçülür): biraz sonra iki kez
            // yeniden ölçülür, yeri değiştiyse bant da kayarak gider.
            if sonraOlc {
                for gecikme in [0.35, 1.0] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + gecikme) { [weak self] in self?.yenidenYerlestir(canli: true) }
                }
            }
        } else {
            cerceveli = false
            yeni.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                SesUyarisi.dikeyKisit(yer, bant: yeni, kok: kok),
                yeni.centerXAnchor.constraint(equalTo: kok.centerXAnchor),
                yeni.leadingAnchor.constraint(greaterThanOrEqualTo: kok.leadingAnchor, constant: 16),
                yeni.trailingAnchor.constraint(lessThanOrEqualTo: kok.trailingAnchor, constant: -16),
                yeni.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
            ])
        }
        bant = yeni
        yeni.alpha = 0
        yeni.transform = CGAffineTransform(translationX: 0, y: asagidanMi ? 24 : -24)
        UIView.animate(withDuration: 0.25) {
            yeni.alpha = 1
            yeni.transform = .identity
        }
    }

    /// Bant altta mı (giriş ve çıkış aşağıdan): alt ve oynatici (pencerenin üstündeyken de aşağıdan gelir).
    private var asagidanMi: Bool { yer == .alt || yer == .oynatici }

    private func yerlestir(_ bant: SesBandi, kok: UIView, sayfaYeri: SayfaYeri?, canli: Bool = false) {
        var web = kok.bounds
        if let gorunum = sahip?.webView { web = gorunum.convert(gorunum.bounds, to: kok) }
        let cerceve = SesUyarisi.cerceve(sayfaYeri: sayfaYeri, web: web, guvenli: kok.safeAreaLayoutGuide.layoutFrame,
                                         kok: kok.bounds, yukseklik: { bant.yukseklik(genislik: $0) }).integral
        guard bant.frame != cerceve else { return }
        if canli, bant.frame != .zero, bant.transform.isIdentity {
            UIView.animate(withDuration: 0.2) {
                bant.frame = cerceve
                bant.layoutIfNeeded()
            }
        } else {
            bant.transform = .identity
            bant.frame = cerceve
        }
        if let deneme = sahip?.denemeModu, canli {
            deneme.kaydet(olay: "sesBandiTasindi", deger: "\(Int(cerceve.minY))")
        }
    }

    /// "Sesi aç"a basıldı, ses çubuğu açıldı: kullanıcı ayarlarken bant kendiliğinden kapanmaz.
    private func cubukAcildi() {
        bantSayaci?.cancel()
        bantSayaci = nil
        if let deneme = sahip?.denemeModu { deneme.kaydet(olay: "sesCubugu", deger: "acildi") }
    }

    private func gizle() {
        bantSayaci?.cancel()
        bantSayaci = nil
        bantTuru = nil
        guard let bant = bant else { return }
        self.bant = nil
        let kayma: CGFloat = asagidanMi ? 24 : -24
        UIView.animate(withDuration: 0.25, animations: {
            bant.alpha = 0
            bant.transform = CGAffineTransform(translationX: 0, y: kayma)
        }, completion: { _ in bant.removeFromSuperview() })
    }
}

/// Ses bandı: ses kapalı simgesi, iki satır yazı ve "Sesi aç" düğmesi. iOS'ta uygulama sesi kendisi açamaz: düğmeye
/// basınca yerinde sistemin ses çubuğu (MPVolumeView) açılır, kaydırınca ses açılır. hap: oynatıcının yerindeyken onun
/// gibi uçları tam yuvarlak ve tek satır. Düz zemin (bulanık değil: altındaki oynatıcının düğmeleri sızmasın).
/// Zemine dokununca kapanır (düğmeye ve çubuğa dokunuş kapatmaz).
final class SesBandi: UIView, UIGestureRecognizerDelegate {
    static let koyuMavi = UIColor(red: 0.45, green: 0.68, blue: 1, alpha: 1)  // karanlıkta (koyu mavi seçilmiyor)
    static let vurgu = UIColor { $0.userInterfaceStyle == .dark ? SesBandi.koyuMavi : Ayarlar.mavi }
    static let zeminRengi = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.2, green: 0.21, blue: 0.27, alpha: 1) : .white }
    static let kenarRengi = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.14) : UIColor(white: 0, alpha: 0.08) }
    static var dugmeYazisi: String { Metin.sec(tr: "Sesi aç", en: "Turn up", de: "Lauter") }
    static var cubukIpucu: String { Metin.sec(tr: "Sağa kaydırarak aç", en: "Slide right to turn up", de: "Nach rechts schieben") }

    private let kapat: () -> Void
    private let cubukAcildi: () -> Void
    private let dugmeEylemi: (() -> Void)?
    let hap: Bool  // oynatıcının yerinde (uçları tam yuvarlak, tek satır)
    private let zemin = UIView()
    private let ust = UILabel()
    private let alt = UILabel()
    private let dugme = UIButton(type: .system)
    private let yigin = UIStackView()
    private var cubuk: UIView?
    static var denemeCubugu = false  // yalnız deneme kipinde (ekran görüntüsü): sistemin çubuğu yerine sıradan çubuk
    private(set) var cubukAcik = false

    /// simge, dugmeYazisi, dugmeEylemi: ses öneri bandı için (dalga simgesi, "Nasıl?", rehberi açar); verilmezse ses bandı
    /// ("Sesi aç": sistemin ses çubuğu).
    init(baslik: String, aciklama: String, hap: Bool, simge simgeAdi: String = "speaker.slash.fill",
         dugmeYazisi: String = SesBandi.dugmeYazisi, dugmeEylemi: (() -> Void)? = nil,
         kapat: @escaping () -> Void, cubukAcildi: @escaping () -> Void) {
        self.kapat = kapat
        self.cubukAcildi = cubukAcildi
        self.dugmeEylemi = dugmeEylemi
        self.hap = hap
        super.init(frame: .zero)
        accessibilityIdentifier = "sesBandi"
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.22
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 4)

        zemin.backgroundColor = SesBandi.zeminRengi
        zemin.layer.borderWidth = 1
        zemin.clipsToBounds = true
        zemin.translatesAutoresizingMaskIntoConstraints = false
        addSubview(zemin)

        let simge = UIImageView(image: UIImage(systemName: simgeAdi))
        simge.tintColor = SesBandi.vurgu
        simge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: hap ? 20 : 22, weight: .semibold)
        simge.setContentHuggingPriority(.required, for: .horizontal)
        simge.setContentCompressionResistancePriority(.required, for: .horizontal)
        simge.isAccessibilityElement = false

        ust.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .systemFont(ofSize: hap ? 16 : 17, weight: .semibold))
        ust.textColor = .label
        alt.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: hap ? 13 : 15))
        alt.textColor = .secondaryLabel
        for etiket in [ust, alt] {
            etiket.adjustsFontForContentSizeCategory = true
            etiket.numberOfLines = hap ? 1 : 0
            etiket.adjustsFontSizeToFitWidth = hap
            etiket.minimumScaleFactor = 0.75
            etiket.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        guncelle(baslik: baslik, aciklama: aciklama)

        var ayar = UIButton.Configuration.filled()
        ayar.cornerStyle = .capsule
        ayar.title = dugmeYazisi
        ayar.baseBackgroundColor = SesBandi.vurgu
        ayar.baseForegroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.05, green: 0.08, blue: 0.17, alpha: 1) : .white }
        ayar.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 15, bottom: 8, trailing: 15)
        ayar.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { gelen in
            var yazi = gelen
            yazi.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 15, weight: .semibold))
            return yazi
        }
        dugme.configuration = ayar
        dugme.setContentHuggingPriority(.required, for: .horizontal)
        dugme.setContentCompressionResistancePriority(.required, for: .horizontal)
        dugme.addTarget(self, action: #selector(dugmeBasildi), for: .touchUpInside)
        dugme.accessibilityIdentifier = "sesBandiDugmesi"

        let yazilar = UIStackView(arrangedSubviews: [ust, alt])
        yazilar.axis = .vertical
        yazilar.spacing = hap ? 0 : 2
        for gorunum in [simge, yazilar, dugme] { yigin.addArrangedSubview(gorunum) }
        yigin.axis = .horizontal
        yigin.alignment = .center
        yigin.spacing = 12
        yigin.setCustomSpacing(10, after: yazilar)
        yigin.translatesAutoresizingMaskIntoConstraints = false
        zemin.addSubview(yigin)

        let bosluk: CGFloat = hap ? 6 : 12
        let sar = heightAnchor.constraint(equalToConstant: 0)  // en kısa boy (çerçeveyle yerleşince çerçeve geçer)
        sar.priority = .fittingSizeLevel
        NSLayoutConstraint.activate([
            zemin.topAnchor.constraint(equalTo: topAnchor),
            zemin.bottomAnchor.constraint(equalTo: bottomAnchor),
            zemin.leadingAnchor.constraint(equalTo: leadingAnchor),
            zemin.trailingAnchor.constraint(equalTo: trailingAnchor),
            yigin.centerYAnchor.constraint(equalTo: zemin.centerYAnchor),
            yigin.topAnchor.constraint(greaterThanOrEqualTo: zemin.topAnchor, constant: bosluk),
            yigin.bottomAnchor.constraint(lessThanOrEqualTo: zemin.bottomAnchor, constant: -bosluk),
            yigin.leadingAnchor.constraint(equalTo: zemin.leadingAnchor, constant: hap ? 18 : 16),
            yigin.trailingAnchor.constraint(equalTo: zemin.trailingAnchor, constant: hap ? -9 : -12),
            sar,
        ])
        let dokunus = UITapGestureRecognizer(target: self, action: #selector(dokunuldu))
        dokunus.delegate = self
        addGestureRecognizer(dokunus)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) kullanılmaz") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let yaricap = hap ? bounds.height / 2 : min(18, bounds.height / 2)
        zemin.layer.cornerRadius = yaricap
        zemin.layer.borderColor = SesBandi.kenarRengi.resolvedColor(with: traitCollection).cgColor
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: yaricap).cgPath
    }

    /// Verilen genişlikte bandın sığdığı en kısa yükseklik.
    func yukseklik(genislik: CGFloat) -> CGFloat {
        let boyut = systemLayoutSizeFitting(CGSize(width: genislik, height: UIView.layoutFittingCompressedSize.height),
                                           withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        return ceil(boyut.height)
    }

    func guncelle(baslik: String, aciklama: String) {
        ust.text = baslik
        alt.text = cubukAcik ? SesBandi.cubukIpucu : aciklama
    }

    /// Denemeler için: bandın iki satırı.
    var metinler: [String] { [ust.text ?? "", alt.text ?? ""] }

    @objc private func dugmeBasildi() {
        if let eylem = dugmeEylemi { eylem() } else { sesAcBasildi() }
    }

    /// "Sesi aç": uygulama sesi kendisi açamaz; düğmenin yerinde sistemin ses çubuğu açılır (yalnız gerçek cihazda görünür).
    @objc func sesAcBasildi() {
        guard !cubukAcik else { return }
        cubukAcik = true
        let yeni: UIView
        if SesBandi.denemeCubugu {
            // Simülatörde sistemin çubuğu görünmez; görüntü için aynısı gibi sıradan çubuk (sistemin çubuğu da UISlider).
            let sirada = UISlider()
            sirada.minimumValue = 0
            sirada.maximumValue = 1
            sirada.value = 0
            sirada.minimumTrackTintColor = SesBandi.vurgu
            yeni = sirada
        } else {
            let sistem = MPVolumeView(frame: .zero)
            sistem.setValue(false, forKey: "showsRouteButton")  // yönlendirme düğmesi yok (özellik iOS 13'te eskidi; KVC ile)
            sistem.tintColor = SesBandi.vurgu
            yeni = sistem
        }
        yeni.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            yeni.widthAnchor.constraint(equalToConstant: hap ? 150 : 170),
            yeni.heightAnchor.constraint(equalToConstant: 34),
        ])
        cubuk = yeni
        if let sira = yigin.arrangedSubviews.firstIndex(of: dugme) {
            dugme.isHidden = true
            yigin.insertArrangedSubview(yeni, at: sira)
        }
        alt.text = SesBandi.cubukIpucu
        UIAccessibility.post(notification: .layoutChanged, argument: yeni)
        cubukAcildi()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let gorunum = touch.view else { return true }
        if gorunum.isDescendant(of: dugme) { return false }
        if let cubuk = cubuk, gorunum.isDescendant(of: cubuk) { return false }
        return true
    }

    @objc private func dokunuldu() { kapat() }
}
