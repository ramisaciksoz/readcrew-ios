import AVFoundation
import os
import UIKit
import WebKit

/// Telefonun sesi iPhone'un kendi ses motoruyla (AVSpeechSynthesizer). 30 Ara 2026: Ramis ikisini karşılaştırdı (WebKit'in
/// sesi ile bu motor aynı geldi) ve bunu seçti: okuyan sesi biz seçer ve gösteririz (TelefonSesi köprüsü: telefonSesi,
/// sesOner). Deneme anahtarı kalktı; Telefon seçeneği hep bu motorla okur.
/// Sayfa "Telefon" seçiliyken Web Speech'le okutur (speechSynthesis.speak). Açıkken kabuğun betiği bu çağrıları kabuğa
/// yollar; kabuk AVSpeechSynthesizer'la okur, olayları (start, boundary, pause, resume, end, error) sayfadaki aynı
/// SpeechSynthesisUtterance'a geri verir. Sayfada değişiklik gerekmez. Kapalıyken (varsayılan) her şey WebKit'in kendi
/// sesiyle, eskisi gibi.
/// Neden: WebKit'in Web Speech'i indirilen kaliteli sesleri listelemiyor (WebKit hata 290497); Ramis'e uygulamadaki ses
/// Ayarlar'daki örnekten kötü ve "çift" geldi. Kabuk o dildeki en kaliteli sesi seçer (Premium > Gelişmiş > basit; eşitse
/// istenen bölge, sonra iPhone'un o dil için seçili sesi).
/// Hız WebKit'teki gibi çevrilir (Web Speech 1 = AVSpeechUtteranceDefaultSpeechRate); karşılaştırma yalnız motoru ayırsın.
/// Betik SesUyarisi'nin betiğinden önce kurulur: ses kancası (uyarı, bekleme, öneri) bu okumada da çalışır.
/// Ses listesi (speechVoices, AVSpeechSynthesisVoice(language:)) yalnız sesKuyrugu'nda sorulur: ana iş parçacığını uzun
/// süre bekletebiliyor (bulutta simülatörde "yerel" denemesi bu yüzden takıldı; WebKit 304944'teki gibi).
final class YerelSes: NSObject, WKScriptMessageHandler, AVSpeechSynthesizerDelegate {
    static let ad = "readcrewYerelSes"
    /// Ayarlar'dan dönünce ya da sesler değişince (önbellek boşaldıktan sonra): rehber ve sayfa okuyan sesi yeniden sorar.
    static let seslerDegisti = Notification.Name("readcrewSeslerDegisti")

    /// Okuyan sesin kalitesi (iOS: default, enhanced, premium; Türkçe Ayarlar'da basit, Geliştirilmiş, Yüksek Kaliteli).
    enum Kalite: String { case basit, gelistirilmis, yuksek }

    static func kalite(_ q: AVSpeechSynthesisVoiceQuality) -> Kalite {
        switch q {
        case .premium: return .yuksek
        case .enhanced: return .gelistirilmis
        default: return .basit
        }
    }

    static func kaliteAdi(_ k: Kalite) -> String {
        switch k {
        case .yuksek: return Metin.sec(tr: "Yüksek Kaliteli", en: "Premium", de: "Premium")
        case .gelistirilmis: return Metin.sec(tr: "Geliştirilmiş", en: "Enhanced", de: "Erweitert")
        case .basit: return Metin.sec(tr: "Basit", en: "Basic", de: "Einfach")
        }
    }

    /// Ses sorguları için sıralı arka kuyruk (cümleler sırasını korur). TelefonSesi.kaliteliSesVar da burada sorulur.
    static let sesKuyrugu = DispatchQueue(label: "app.readcrew.yerelSes", qos: .userInitiated)
    private static var onbellek: [String: String] = [:]  // yalnız sesKuyrugu'nda: dil → ses kimliği ("" = yok)

