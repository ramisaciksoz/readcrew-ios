import AVFoundation
import os
import WebKit

/// Telefonun sesi iPhone'un kendi ses motoruyla (AVSpeechSynthesizer) — deneme (Ramis, 30 Ara 2026: "bi buton daha koy,
/// ikisini direkt karşılaştırayım; istemediğimizi kaldırırız").
/// Sayfa "Telefon" seçiliyken Web Speech'le okutur (speechSynthesis.speak). Açıkken kabuğun betiği bu çağrıları kabuğa
/// yollar; kabuk AVSpeechSynthesizer'la okur, olayları (start, boundary, pause, resume, end, error) sayfadaki aynı
/// SpeechSynthesisUtterance'a geri verir. Sayfada değişiklik gerekmez. Kapalıyken (varsayılan) her şey WebKit'in kendi
/// sesiyle, eskisi gibi.
/// Neden: WebKit'in Web Speech'i indirilen kaliteli sesleri listelemiyor (WebKit hata 290497); Ramis'e uygulamadaki ses
/// Ayarlar'daki örnekten kötü ve "çift" geldi. Kabuk o dildeki en kaliteli sesi seçer (Premium > Gelişmiş > basit; eşitse
/// istenen bölge, sonra iPhone'un o dil için seçili sesi).
/// Hız WebKit'teki gibi çevrilir (Web Speech 1 = AVSpeechUtteranceDefaultSpeechRate); karşılaştırma yalnız motoru ayırsın.
/// Seçim rehberdeki deneme anahtarından (SesRehberi), UserDefaults'ta kalır. Betik SesUyarisi'nin betiğinden önce kurulur:
/// ses kancası (uyarı, bekleme, öneri) bu okumada da çalışır.
final class YerelSes: NSObject, WKScriptMessageHandler, AVSpeechSynthesizerDelegate {
    static let ad = "readcrewYerelSes"
    private static let anahtar = "readcrewYerelSes"

    static var acik: Bool {
        get { UserDefaults.standard.bool(forKey: anahtar) }
        set { UserDefaults.standard.set(newValue, forKey: anahtar) }
    }

    weak var webView: WKWebView?
    weak var sahip: AnaGorunumDenetleyici?
    private let sentez = AVSpeechSynthesizer()
    private var numaralar: [ObjectIdentifier: (no: Int, soz: AVSpeechUtterance)] = [:]  // söz de tutulur: adres yeniden kullanılmasın
    private let gunluk = Logger(subsystem: Ayarlar.kimlik, category: "yerelSes")

    override init() {
        super.init()
        sentez.delegate = self
    }

    // MARK: - Betik

