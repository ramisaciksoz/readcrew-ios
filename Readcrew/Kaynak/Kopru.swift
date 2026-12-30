import UIKit
import WebKit

/// Köprünün bir yönteminin sonucu. Sayfaya hep çözülen (reddedilmeyen) bir nesne gider:
/// başarıda alanlar, hatada `{ hata: "iptal" | "yok" | "basarisiz", ayrinti? }` (Android'le ortak kural).
enum KopruSonucu: Equatable {
    case tamam([String: String])
    case hata(String, String? = nil)

    var sozluk: [String: String] {
        switch self {
        case let .tamam(alanlar):
            return alanlar
        case let .hata(kod, ayrinti):
            var s = ["hata": kod]
            if let ayrinti = ayrinti, !ayrinti.isEmpty { s["ayrinti"] = ayrinti }
            return s
        }
    }
}

/// window.ReadcrewUygulama: sayfanın betiklerinden önce tanımlanır (yalnız ana çerçevede, yalnız bizim adlarımızda).
final class Kopru: NSObject, WKScriptMessageHandlerWithReply {
    static let ad = "readcrew"
    static let disariSemalari: Set<String> = ["http", "https", "mailto", "tel", "sms"]
    weak var sahip: AnaGorunumDenetleyici?
    var denemeModu = false
    private let appleGiris = AppleGiris()
    private let googleGiris = GoogleGiris()

    /// `bildirim`: Firebase'in ayar dosyası uygulamada varsa (Bildirimler.hazir) köprüde bildirim nesnesi olur;
    /// site yalnız o zaman "Kilit ekranında da bildir" düğmesini gösterir.
    static func betik(simgeler: [String: String], denemeModu: Bool, bildirim: Bool = Bildirimler.hazir) -> String {
        let dene = denemeModu ? "K._dene = function (x) { return gonder('_dene', { x: x }); };" : ""
        let bildirimNesnesi = bildirim ? """
        ,
            bildirim: Object.freeze({
              durum: function () { return gonder('bildirimDurum'); },
              iste: function () { return gonder('bildirimIste'); },
              kapat: function () { return gonder('bildirimKapat'); },
              ayarlar: function () { return gonder('bildirimAyarlar'); }
            })
        """ : ""
        return """
        (function () {
          if (window.ReadcrewUygulama) return;
          var kanal = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(ad);
          if (!kanal) return;
          var gonder = function (yontem, veri) {
            var m = { yontem: yontem };
            if (veri) for (var k in veri) m[k] = veri[k];
            return kanal.postMessage(m);
          };
          // Kilit ekranı kartı (Medya.swift). Kabuktan sayfaya düğme: readcrew-medya olayı. WebKit çalan <audio> için
          // kendi kartını da kurduğundan aynı bilgi navigator.mediaSession'a da yazılır; aynı düğme iki yoldan (kabuk ve
          // WebKit) gelirse sayfaya bir kez gider.
          var sonKomut = { komut: '', zaman: 0 };
          var medyaKomutu = function (komut) {
            var simdi = Date.now();
            if (komut === sonKomut.komut && simdi - sonKomut.zaman < 400) return false;
            sonKomut = { komut: komut, zaman: simdi };
            window.dispatchEvent(new CustomEvent('readcrew-medya', { detail: { komut: komut } }));
            return true;
          };
          Object.defineProperty(window, '__readcrewMedyaKomutu', { value: medyaKomutu });
          var aynala = function (o) {
            var ms = navigator.mediaSession;
            if (!ms) return;
            var eylemler = [['play', 'oynat'], ['pause', 'duraklat'], ['previoustrack', 'onceki'], ['nexttrack', 'sonraki']];
            try {
              if (o.durum === 'kapandi') {
                ms.metadata = null;
                ms.playbackState = 'none';
                eylemler.forEach(function (e) { try { ms.setActionHandler(e[0], null); } catch (h) {} });
                return;
              }
              if (window.MediaMetadata) {
                ms.metadata = new MediaMetadata({ title: String(o.kitap || 'Readcrew'), artist: String(o.bolum || ''),
                  artwork: o.kapak ? [{ src: String(o.kapak), sizes: '512x512' }] : [] });
              }
              ms.playbackState = o.durum === 'caliyor' ? 'playing' : 'paused';
              eylemler.forEach(function (e) { try { ms.setActionHandler(e[0], function () { medyaKomutu(e[1]); }); } catch (h) {} });
              ['seekbackward', 'seekforward', 'seekto'].forEach(function (a) { try { ms.setActionHandler(a, null); } catch (h) {} });
            } catch (h) {}
          };
          var K = {
            platform: 'ios',
            surum: \(json(Ayarlar.surum)),
            simgeler: Object.freeze(\(json(simgeler))),
            googleGiris: function (girdi) {
              var istemci = girdi && typeof girdi === 'object' && girdi.istemci != null ? String(girdi.istemci) : '';
              return gonder('googleGiris', { istemci: istemci });
            },
            appleGiris: function () { return gonder('appleGiris'); },
            disAc: function (adres) { return gonder('disAc', { adres: String(adres == null ? '' : adres) }); },
            medya: function (girdi) {
              var metin = typeof girdi === 'string' ? girdi : JSON.stringify(girdi == null ? {} : girdi);
              try { aynala(JSON.parse(metin) || {}); } catch (h) {}
              return gonder('medya', { json: metin });
            },
            // Ses'te Telefon seçiliyken "Ses ayarlarını aç" (TelefonSesi.swift): iPhone'un ses ayarının yolu.
            sesAyarlari: function () { return gonder('sesAyarlari'); },
            // Okuyan ses (YerelSes): {ad, kalite: basit | gelistirilmis | yuksek, dil} ya da null. Değişince
            // window'da readcrew-telefon-sesi olayı. sesOner: ses basitse alttan sayfa (SesOneriSayfasi); açıldıysa true.
            telefonSesi: function (dil) { return gonder('telefonSesi', { dil: String(dil == null ? '' : dil) }); },
            sesOner: function (dil) { return gonder('sesOner', { dil: String(dil == null ? '' : dil) }); },
            // Edge sesi telefondan (EdgeSes.swift): cevap readcrew-edge olayıyla gelir, {no, ses, sinirlar} ya da {no, hata}.
            edgeSes: function (girdi) {
              var metin = typeof girdi === 'string' ? girdi : JSON.stringify(girdi == null ? {} : girdi);
              return gonder('edgeSes', { json: metin });
            },
            bildirimJetonu: function () { return gonder('bildirimJetonu'); }\(bildirimNesnesi)
          };
          \(dene)
          Object.freeze(K);
          Object.defineProperty(window, 'ReadcrewUygulama', { value: K, writable: false, configurable: false, enumerable: true });
        })();
        """
    }