    weak var webView: WKWebView?
    weak var sahip: AnaGorunumDenetleyici?
    private let sentez = AVSpeechSynthesizer()
    private var numaralar: [ObjectIdentifier: (no: Int, soz: AVSpeechUtterance)] = [:]  // söz de tutulur: adres yeniden kullanılmasın
    private var nesil = 0  // sustur ve sayfa değişimi artırır: hazırlanırken susturulan cümle okunmaz
    private var duraklatIstendi = false  // söz başlamadan duraklat geldiyse başlar başlamaz durur
    private let gunluk = Logger(subsystem: Ayarlar.kimlik, category: "yerelSes")

    override init() {
        super.init()
        sentez.delegate = self
        // Ayarlar'da ses indirilip dönülünce yeni ses seçilsin.
        NotificationCenter.default.addObserver(self, selector: #selector(sesleriUnut),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
        if #available(iOS 17.0, *) {
            NotificationCenter.default.addObserver(self, selector: #selector(sesleriUnut),
                                                   name: AVSpeechSynthesizer.availableVoicesDidChangeNotification, object: nil)
        }
    }

    /// Önbellek boşalır; sonra rehbere (bildirim) ve sayfaya (readcrew-telefon-sesi olayı) "yeniden sor" denir.
    @objc private func sesleriUnut() {
        YerelSes.sesKuyrugu.async {
            YerelSes.onbellek.removeAll()
            DispatchQueue.main.async { [weak self] in
                NotificationCenter.default.post(name: YerelSes.seslerDegisti, object: nil)
                self?.webView?.evaluateJavaScript("window.dispatchEvent(new CustomEvent('readcrew-telefon-sesi'))",
                                                  completionHandler: nil)
            }
        }
    }

    /// İlk cümle beklemesin: ses listesi önceden yüklenir.
    static func isit() {
        sesKuyrugu.async { _ = AVSpeechSynthesisVoice.speechVoices() }
    }

    // MARK: - Betik