    static func betik(acik: Bool) -> String {
        """
        (function () {
          var kanal = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(ad);
          var ss = window.speechSynthesis, P = ss && Object.getPrototypeOf(ss);
          if (!kanal || !P || typeof P.speak !== 'function' || window.__readcrewYerelSesKurulu) return;
          Object.defineProperty(window, '__readcrewYerelSesKurulu', { value: true });
          var acik = \(acik ? "true" : "false");
          var asil = { speak: P.speak, cancel: P.cancel, pause: P.pause, resume: P.resume };
          var tanim = function (ad) { var d = Object.getOwnPropertyDescriptor(P, ad); return d && d.get; };
          var asilAl = { speaking: tanim('speaking'), paused: tanim('paused'), pending: tanim('pending') };
          // bekleyen: sırada ya da okunuyor; bitecek: susturuldu, kabuğun "interrupted" demesi bekleniyor.
          var sira = 0, bekleyen = {}, bitecek = {}, baslangic = {}, konusan = 0, duraklik = false;
          var yolla = function (o) { try { kanal.postMessage(JSON.stringify(o)); } catch (e) {} };
          var sayi = function () { return Object.keys(bekleyen).length; };
          var olay = function (no, u, tur, o) {
            var gecen = baslangic[no] ? (performance.now() - baslangic[no]) / 1000 : 0;
            var ek = { utterance: u, charIndex: o.charIndex || 0, charLength: o.charLength || 0, elapsedTime: gecen,
                       name: tur === 'boundary' ? 'word' : '', error: o.hata || 'synthesis-failed' };
            var ev = null;
            try {
              ev = tur === 'error'
                ? new SpeechSynthesisErrorEvent('error', { utterance: u, error: ek.error, charIndex: ek.charIndex, elapsedTime: gecen })
                : new SpeechSynthesisEvent(tur, { utterance: u, charIndex: ek.charIndex, charLength: ek.charLength,
                                                  elapsedTime: gecen, name: ek.name });
            } catch (h) {
              ev = new Event(tur);
              Object.keys(ek).forEach(function (k) { try { Object.defineProperty(ev, k, { value: ek[k] }); } catch (x) {} });
            }
            try { u.dispatchEvent(ev); } catch (h) {}
          };
          var bitir = function (no, tur, o) {
            var u = bekleyen[no] || bitecek[no];
            if (!u) return;
            delete bekleyen[no];
            delete bitecek[no];
            if (konusan === no) konusan = 0;
            if (!sayi()) duraklik = false;
            olay(no, u, tur, o || {});
            delete baslangic[no];
          };
          Object.defineProperty(window, '__readcrewYerelSesAc', { value: function (a) { acik = !!a; } });
          Object.defineProperty(window, '__readcrewYerelSesAcik', { get: function () { return acik; } });
          Object.defineProperty(window, '__readcrewYerelSesOlay', { value: function (o) {
            if (!o) return;
            if (o.tur === 'end' || o.tur === 'error') { bitir(o.no, o.tur, o); return; }
            var u = bekleyen[o.no];
            if (!u) return;  // susturulmuşun başlangıcı ve sınırları yok sayılır
            if (o.tur === 'start') { konusan = o.no; baslangic[o.no] = performance.now(); olay(o.no, u, 'start', o); }
            else if (o.tur === 'boundary') olay(o.no, u, 'boundary', o);
            else if (o.tur === 'pause') { duraklik = true; olay(o.no, u, 'pause', o); }
            else if (o.tur === 'resume') { duraklik = false; olay(o.no, u, 'resume', o); }
          } });
          var sayiyla = function (v, d) { v = Number(v); return isFinite(v) ? v : d; };
          P.speak = function (u) {
            if (!acik || !u) return asil.speak.apply(this, arguments);
            var no = ++sira;
            bekleyen[no] = u;
            yolla({ tur: 'konus', no: no, metin: String(u.text || ''), dil: String(u.lang || document.documentElement.lang || ''),
                    hiz: sayiyla(u.rate, 1), hacim: sayiyla(u.volume, 1), perde: sayiyla(u.pitch, 1) });
          };
          P.cancel = function () {
            try { asil.cancel.apply(this, arguments); } catch (e) {}
            var nolar = Object.keys(bekleyen).map(Number);
            if (!nolar.length) return;
            yolla({ tur: 'sustur' });
            duraklik = false;
            // Başlamamışlar hemen 'canceled'; okunanı kabuk 'interrupted' der (gelmezse 1,5 sn sonra burada).
            nolar.forEach(function (no) {
              if (no === konusan) {
                bitecek[no] = bekleyen[no];
                delete bekleyen[no];
                setTimeout(function () { bitir(no, 'error', { hata: 'interrupted' }); }, 1500);
              } else bitir(no, 'error', { hata: 'canceled' });
            });
            konusan = 0;
          };
          P.pause = function () {
            if (!sayi()) return asil.pause.apply(this, arguments);
            duraklik = true;
            yolla({ tur: 'duraklat' });
          };
          P.resume = function () {
            if (!sayi()) return asil.resume.apply(this, arguments);
            duraklik = false;
            yolla({ tur: 'surdur' });
          };
          var getir = function (ad, yerel) {
            if (!asilAl[ad]) return;
            try {
              Object.defineProperty(P, ad, { configurable: true, enumerable: true,
                get: function () { return sayi() ? yerel() : asilAl[ad].call(this); } });
            } catch (e) {}
          };
          getir('speaking', function () { return true; });
          getir('paused', function () { return duraklik; });
          getir('pending', function () { return Object.keys(bekleyen).some(function (k) { return Number(k) !== konusan; }); });
        })();
        """
    }

