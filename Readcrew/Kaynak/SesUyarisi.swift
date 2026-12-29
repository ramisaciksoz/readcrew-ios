import AVFoundation
import os
import UIKit
import WebKit

/// Ses kapalıyken uyarı ve ses tamamen kısılınca bekleme (Android'le aynı davranış; sitede değişiklik yok).
/// - Sayfa sesli bir şey çalmaya başlarsa (dinleme, konuşma, kelime sesi, önizleme, sesli mesaj, cihazın okuması)
///   kabuğun betiği haber verir ("caliyor", 1,5 sn'de en çok bir).
/// - Ses düzeyi izlenir (AVAudioSession.outputVolume). Tamamen kapanınca (0) sayfaya "kapandi" denir: betik çalan
///   sesleri olduğu yerde bekletir (hız 0; pause değil, sayfanın onpause'u işi bitirmesin), cihazın okumasını
///   duraklatır. Açılınca "acildi": kaldığı yerden sürer. Her haberde o anki durum yeniden söylenir: bir olay kaçarsa
///   ses takılı kalmaz. Sayfaya window'da iptal edilebilir "readcrew-ses" olayı gider (preventDefault: dokunulmaz).
/// - Bant: bekletince "Ses kapalı · Ses açılınca devam eder" (ses açılana kadar); sayfa beklemeyi istemezse
///   "Ses kapalı · Dinlemek için … sesi aç" (8 sn); ses açılıp hâlâ çok kısıksa (≤ 0,1) "Ses çok kısık" (8 sn).
///   Her basışta yeniden çıkar; açıksa süresi baştan başlar. Sessiz düğmesi sorun değil: oturum .playback.
final class SesUyarisi: NSObject, WKScriptMessageHandler {
    enum Bant: Equatable { case bekliyor, uyari, cokKisik }

    /// Bandın yeri: ust (durum çubuğunun altı), ustAlti (sitenin üst çubuklarının altı), alt (oynatıcının üstü).
    enum Yer: String { case ust, ustAlti, alt }

    static let ad = "readcrewSes"
    static let gorunmeSuresi: TimeInterval = 8
    static let kisikSiniri: Float = 0.1

