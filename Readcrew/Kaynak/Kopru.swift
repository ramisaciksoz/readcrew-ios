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

    static func betik(simgeler: [String: String], denemeModu: Bool) -> String {
        let dene = denemeModu ? "K._dene = function (x) { return gonder('_dene', { x: x }); };" : ""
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
            bildirimJetonu: function () { return gonder('bildirimJetonu'); }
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
            cevap(.hata("yok", "bildirim-henuz-yok"))  // yerel bildirim sonra (FCM ya da APNs)
        case "_dene" where denemeModu:
            replyHandler(["tamam": true, "x": govde["x"] ?? NSNull(), "surum": Ayarlar.surum], nil)
        default:
            cevap(.hata("basarisiz", "bilinmeyen-yontem"))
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