    static func betik(acik: Bool = true) -> String {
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
            if (o.tur === 'end' || o.tur === 'error') {
              // Susturulan söz: iOS durdurunca "bitti" de diyebiliyor (simülatörde görüldü); sayfaya 'interrupted' gider.
              if (bitecek[o.no]) bitir(o.no, 'error', { hata: 'interrupted' });
              else bitir(o.no, o.tur, o);
              return;
            }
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

    // MARK: - Sayfadan gelen

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let koken = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame, koken.protocol.lowercased() == "https", Ayarlar.bizimAd(koken.host),
              let metin = message.body as? String, let veri = metin.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: veri)) as? [String: Any],
              let tur = o["tur"] as? String else { return }
        switch tur {
        case "konus": konus(o)
        case "sustur":
            nesil += 1
            duraklatIstendi = false
            sentez.stopSpeaking(at: .immediate)
        case "duraklat":
            duraklatIstendi = true
            if sentez.isSpeaking { sentez.pauseSpeaking(at: .immediate) }
        case "surdur":
            duraklatIstendi = false
            sentez.continueSpeaking()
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
        let hiz = YerelSes.hiz((o["hiz"] as? NSNumber)?.floatValue ?? 1)
        let hacim = max(0, min(1, (o["hacim"] as? NSNumber)?.floatValue ?? 1))
        let perde = YerelSes.perde((o["perde"] as? NSNumber)?.floatValue ?? 1)
        let simdikiNesil = nesil
        YerelSes.sesKuyrugu.async { [weak self] in
            let ses = YerelSes.secilenSes(dil: dil)
            DispatchQueue.main.async {
                guard let self = self, simdikiNesil == self.nesil else { return }   // bu arada susturuldu
                let soz = AVSpeechUtterance(string: metin)
                if let ses = ses { soz.voice = ses }
                soz.rate = hiz
                soz.volume = hacim
                soz.pitchMultiplier = perde
                self.numaralar[ObjectIdentifier(soz)] = (no, soz)
                SesOturumu.calmaBasladi(.konusma)   // uygulamanın oturumunda, karışmayan
                self.sentez.speak(soz)
                let tanim = "\(dil) \(ses?.name ?? "-") kalite=\(ses?.quality.rawValue ?? 0)"
                self.sahip?.denemeModu?.kaydet(olay: "yerelSes", deger: tanim)
                self.gunluk.info("yerel ses: \(tanim, privacy: .public)")
            }
        }
    }

    // MARK: - Motorun olayları

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        olay(utterance, "start")
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.duraklatIstendi else { return }
            self.sentez.pauseSpeaking(at: .immediate)
        }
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
        nesil += 1
        duraklatIstendi = false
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

    /// Ses seçimi. Sayfa bölge verdiyse (en-GB gibi) ve o bölgenin sesi varsa yalnız o bölgenin sesleri arasından seçilir:
    /// aksan korunur (WebKit de lang'ın bölgesine uyar; sayfa en iyi sesi isterse onun bölgesini verir). O bölgenin sesi
    /// yoksa ya da yalnız dil verildiyse ("en") dilin bütün sesleri. Aralarından: kişi Ayarlar'da kaliteli (Gelişmiş ya da
    /// Premium) bir ses seçtiyse o; yoksa en kalitelisi, eşitse dilin olağan bölgesi (en → en-US; Karen gibi en-AU sesi
    /// alfabede önde diye seçilmesin), sonra iPhone'un seçili sesi (varsayilan). Şaka sesleri hiç.
    static func sec(_ adaylar: [Aday], istenen: String, varsayilan: String?) -> String? {
        let istenenTam = duzgun(istenen), istenenKok = kok(istenen)
        guard !istenenKok.isEmpty else { return nil }
        let dilde = adaylar.filter { !$0.ozel && kok($0.dil) == istenenKok }
        let bolgede = dilde.filter { duzgun($0.dil) == istenenTam }
        let uygun = bolgede.isEmpty ? dilde : bolgede
        if let v = varsayilan, let secili = uygun.first(where: { $0.kimlik == v }), secili.kalite >= 2 { return v }
        let olagan = Locale.Language(identifier: istenenKok).maximalIdentifier.split(separator: "-").last
            .map { "\(istenenKok)-\($0)".lowercased() }
        func puan(_ a: Aday) -> Int { a.kalite * 10 + (duzgun(a.dil) == olagan ? 2 : 0) + (a.kimlik == varsayilan ? 1 : 0) }
        return uygun.max { puan($0) < puan($1) }?.kimlik
    }

    /// Yalnız sesKuyrugu'nda: dil başına bir kez seçilir (uygulama öne gelince ya da sesler değişince yeniden).
    private static func secilenSes(dil: String) -> AVSpeechSynthesisVoice? {
        if let kimlik = onbellek[dil] { return kimlik.isEmpty ? nil : AVSpeechSynthesisVoice(identifier: kimlik) }
        let bulunan = ses(dil: dil)
        onbellek[dil] = bulunan?.identifier ?? ""
        return bulunan
    }

    /// Yalnız sesKuyrugu'nda çağrılır (ana iş parçacığını bekletebilir).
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

    /// Okuyan ses (TelefonSesi köprüsü ve rehber): {ad, kalite: basit | gelistirilmis | yuksek, dil} ya da o dilde ses
    /// yoksa nil. Arka kuyrukta bulunur, sonuç ana iş parçacığında verilir.
    static func sesBilgisi(dil: String, bitti: @escaping ([String: String]?) -> Void) {
        sesKuyrugu.async {
            var bilgi: [String: String]?
            if let ses = secilenSes(dil: dil) {
                bilgi = ["ad": ses.name, "kalite": kalite(ses.quality).rawValue, "dil": ses.language]
            }
            DispatchQueue.main.async { bitti(bilgi) }
        }
    }
}