    weak var sahip: AnaGorunumDenetleyici?
    var yer: Yer = .ust
    private var bant: SesBandi?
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
  var sonCalma = 0;
  var caliyor = function () { var t = Date.now(); if (t - sonCalma < 1500) return; sonCalma = t; yolla('caliyor'); };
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
      if (s) { ekle(m); caliyor(); }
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
      if (s) caliyor();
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
                    Metin.sec(tr: "Dinlemek için yandaki ses tuşuyla sesi aç.", en: "Use the volume buttons to turn it up and listen.",
                              de: "Stell mit den Lautstärketasten lauter, um zu hören."))
        case .cokKisik:
            return (Metin.sec(tr: "Ses çok kısık", en: "Volume is very low", de: "Sehr leise"),
                    Metin.sec(tr: "Duymak için sesi aç", en: "Turn it up to hear", de: "Stell lauter, um es zu hören"))
        }
    }

    // MARK: - Sayfadan gelen haberler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let koken = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame, koken.protocol.lowercased() == "https", Ayarlar.bizimAd(koken.host),
              let haber = message.body as? String else { return }
        switch haber {
        case "caliyor":
            // Çalma başlıyor: ses oturumu etkin olsun ki düzey haberleri gelsin; sonra o anki durum sayfaya.
            DispatchQueue.global(qos: .userInitiated).async {
                try? AVAudioSession.sharedInstance().setActive(true)
                let seviye = AVAudioSession.sharedInstance().outputVolume
                DispatchQueue.main.async { self.seviyeDegisti(seviye) }
            }
        case "tutuldu":
            tutuluyor = true
            yoklamayiBaslat()
            goster(.bekliyor)
        case "birakildi":
            tutuluyor = false
            yoklamayiDurdur()
            if bantTuru == .bekliyor { gizle() }
        case "uyar":
            goster(.uyari)
        default:
            break
        }
    }

    /// Yalnız deneme kipinde: bandın ekran görüntüsü için (AnaGorunumDenetleyici.denemeSesBandi).
    func denemeGoster(_ tur: Bant, yer: Yer? = nil) {
        if let yer = yer { self.yer = yer }
        goster(tur)
    }

    /// Bandın dikey yeri (güvenli alana göre; sitenin üst çubukları iPhone'da ~87 nk, iPad'de ~78 nk; alttaki
    /// "Türkçesi" düğmesi ve oynatıcı güvenli alanın altından ~120–135 nk yukarıda).
    static func dikeyKisit(_ yer: Yer, bant: UIView, kok: UIView) -> NSLayoutConstraint {
        switch yer {
        case .ust: return bant.topAnchor.constraint(equalTo: kok.safeAreaLayoutGuide.topAnchor, constant: 10)
        case .ustAlti: return bant.topAnchor.constraint(equalTo: kok.safeAreaLayoutGuide.topAnchor, constant: 96)
        case .alt: return bant.bottomAnchor.constraint(equalTo: kok.safeAreaLayoutGuide.bottomAnchor, constant: -150)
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
        kapali = simdiKapali
        sayfayaSoyle(kapali: simdiKapali)  // her haberde o anki durum
        guard !simdiKapali else { return }
        if bantTuru == .bekliyor || bantTuru == .uyari { gizle() }
        if acildi, bekliyordu, SesUyarisi.cokKisikMi(seviye) { goster(.cokKisik) }
        if !tutuluyor { yoklamayiDurdur() }
    }

    private func sayfayaSoyle(kapali: Bool) {
        guard let web = sahip?.webView, Ayarlar.bizimMi(web.url) else { return }
        web.evaluateJavaScript(SesUyarisi.durumBetigi(kapali: kapali), completionHandler: nil)
    }

    /// Beklerken düzey haberi kaçmasın diye saniyede bir bakılır (ses oturumu o sırada etkin olmayabilir).
    private func yoklamayiBaslat() {
        guard yoklama == nil else { return }
        DispatchQueue.global(qos: .userInitiated).async { try? AVAudioSession.sharedInstance().setActive(true) }
        yoklama = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.seviyeDegisti(AVAudioSession.sharedInstance().outputVolume)
        }
    }

    private func yoklamayiDurdur() {
        yoklama?.invalidate()
        yoklama = nil
    }

    // MARK: - Bant

    private func goster(_ tur: Bant) {
        let yazi = SesUyarisi.metin(tur)
        if let deneme = sahip?.denemeModu {
            deneme.kaydet(olay: "sesBandi", deger: "\(tur)")
        }
        if let bant = bant {
            bant.guncelle(baslik: yazi.baslik, aciklama: yazi.aciklama)
        } else if let kok = sahip?.view {
            let yeni = SesBandi(baslik: yazi.baslik, aciklama: yazi.aciklama) { [weak self] in self?.gizle() }
            yeni.translatesAutoresizingMaskIntoConstraints = false
            kok.addSubview(yeni)
            NSLayoutConstraint.activate([
                SesUyarisi.dikeyKisit(yer, bant: yeni, kok: kok),
                yeni.centerXAnchor.constraint(equalTo: kok.centerXAnchor),
                yeni.leadingAnchor.constraint(greaterThanOrEqualTo: kok.leadingAnchor, constant: 16),
                yeni.trailingAnchor.constraint(lessThanOrEqualTo: kok.trailingAnchor, constant: -16),
                yeni.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
            ])
            bant = yeni
            yeni.alpha = 0
            yeni.transform = CGAffineTransform(translationX: 0, y: yer == .alt ? 24 : -24)
            UIView.animate(withDuration: 0.25) {
                yeni.alpha = 1
                yeni.transform = .identity
            }
        }
        if bantTuru != tur || bant == nil {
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

    private func gizle() {
        bantSayaci?.cancel()
        bantSayaci = nil
        bantTuru = nil
        guard let bant = bant else { return }
        self.bant = nil
        let kayma: CGFloat = yer == .alt ? 24 : -24
        UIView.animate(withDuration: 0.25, animations: {
            bant.alpha = 0
            bant.transform = CGAffineTransform(translationX: 0, y: kayma)
        }, completion: { _ in bant.removeFromSuperview() })
    }
}

/// Üstte çıkan kısa bant (sistemin bulanık zemini, ses kapalı simgesi, iki satır yazı); dokununca kapanır.
final class SesBandi: UIView {
    private let kapat: () -> Void
    private let ust = UILabel()
    private let alt = UILabel()

    init(baslik: String, aciklama: String, kapat: @escaping () -> Void) {
        self.kapat = kapat
        super.init(frame: .zero)
        accessibilityIdentifier = "sesBandi"
        isAccessibilityElement = true
        layer.cornerRadius = 18
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 4)

        let zemin = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        zemin.layer.cornerRadius = 18
        zemin.clipsToBounds = true
        zemin.translatesAutoresizingMaskIntoConstraints = false
        addSubview(zemin)

        let simge = UIImageView(image: UIImage(systemName: "speaker.slash.fill"))
        // Karanlıkta koyu mavi seçilmiyor: açık mavi.
        simge.tintColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.45, green: 0.68, blue: 1, alpha: 1) : Ayarlar.mavi }
        simge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        simge.setContentHuggingPriority(.required, for: .horizontal)

        ust.font = UIFont.preferredFont(forTextStyle: .headline)
        ust.adjustsFontForContentSizeCategory = true
        ust.textColor = .label
        ust.numberOfLines = 0
        alt.font = UIFont.preferredFont(forTextStyle: .subheadline)
        alt.adjustsFontForContentSizeCategory = true
        alt.textColor = .secondaryLabel
        alt.numberOfLines = 0
        guncelle(baslik: baslik, aciklama: aciklama)

        let yazilar = UIStackView(arrangedSubviews: [ust, alt])
        yazilar.axis = .vertical
        yazilar.spacing = 2
        let yigin = UIStackView(arrangedSubviews: [simge, yazilar])
        yigin.axis = .horizontal
        yigin.alignment = .center
        yigin.spacing = 12
        yigin.translatesAutoresizingMaskIntoConstraints = false
        zemin.contentView.addSubview(yigin)

        NSLayoutConstraint.activate([
            zemin.topAnchor.constraint(equalTo: topAnchor),
            zemin.bottomAnchor.constraint(equalTo: bottomAnchor),
            zemin.leadingAnchor.constraint(equalTo: leadingAnchor),
            zemin.trailingAnchor.constraint(equalTo: trailingAnchor),
            yigin.topAnchor.constraint(equalTo: zemin.contentView.topAnchor, constant: 12),
            yigin.bottomAnchor.constraint(equalTo: zemin.contentView.bottomAnchor, constant: -12),
            yigin.leadingAnchor.constraint(equalTo: zemin.contentView.leadingAnchor, constant: 16),
            yigin.trailingAnchor.constraint(equalTo: zemin.contentView.trailingAnchor, constant: -18),
        ])
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dokunuldu)))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) kullanılmaz") }

    func guncelle(baslik: String, aciklama: String) {
        ust.text = baslik
        alt.text = aciklama
        accessibilityLabel = "\(baslik). \(aciklama)"
    }

    @objc private func dokunuldu() { kapat() }
}