    static func json(_ deger: Any) -> String {
        guard let veri = try? JSONSerialization.data(withJSONObject: deger, options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes]),
              let metin = String(data: veri, encoding: .utf8) else { return "null" }
        return metin
    }

    /// disAc'ın kabul ettiği adresler: http(s) (alan adıyla), mailto, tel, sms.
    static func disAdres(_ metin: String) -> URL? {
        guard let url = URL(string: metin.trimmingCharacters(in: .whitespacesAndNewlines)),
              let sema = url.scheme?.lowercased(), disariSemalari.contains(sema) else { return nil }
        if sema == "http" || sema == "https", (url.host ?? "").isEmpty { return nil }
        return url
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        let koken = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame, koken.protocol.lowercased() == "https", Ayarlar.bizimAd(koken.host) else {
            replyHandler(KopruSonucu.hata("basarisiz", "izin-yok").sozluk, nil)
            return
        }
        guard let govde = message.body as? [String: Any], let yontem = govde["yontem"] as? String else {
            replyHandler(KopruSonucu.hata("basarisiz", "gecersiz-ileti").sozluk, nil)
            return
        }
        let cevap: (KopruSonucu) -> Void = { sonuc in replyHandler(sonuc.sozluk, nil) }
        switch yontem {
        case "googleGiris":
            google(istemci: govde["istemci"] as? String ?? "", cevap)
        case "appleGiris":
            apple(cevap)
        case "disAc":
            disAc(govde["adres"] as? String ?? "", cevap)
        case "bildirimJetonu":
            cevap(.hata("yok", "bildirim-henuz-yok"))  // eski ad; site artık window.ReadcrewUygulama.bildirim'i kullanır
        case "bildirimDurum", "bildirimIste", "bildirimKapat", "bildirimAyarlar":
            bildirim(yontem, replyHandler)
        case "medya":
            replyHandler(Medya.paylasilan.guncelle(govde["json"] as? String), nil)  // kilit ekranı kartı: true ya da false
        case "sesAyarlari":
            sahip?.telefonSesiAyarlari()
            replyHandler(true, nil)
        case "edgeSes":
            edgeSes(govde["json"] as? String)
            replyHandler(true, nil)
        case "telefonSesi":
            YerelSes.sesBilgisi(dil: govde["dil"] as? String ?? "") { bilgi in
                if let bilgi = bilgi { replyHandler(bilgi, nil) } else { replyHandler(NSNull(), nil) }
            }
        case "sesOner":
            guard let sahip = sahip else { return replyHandler(false, nil) }
            sahip.sesOner(dil: govde["dil"] as? String ?? "") { acildi in replyHandler(acildi, nil) }
        case "_dene" where denemeModu:
            replyHandler(["tamam": true, "x": govde["x"] ?? NSNull(), "surum": Ayarlar.surum], nil)
        default:
            cevap(.hata("basarisiz", "bilinmeyen-yontem"))
        }
    }

    /// Edge sesi: hemen true döner, sonuç sayfaya readcrew-edge olayıyla gider (sayfa 8 sn bekler).
    private func edgeSes(_ json: String?) {
        let no = EdgeSes.numara(json)
        guard let istek = EdgeSes.coz(json) else { return edgeSonucu(["no": no, "hata": "gecersiz"]) }
        EdgeSes.paylasilan.uret(istek) { [weak self] sonuc in
            let cevap = EdgeSes.cevap(no: istek.no, sonuc)
            self?.sahip?.denemeModu?.kaydet(olay: "edgeSes", deger: cevap["hata"] as? String
                                            ?? "\((cevap["ses"] as? String)?.count ?? 0) \((cevap["sinirlar"] as? [Any])?.count ?? 0)")
            self?.edgeSonucu(cevap)
        }
    }

    private func edgeSonucu(_ ayrinti: [String: Any]) {
        sahip?.webView?.callAsyncJavaScript(
            "window.dispatchEvent(new CustomEvent('readcrew-edge', { detail: d })); return true;",
            arguments: ["d": ayrinti], in: nil, in: .page, completionHandler: nil)
    }

    /// Bildirim yöntemleri Android'deki gibi düz değer döner: durum/iste nesne, kapat/ayarlar true ya da false.
    private func bildirim(_ yontem: String, _ replyHandler: @escaping (Any?, String?) -> Void) {
        let bildirimler = Bildirimler.paylasilan
        guard Bildirimler.hazir else {
            if yontem == "bildirimDurum" || yontem == "bildirimIste" {
                let yok: [String: Any] = ["izin": "sorulmadi", "acik": false, "hata": "yapılandırma yok"]
                replyHandler(yok, nil)
            } else {
                replyHandler(false, nil)
            }
            return
        }
        switch yontem {
        case "bildirimDurum":
            bildirimler.durum { replyHandler($0, nil) }
        case "bildirimIste":
            bildirimler.iste { replyHandler($0, nil) }
        case "bildirimKapat":
            bildirimler.kapat { replyHandler($0, nil) }
        default:
            if denemeModu {
                sahip?.denemeModu?.kaydet(olay: "bildirimAyarlari", deger: "acildi")
                replyHandler(true, nil)
            } else {
                bildirimler.ayarlar { replyHandler($0, nil) }
            }
        }
    }

    private func apple(_ cevap: @escaping (KopruSonucu) -> Void) {
        guard let sahip = sahip else {
            cevap(.hata("basarisiz", "gorunum-yok"))
            return
        }
        appleGiris.baslat(pencere: sahip.view.window, bitti: cevap)
    }

    private func google(istemci: String, _ cevap: @escaping (KopruSonucu) -> Void) {
        guard let sahip = sahip else {
            cevap(.hata("basarisiz", "gorunum-yok"))
            return
        }
        googleGiris.baslat(sunucuIstemcisi: istemci, sunan: sahip.enUstteki(), bitti: cevap)
    }

    private func disAc(_ metin: String, _ cevap: @escaping (KopruSonucu) -> Void) {
        guard let url = Kopru.disAdres(metin) else {
            cevap(.hata("basarisiz", "gecersiz-adres"))
            return
        }
        guard let sahip = sahip else {
            cevap(.hata("basarisiz", "gorunum-yok"))
            return
        }
        sahip.disaridaAc(url) { tamam in cevap(tamam ? .tamam(["tamam": "1"]) : .hata("basarisiz", "acilamadi")) }
    }
}