    /// Seçim değişince sayfaya söylenir; o an okunan susturulur (iki motor üst üste okumasın; sayfa dinlemeyi duraklatır).
    static func secimBetigi(acik: Bool) -> String {
        "try { window.speechSynthesis && window.speechSynthesis.cancel(); } catch (e) {} window.__readcrewYerelSesAc && window.__readcrewYerelSesAc(\(acik ? "true" : "false"));"
    }

    // MARK: - Sayfadan gelen

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let koken = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame, koken.protocol.lowercased() == "https", Ayarlar.bizimAd(koken.host),
              let metin = message.body as? String, let veri = metin.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: veri)) as? [String: Any],
              let tur = o["tur"] as? String else { return }
        switch tur {
        case "konus": konus(o)
        case "sustur": sentez.stopSpeaking(at: .immediate)
        case "duraklat": sentez.pauseSpeaking(at: .immediate)
        case "surdur": sentez.continueSpeaking()
        default: break
        }
    }

    private func konus(_ o: [String: Any]) {
        guard let no = (o["no"] as? NSNumber)?.intValue else { return }
        let metin = o["metin"] as? String ?? ""
        let dil = o["dil"] as? String ?? ""
        guard !metin.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            yolla(["no": no, "tur": "start"])
            yolla(["no": no, "tur": "end"])
            return
        }
        let soz = AVSpeechUtterance(string: metin)
        let ses = YerelSes.ses(dil: dil)
        if let ses = ses { soz.voice = ses }
        soz.rate = YerelSes.hiz((o["hiz"] as? NSNumber)?.floatValue ?? 1)
        soz.volume = max(0, min(1, (o["hacim"] as? NSNumber)?.floatValue ?? 1))
        soz.pitchMultiplier = YerelSes.perde((o["perde"] as? NSNumber)?.floatValue ?? 1)
        numaralar[ObjectIdentifier(soz)] = (no, soz)
        try? AVAudioSession.sharedInstance().setActive(true)
        sentez.speak(soz)
        let tanim = "\(dil) \(ses?.name ?? "-") kalite=\(ses?.quality.rawValue ?? 0)"
        sahip?.denemeModu?.kaydet(olay: "yerelSes", deger: tanim)
        gunluk.info("yerel ses: \(tanim, privacy: .public)")
    }

    // MARK: - Motorun olayları

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        olay(utterance, "start")
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange,
                           utterance: AVSpeechUtterance) {
        olay(utterance, "boundary", ["charIndex": characterRange.location, "charLength": characterRange.length])
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didPause utterance: AVSpeechUtterance) {
        olay(utterance, "pause")
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didContinue utterance: AVSpeechUtterance) {
        olay(utterance, "resume")
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        olay(utterance, "end", son: true)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        olay(utterance, "error", ["hata": "interrupted"], son: true)
    }

    private func olay(_ soz: AVSpeechUtterance, _ tur: String, _ ek: [String: Any] = [:], son: Bool = false) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let kimlik = ObjectIdentifier(soz)
            guard let no = self.numaralar[kimlik]?.no else { return }
            if son { self.numaralar[kimlik] = nil }
            var o = ek
            o["no"] = no
            o["tur"] = tur
            self.yolla(o)
        }
    }

    private func yolla(_ o: [String: Any]) {
        guard let veri = try? JSONSerialization.data(withJSONObject: o),
              let json = String(data: veri, encoding: .utf8) else { return }
        let calistir: () -> Void = { [weak self] in
            self?.webView?.evaluateJavaScript("window.__readcrewYerelSesOlay && window.__readcrewYerelSesOlay(\(json))",
                                              completionHandler: nil)
        }
        if Thread.isMainThread { calistir() } else { DispatchQueue.main.async(execute: calistir) }
    }

    // MARK: - Hız ve ses seçimi

    /// Web Speech hızı (0,1–10, varsayılan 1) → AVSpeechUtterance.rate: WebKit'in çevirdiği gibi.
    static func hiz(_ web: Float) -> Float {
        let r = web.isFinite ? max(0.1, min(10, web)) : 1
        let varsayilan = AVSpeechUtteranceDefaultSpeechRate, enCok = AVSpeechUtteranceMaximumSpeechRate
        let sonuc = r < 1 ? r * varsayilan : varsayilan + (r - 1) * (enCok - varsayilan)
        return max(AVSpeechUtteranceMinimumSpeechRate, min(enCok, sonuc))
    }

    /// Web Speech perdesi (0–2, varsayılan 1) → pitchMultiplier (0,5–2): WebKit'in çevirdiği gibi.
    static func perde(_ web: Float) -> Float {
        let p = web.isFinite ? max(0, min(2, web)) : 1
        return p < 1 ? 0.5 + p * 0.5 : p
    }

    /// Sayfa değişti (yeniden yüklendi ya da başka sayfa): okunan susar, eski numaralar unutulur.
    func sayfaDegisti() {
        numaralar.removeAll()
        if sentez.isSpeaking || sentez.isPaused { sentez.stopSpeaking(at: .immediate) }
    }

    struct Aday: Equatable {
        let kimlik: String
        let dil: String
        let kalite: Int   // 1 basit, 2 Gelişmiş, 3 Premium
        let ozel: Bool    // şaka sesi ya da kişisel ses: seçilmez
    }

    private static func duzgun(_ dil: String) -> String { dil.replacingOccurrences(of: "_", with: "-").lowercased() }
    private static func kok(_ dil: String) -> String { String(duzgun(dil).split(separator: "-").first ?? "") }

    /// Ses seçimi: kişi Ayarlar'da o dil için kaliteli (Gelişmiş ya da Premium) bir ses seçtiyse o; yoksa en kalitelisi,
    /// eşitse istenen bölge (en-US gibi), sonra iPhone'un o dil için seçili sesi (varsayilan).
    static func sec(_ adaylar: [Aday], istenen: String, varsayilan: String?) -> String? {
        let istenenTam = duzgun(istenen), istenenKok = kok(istenen)
        guard !istenenKok.isEmpty else { return nil }
        let uygun = adaylar.filter { !$0.ozel && kok($0.dil) == istenenKok }
        if let v = varsayilan, let secili = uygun.first(where: { $0.kimlik == v }), secili.kalite >= 2 { return v }
        func puan(_ a: Aday) -> Int {
            a.kalite * 100 + (duzgun(a.dil) == istenenTam ? 10 : 0) + (a.kimlik == varsayilan ? 1 : 0)
        }
        return uygun.max { puan($0) < puan($1) }?.kimlik
    }

    static func ses(dil: String) -> AVSpeechSynthesisVoice? {
        let adaylar = AVSpeechSynthesisVoice.speechVoices().map { v -> Aday in
            var ozel = false
            if #available(iOS 17.0, *) {
                ozel = v.voiceTraits.contains(.isNoveltyVoice) || v.voiceTraits.contains(.isPersonalVoice)
            }
            return Aday(kimlik: v.identifier, dil: v.language, kalite: v.quality.rawValue, ozel: ozel)
        }
        let varsayilan = dil.isEmpty ? nil : AVSpeechSynthesisVoice(language: dil)?.identifier
        if let kimlik = sec(adaylar, istenen: dil, varsayilan: varsayilan), let ses = AVSpeechSynthesisVoice(identifier: kimlik) {
            return ses
        }
        return dil.isEmpty ? nil : AVSpeechSynthesisVoice(language: dil)
    }

    /// Rehberdeki deneme anahtarının altında: iPhone motorunun bu dilde okuyacağı ses ("Ava · Premium · en-US").
    static func sesTanimi(dil: String) -> String? {
        guard let ses = ses(dil: dil) else { return nil }
        let kalite: String
        switch ses.quality {
        case .premium: kalite = "Premium"
        case .enhanced: kalite = Metin.sec(tr: "Gelişmiş", en: "Enhanced", de: "Erweitert")
        default: kalite = Metin.sec(tr: "basit", en: "basic", de: "einfach")
        }
        return "\(ses.name) · \(kalite) · \(ses.language)"
    }
}
