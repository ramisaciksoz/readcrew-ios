import AVFoundation
import AuthenticationServices
import UIKit
import WebKit
import MediaPlayer
import XCTest
@testable import Readcrew

private let A = Ayarlar.alanAdi

final class YonlendirmeTestleri: XCTestCase {
    private func karar(_ adres: String, ana: Bool = true, yeni: Bool = false) -> Yonlendirme {
        YonlendirmeKarari.karar(url: URL(string: adres), anaCerceve: ana, yeniPencere: yeni)
    }

    func testKendiSitemizIcerde() {
        XCTAssertEqual(karar("https://\(A)/oku"), .icerde)
        XCTAssertEqual(karar("https://\(A)/oku?davet=ABC"), .icerde)
        XCTAssertEqual(karar("https://\(A.uppercased())/"), .icerde)
        XCTAssertEqual(karar("https://www.\(A)/"), .icerde)
    }

    func testDisSiteler() {
        let dis = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        XCTAssertEqual(karar(dis.absoluteString), .disarida(dis))
        XCTAssertEqual(karar("https://www.youtube-nocookie.com/embed/x", ana: false), .icerde)
        let yeni = URL(string: "https://\(A)/gizlilik")!
        XCTAssertEqual(karar(yeni.absoluteString, ana: false, yeni: true), .disarida(yeni))
    }

    func testOzelSemalar() {
        let posta = URL(string: "mailto:a@b.c")!
        XCTAssertEqual(karar(posta.absoluteString), .disarida(posta))
        XCTAssertEqual(karar("blob:https://\(A)/123"), .icerde)
        XCTAssertEqual(karar("data:text/plain,abc"), .icerde)
        XCTAssertEqual(karar("about:blank", ana: false), .icerde)
        XCTAssertEqual(karar("file:///etc/hosts"), .engelle)
        XCTAssertEqual(karar("blob:https://\(A)/123", ana: false, yeni: true), .engelle)
        XCTAssertEqual(karar("readcrew-bilinmeyen://x"), .engelle)
    }
}

final class AdresTestleri: XCTestCase {
    func testTekYer() {
        XCTAssertFalse(A.isEmpty)
        XCTAssertFalse(A.contains("$"))
        XCTAssertEqual(Ayarlar.baslangicAdresi.absoluteString, "https://\(A)/oku")
        let bagli = Bundle.main.object(forInfoDictionaryKey: "WKAppBoundDomains") as? [String] ?? []
        XCTAssertEqual(bagli.first, A)
        XCTAssertTrue(bagli.contains("www.\(A)"))
        XCTAssertLessThanOrEqual(bagli.count, 10)
        XCTAssertFalse(bagli.contains { $0.contains("$(") })
    }

    func testEskiAdUygulamaninIcindeAcilir() {
        let eski = (Bundle.main.object(forInfoDictionaryKey: "ReadcrewEskiAlanAdi") as? String ?? "").lowercased()
        XCTAssertFalse(eski.isEmpty)
        XCTAssertNotEqual(eski, A)
        XCTAssertTrue(Ayarlar.bizimMi(URL(string: "https://\(eski)/oku")))
        XCTAssertFalse(Ayarlar.bizimMi(URL(string: "https://\(A).ornek.com/")))
        XCTAssertFalse(Ayarlar.bizimMi(URL(string: "https://ornek.com/\(A)")))
    }

    func testSiteBagi() {
        XCTAssertEqual(Ayarlar.uygulamaAdresi(URL(string: "https://\(A)/oku?davet=K1"))?.absoluteString, "https://\(A)/oku?davet=K1")
        XCTAssertEqual(Ayarlar.uygulamaAdresi(URL(string: "https://\(A)/oku?grup=G1"))?.absoluteString, "https://\(A)/oku?grup=G1")
        XCTAssertNil(Ayarlar.uygulamaAdresi(URL(string: "http://\(A)/oku")))
        XCTAssertNil(Ayarlar.uygulamaAdresi(URL(string: "https://ornek.com/oku")))
        XCTAssertNil(Ayarlar.uygulamaAdresi(nil))
    }

    func testKullaniciAraciEkiSayfaninDeseninde() {
        let ek = Ayarlar.kullaniciAraciEki
        XCTAssertTrue(ek.hasPrefix("ReadcrewUygulama/"))
        XCTAssertNotNil(("Mozilla/5.0 " + ek).range(of: #"ReadcrewUygulama/\S+ \((android|ios)\)"#, options: .regularExpression))
    }

    func testYetkilerVeIzinMetinleri() {
        for anahtar in ["NSCameraUsageDescription", "NSMicrophoneUsageDescription", "NSPhotoLibraryAddUsageDescription"] {
            let metin = Bundle.main.object(forInfoDictionaryKey: anahtar) as? String ?? ""
            XCTAssertTrue(metin.contains("Readcrew"), anahtar)
        }
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "ITSAppUsesNonExemptEncryption") as? Bool, false)
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String], ["audio"])
    }
}

final class KopruTestleri: XCTestCase {
    func testBetik() {
        let betik = Kopru.betik(simgeler: ["apple": "data:image/png;base64,AAAA"], denemeModu: false)
        XCTAssertTrue(betik.contains("platform: 'ios'"))
        for yontem in ["googleGiris", "appleGiris", "disAc", "medya", "bildirimJetonu", "simgeler", "window.webkit.messageHandlers.readcrew"] {
            XCTAssertTrue(betik.contains(yontem), yontem)
        }
        XCTAssertTrue(betik.contains("{\"apple\":\"data:image/png;base64,AAAA\"}"))
        XCTAssertFalse(betik.contains("_dene"))
        XCTAssertTrue(Kopru.betik(simgeler: [:], denemeModu: true).contains("_dene"))
        XCTAssertTrue(betik.contains("ReadcrewUygulama"))
    }

    func testBetikteBildirimNesnesi() {
        let olan = Kopru.betik(simgeler: [:], denemeModu: false, bildirim: true)
        for yontem in ["bildirim: Object.freeze", "bildirimDurum", "bildirimIste", "bildirimKapat", "bildirimAyarlar"] {
            XCTAssertTrue(olan.contains(yontem), yontem)
        }
        let yok = Kopru.betik(simgeler: [:], denemeModu: false, bildirim: false)
        XCTAssertFalse(yok.contains("bildirimIste"))
        XCTAssertTrue(yok.contains("bildirimJetonu"))
    }

    func testYakinlastirmaYok() {
        let betik = AnaGorunumDenetleyici.yakinlastirmaYok
        XCTAssertTrue(betik.contains("user-scalable=no"))
        XCTAssertTrue(betik.contains("maximum-scale=1"))
    }

    func testVitrinKipiTanimi() {
        XCTAssertTrue(DenemeModu(tur: "vitrin", yol: "/oku?vitrin=kitaplik&dil=tr&tema=koyu").vitrinMi)
        XCTAssertFalse(DenemeModu(tur: "canli").vitrinMi)
        XCTAssertEqual(DenemeModu.vitrinEnCokDeneme, 80)
    }

    func testKabuktaYakinlastirmaKapali() {
        let kaydirma = UIScrollView()
        kaydirma.minimumZoomScale = 1
        kaydirma.maximumZoomScale = 3
        kaydirma.alwaysBounceHorizontal = true
        AnaGorunumDenetleyici.yakinlastirmayiKapat(kaydirma)
        XCTAssertFalse(kaydirma.bouncesZoom)
        XCTAssertFalse(kaydirma.alwaysBounceHorizontal)
        XCTAssertNotEqual(kaydirma.pinchGestureRecognizer?.isEnabled, true)

        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
        AnaGorunumDenetleyici.yakinlastirmayiKapat(web.scrollView)
        XCTAssertFalse(web.scrollView.bouncesZoom)
        XCTAssertNotEqual(web.scrollView.pinchGestureRecognizer?.isEnabled, true)
    }

    func testJson() {
        XCTAssertEqual(Kopru.json("1.0.3"), "\"1.0.3\"")
        XCTAssertEqual(Kopru.json(["b": "2", "a": "1"]), "{\"a\":\"1\",\"b\":\"2\"}")
        XCTAssertEqual(Kopru.json("a\"b"), "\"a\\\"b\"")
    }

    func testDisAdres() {
        XCTAssertEqual(Kopru.disAdres(" https://ornek.com/a ")?.absoluteString, "https://ornek.com/a")
        XCTAssertNotNil(Kopru.disAdres("mailto:destek@readcrew.app"))
        XCTAssertNil(Kopru.disAdres("javascript:alert(1)"))
        XCTAssertNil(Kopru.disAdres("file:///etc/hosts"))
        XCTAssertNil(Kopru.disAdres("https://"))
        XCTAssertNil(Kopru.disAdres(""))
    }

    func testSonucSozlugu() {
        XCTAssertEqual(KopruSonucu.hata("iptal").sozluk, ["hata": "iptal"])
        XCTAssertEqual(KopruSonucu.hata("basarisiz", "x").sozluk, ["hata": "basarisiz", "ayrinti": "x"])
        XCTAssertEqual(KopruSonucu.tamam(["id_token": "J"]).sozluk, ["id_token": "J"])
    }
}

final class BildirimTestleri: XCTestCase {
    func testDokunulanBildirimYalnizOkuVeKokuAcar() {
        for adres in ["/oku", "/oku?sohbet=12", "/oku#kitaplik", "/", "/?a=1", "https://\(A)/oku?x=1", "https://www.\(A)/", " /oku "] {
            XCTAssertNotNil(Bildirimler.siteIciAdres(adres), adres)
        }
        XCTAssertEqual(Bildirimler.siteIciAdres("/oku?sohbet=12")?.absoluteString, "https://\(A)/oku?sohbet=12")
        // Kitap topluluğunun bildirimi (yanıt, @anılma): /oku?topluluk=ID.
        XCTAssertEqual(Bildirimler.siteIciAdres("/oku?topluluk=42")?.absoluteString, "https://\(A)/oku?topluluk=42")
        for adres in ["", "/api/x", "/oku/x", "/oku/../api", "/gizlilik", "//ornek.com/oku", "https://ornek.com/oku",
                      "http://\(A)/oku", "javascript:alert(1)", "https://kim@\(A)/oku", "https://\(A):8443/oku", "oku"] {
            XCTAssertNil(Bildirimler.siteIciAdres(adres), adres)
        }
    }

    func testSunucununVerisi() {
        let bilgi: [AnyHashable: Any] = [
            "aps": ["alert": ["title": "T", "body": "B"]], "gcm.message_id": "1", "google.c.a.e": "1", "google.c.fid": "F",
            "baslik": "Ayşe", "metin": "Merhaba", "tur": "mesaj", "url": "/oku?sohbet=3", "kimlik": "s3", "sayi": NSNumber(value: 5),
        ]
        XCTAssertEqual(Bildirimler.veriAlanlari(bilgi), ["baslik": "Ayşe", "metin": "Merhaba", "tur": "mesaj", "url": "/oku?sohbet=3", "kimlik": "s3", "sayi": "5"])
        let ayrinti = Bildirimler.mesajAyrintisi(bilgi, baslik: "T", metin: "B")
        XCTAssertEqual(ayrinti["tur"] as? String, "mesaj")
        XCTAssertEqual(ayrinti["baslik"] as? String, "Ayşe")
        XCTAssertEqual((ayrinti["veri"] as? [String: String])?["tur"], "mesaj")
        XCTAssertEqual(Bildirimler.mesajAyrintisi(["aps": NSDictionary()], baslik: "T", metin: "B")["metin"] as? String, "B")
        XCTAssertEqual(Bildirimler.acilacakAdres(bilgi)?.absoluteString, "https://\(A)/oku?sohbet=3")
        XCTAssertNil(Bildirimler.acilacakAdres(["url": "https://ornek.com/"]))
    }

    func testOndeYalnizDenemeGosterilir() {
        XCTAssertTrue(Bildirimler.ondeGosterilsinMi(["deneme": "1"]))
        XCTAssertFalse(Bildirimler.ondeGosterilsinMi(["deneme": "0"]))
        XCTAssertFalse(Bildirimler.ondeGosterilsinMi(["baslik": "x"]))
    }

    func testDurum() {
        XCTAssertEqual(Bildirimler.izinAdi(.authorized), "verildi")
        XCTAssertEqual(Bildirimler.izinAdi(.provisional), "verildi")
        XCTAssertEqual(Bildirimler.izinAdi(.denied), "reddedildi")
        XCTAssertEqual(Bildirimler.izinAdi(.notDetermined), "sorulmadi")
        let acik = Bildirimler.durumSozlugu(izin: "verildi", acik: true, fid: "F1")
        XCTAssertEqual(acik["acik"] as? Bool, true)
        XCTAssertEqual(acik["fid"] as? String, "F1")
        XCTAssertNil(acik["kalici"])
        let red = Bildirimler.durumSozlugu(izin: "reddedildi", acik: true, fid: "F1")
        XCTAssertEqual(red["acik"] as? Bool, false)
        XCTAssertEqual(red["kalici"] as? Bool, true)
        XCTAssertNil(red["fid"])
        XCTAssertNil(Bildirimler.durumSozlugu(izin: "sorulmadi", acik: false, fid: nil)["kalici"])
    }

    func testFirebaseAyarlari() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "FirebaseMessagingInstallationIdEnabled") as? Bool, true)
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "FirebaseMessagingAutoInitEnabled") as? Bool, false)
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "FirebaseAppDelegateProxyEnabled") as? Bool, false)
        XCTAssertEqual(Bildirimler.kayitBeklemeSuresi, 20)
    }
}

final class SesUyarisiTestleri: XCTestCase {
    func testBetik() {
        let betik = SesUyarisi.betik
        for parca in ["window.webkit.messageHandlers.readcrewSes", "HTMLMediaElement", "speechSynthesis", "data:audio",
                      "__readcrewSesKancasi", "__readcrewSes", "playbackRate = 0", "readcrew-ses", "cancelable: true", "1500",
                      "__readcrewSesYeri", "dinleme_hap", "'panel'"] {
            XCTAssertTrue(betik.contains(parca), parca)
        }
        XCTAssertFalse(betik.contains("__KANAL__"))
    }

    func testSesDuzeyi() {
        XCTAssertTrue(SesUyarisi.kapaliMi(0))
        XCTAssertFalse(SesUyarisi.kapaliMi(0.0625))  // en kısık açık seviye (16'da 1)
        XCTAssertTrue(SesUyarisi.cokKisikMi(0.0625))
        XCTAssertTrue(SesUyarisi.cokKisikMi(0.1))
        XCTAssertFalse(SesUyarisi.cokKisikMi(0))
        XCTAssertFalse(SesUyarisi.cokKisikMi(0.5))
    }

    func testDurumBetigi() {
        XCTAssertEqual(SesUyarisi.durumBetigi(kapali: true), "window.__readcrewSes && window.__readcrewSes(true)")
        XCTAssertEqual(SesUyarisi.durumBetigi(kapali: false), "window.__readcrewSes && window.__readcrewSes(false)")
    }

    func testBantYazilari() {
        for tur in [SesUyarisi.Bant.bekliyor, .uyari, .cokKisik] {
            let yazi = SesUyarisi.metin(tur)
            XCTAssertFalse(yazi.baslik.isEmpty)
            XCTAssertFalse(yazi.aciklama.isEmpty)
        }
        XCTAssertNotEqual(SesUyarisi.metin(.bekliyor).aciklama, SesUyarisi.metin(.uyari).aciklama)
        XCTAssertEqual(SesUyarisi.gorunmeSuresi, 8)
        let bant = SesBandi(baslik: "A", aciklama: "B", hap: true, kapat: {}, cubukAcildi: {})
        XCTAssertEqual(bant.metinler, ["A", "B"])
        bant.guncelle(baslik: "C", aciklama: "D")
        XCTAssertEqual(bant.metinler, ["C", "D"])
        XCTAssertFalse(bant.cubukAcik)
        XCTAssertGreaterThan(bant.yukseklik(genislik: 352), 30)
        XCTAssertFalse(SesBandi.dugmeYazisi.isEmpty)
    }

    func testVarsayilanYerOynatici() {
        XCTAssertEqual(SesUyarisi.Yer(rawValue: "oynatici"), .oynatici)
        XCTAssertEqual(SesUyarisi.Yer(rawValue: "ust"), .ust)
        XCTAssertNil(SesUyarisi.Yer(rawValue: "orta"))
    }

    func testSayfaYeriCozulur() {
        let yer = SesUyarisi.SayfaYeri.coz(#"{"yer":{"x":43,"y":768,"g":346,"h":54,"tur":"oynatici"},"gen":402,"yuk":874}"#)
        XCTAssertEqual(yer?.tur, .oynatici)
        XCTAssertEqual(yer?.cerceve, CGRect(x: 43, y: 768, width: 346, height: 54))
        XCTAssertEqual(yer?.sayfaGenisligi, 402)
        XCTAssertNil(SesUyarisi.SayfaYeri.coz(#"{"yer":null,"gen":402,"yuk":874}"#))
        XCTAssertNil(SesUyarisi.SayfaYeri.coz(""))
        XCTAssertNil(SesUyarisi.SayfaYeri.coz(nil))
        XCTAssertNil(SesUyarisi.SayfaYeri.coz(#"{"yer":{"x":1,"y":2,"g":3,"h":4,"tur":"baska"}}"#))
    }

    func testBantOynaticininYerinde() {
        let kok = CGRect(x: 0, y: 0, width: 402, height: 874)
        let guvenli = CGRect(x: 0, y: 62, width: 402, height: 778)
        let yer = SesUyarisi.SayfaYeri(tur: .oynatici, cerceve: CGRect(x: 43, y: 768, width: 346, height: 54), sayfaGenisligi: 402)
        let cerceve = SesUyarisi.cerceve(sayfaYeri: yer, web: kok, guvenli: guvenli, kok: kok, yukseklik: { _ in 48 })
        XCTAssertEqual(cerceve, CGRect(x: 40, y: 765, width: 352, height: 60))
        // Yazı sığmazsa (büyük yazı boyu) ortası aynı kalıp uzar.
        let uzun = SesUyarisi.cerceve(sayfaYeri: yer, web: kok, guvenli: guvenli, kok: kok, yukseklik: { _ in 80 })
        XCTAssertEqual(uzun.midY, cerceve.midY)
        XCTAssertEqual(uzun.height, 80)
    }

    func testBantPencereninUstundeYaDaAltta() {
        let kok = CGRect(x: 0, y: 0, width: 402, height: 874)
        let guvenli = CGRect(x: 0, y: 62, width: 402, height: 778)
        let pencere = SesUyarisi.SayfaYeri(tur: .pencere, cerceve: CGRect(x: 0, y: 575, width: 402, height: 299), sayfaGenisligi: 402)
        XCTAssertEqual(SesUyarisi.cerceve(sayfaYeri: pencere, web: kok, guvenli: guvenli, kok: kok, yukseklik: { _ in 62 }),
                       CGRect(x: 12, y: 503, width: 378, height: 62))
        // Pencere çok uzunsa (üstünde yer yok): en üstte.
        let uzun = SesUyarisi.SayfaYeri(tur: .pencere, cerceve: CGRect(x: 0, y: 120, width: 402, height: 754), sayfaGenisligi: 402)
        XCTAssertEqual(SesUyarisi.cerceve(sayfaYeri: uzun, web: kok, guvenli: guvenli, kok: kok, yukseklik: { _ in 62 }).minY, 72)
        // Yer bilinmiyorsa: altta, ev çizgisinin üstünde.
        XCTAssertEqual(SesUyarisi.cerceve(sayfaYeri: nil, web: kok, guvenli: guvenli, kok: kok, yukseklik: { _ in 62 }),
                       CGRect(x: 12, y: 766, width: 378, height: 62))
    }

    func testSecDilleri() {
        XCTAssertFalse(Metin.sec(tr: "a", en: "b", de: "c").isEmpty)
    }
}

final class GelenDosyaTestleri: XCTestCase {
    private func tur(_ ad: String) -> DosyaCesidi? { GelenDosya.turu(URL(fileURLWithPath: "/tmp/\(ad)"))?.cesit }

    func testDosyaTurleri() {
        XCTAssertEqual(tur("Kitap.EPUB"), .epub)
        XCTAssertEqual(tur("ders.pdf"), .pdf)
        for ad in ["a.txt", "b.md", "c.markdown", "d.html", "e.htm", "f.xhtml", "g.rtf", "h.docx", "i.odt"] {
            XCTAssertEqual(tur(ad), .metin, ad)
        }
        XCTAssertNil(tur("arsiv.zip"))
        XCTAssertNil(tur("resim.jpg"))
        XCTAssertEqual(GelenDosya.turu(URL(fileURLWithPath: "/tmp/x.epub"))?.mime, "application/epub+zip")
        XCTAssertEqual(DosyaCesidi.epub.girdi, "kitap_dosya")
        XCTAssertEqual(DosyaCesidi.pdf.girdi, "pdf_dosya")
        XCTAssertEqual(DosyaCesidi.metin.girdi, "metin_dosya")
    }

    func testParcalar() {
        XCTAssertEqual(GelenDosya.parcalar(0), [])
        XCTAssertEqual(GelenDosya.parcalar(10, parca: 4), [0 ..< 4, 4 ..< 8, 8 ..< 10])
        XCTAssertEqual(GelenDosya.parcalar(8, parca: 4), [0 ..< 4, 4 ..< 8])
        XCTAssertEqual(GelenDosya.parcalar(GelenDosya.parcaBoyu * 2 + 1).count, 3)
    }

    func testBetikVeInfoPlist() {
        for parca in ["__readcrewDosya", "readcrew-dosya", "DataTransfer", "cancelable: true"] {
            XCTAssertTrue(GelenDosya.betik.contains(parca), parca)
        }
        let turler = Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]] ?? []
        let hepsi = Set(turler.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] })
        for uti in ["org.idpf.epub-container", "com.adobe.pdf", "public.plain-text", "org.openxmlformats.wordprocessingml.document"] {
            XCTAssertTrue(hepsi.contains(uti), uti)
        }
        XCTAssertTrue(turler.allSatisfy { ($0["LSHandlerRank"] as? String) == "Alternate" })
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "LSSupportsOpeningDocumentsInPlace") as? Bool, false)
    }
}

final class AppleGirisTestleri: XCTestCase {
    func testNonce() {
        let izinli = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        var gorulen = Set<String>()
        for _ in 0..<50 {
            let n = AppleGiris.nonceUret()
            XCTAssertEqual(n.count, 43)
            XCTAssertTrue(n.unicodeScalars.allSatisfy { izinli.contains($0) })
            gorulen.insert(n)
        }
        XCTAssertEqual(gorulen.count, 50)
    }

    func testCevap() {
        XCTAssertEqual(AppleGiris.cevap(kimlik: "J", nonce: "N", kod: "C", ad: " Ramis Açıksöz ").sozluk,
                       ["id_token": "J", "nonce": "N", "code": "C", "ad": "Ramis Açıksöz"])
        XCTAssertEqual(AppleGiris.cevap(kimlik: "J", nonce: "N", kod: nil, ad: "").sozluk, ["id_token": "J", "nonce": "N"])
    }

    func testHata() {
        XCTAssertEqual(AppleGiris.hata(ASAuthorizationError(.canceled)), .hata("iptal"))
        XCTAssertEqual(AppleGiris.hata(ASAuthorizationError(.failed)).sozluk["hata"], "basarisiz")
    }
}

final class GoogleGirisTestleri: XCTestCase {
    func testIstemciBicimi() {
        XCTAssertTrue(GoogleGiris.istemciGecerliMi("989602221721-paojlhlqt8p7k1gkdlaob8t6p2sh31hu.apps.googleusercontent.com"))
        XCTAssertFalse(GoogleGiris.istemciGecerliMi(""))
        XCTAssertFalse(GoogleGiris.istemciGecerliMi("app.readcrew.web"))
        XCTAssertFalse(GoogleGiris.istemciGecerliMi("1-x.apps.googleusercontent.com.ornek.com"))
    }

    func testIosIstemcisiVeDonusSemasi() {
        guard let ios = Ayarlar.googleIosIstemcisi else { return XCTFail("GIDClientID yok ya da bozuk") }
        let ters = "com.googleusercontent.apps." + ios.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
        let turler = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        let semalar = turler.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        XCTAssertTrue(semalar.contains(ters), "Info.plist'teki dönüş şeması GIDClientID'nin tersi olmalı")
    }

    func testHata() {
        XCTAssertEqual(GoogleGiris.iptalKodu, -5)  // kGIDSignInErrorCodeCanceled
        let iptal = NSError(domain: GoogleGiris.hataAlani, code: GoogleGiris.iptalKodu)
        XCTAssertEqual(GoogleGiris.hata(iptal), .hata("iptal"))
        XCTAssertEqual(GoogleGiris.hata(NSError(domain: "x", code: 1)).sozluk["hata"], "basarisiz")
    }
}

final class SimgeTestleri: XCTestCase {
    private let desen = #"^data:image/(png|svg\+xml|webp);base64,[A-Za-z0-9+/=]+$"#

    func testAppleLogosu() {
        let simge = Simgeler.apple() ?? ""
        XCTAssertNotNil(simge.range(of: desen, options: .regularExpression))
        XCTAssertGreaterThan(simge.count, 200)
    }

    func testGoogleG() {
        let simge = Simgeler.google() ?? ""
        XCTAssertNotNil(simge.range(of: desen, options: .regularExpression), "GoogleSignIn_GoogleSignIn.bundle › google.png bulunamadı")
    }
}

final class YardimciTestleri: XCTestCase {
    func testDosyaAdi() {
        XCTAssertEqual(DosyaAdi.temizle("Kitap 1.epub"), "Kitap 1.epub")
        XCTAssertEqual(DosyaAdi.temizle("a/b:c.epub"), "a-b-c.epub")
        XCTAssertFalse(DosyaAdi.temizle("../../x").contains("/"))
        XCTAssertEqual(DosyaAdi.temizle(""), "dosya")
        XCTAssertEqual(DosyaAdi.temizle("..."), "dosya")
        let uzun = String(repeating: "a", count: 300) + ".epub"
        XCTAssertTrue(DosyaAdi.temizle(uzun).hasSuffix(".epub"))
        XCTAssertLessThanOrEqual(DosyaAdi.temizle(uzun).count, 120)
    }
}

final class MedyaTestleri: XCTestCase {
    func testDurumCozulur() {
        let durum = Medya.Durum.coz(#"{"durum":"caliyor","kitap":" Walden ","bolum":"Economy","kapak":""}"#)
        XCTAssertEqual(durum, Medya.Durum(tur: .caliyor, kitap: "Walden", bolum: "Economy", kapak: ""))
        XCTAssertEqual(Medya.Durum.coz(#"{"durum":"kapandi"}"#)?.tur, .kapandi)
        XCTAssertEqual(Medya.Durum.coz(#"{"durum":"duraklatildi","kitap":"A"}"#)?.bolum, "")
        XCTAssertNil(Medya.Durum.coz(#"{"durum":"bilinmez"}"#))
        XCTAssertNil(Medya.Durum.coz("bozuk {"))
        XCTAssertNil(Medya.Durum.coz("{}"))
        XCTAssertNil(Medya.Durum.coz(nil))
    }

    func testKartBilgisi() {
        let calan = Medya.bilgi(Medya.Durum(tur: .caliyor, kitap: "Walden", bolum: "Economy", kapak: ""), kapak: nil)
        XCTAssertEqual(calan[MPMediaItemPropertyTitle] as? String, "Walden")
        XCTAssertEqual(calan[MPMediaItemPropertyArtist] as? String, "Economy")
        XCTAssertEqual(calan[MPNowPlayingInfoPropertyPlaybackRate] as? Double, 1.0)
        XCTAssertNil(calan[MPMediaItemPropertyPlaybackDuration])  // süre çubuğu yok
        XCTAssertNil(calan[MPNowPlayingInfoPropertyElapsedPlaybackTime])
        XCTAssertNil(calan[MPMediaItemPropertyArtwork])
        let duran = Medya.bilgi(Medya.Durum(tur: .duraklatildi, kitap: "", bolum: "", kapak: ""), kapak: UIImage(systemName: "book"))
        XCTAssertEqual(duran[MPMediaItemPropertyTitle] as? String, "Readcrew")
        XCTAssertNil(duran[MPMediaItemPropertyArtist])
        XCTAssertEqual(duran[MPNowPlayingInfoPropertyPlaybackRate] as? Double, 0.0)
        XCTAssertNotNil(duran[MPMediaItemPropertyArtwork])
    }

    func testKapakResmi() {
        let bicim = UIGraphicsImageRendererFormat.default()
        bicim.scale = 1
        let resim = UIGraphicsImageRenderer(size: CGSize(width: 1000, height: 600), format: bicim).image { baglam in
            UIColor.red.setFill()
            baglam.fill(CGRect(x: 0, y: 0, width: 1000, height: 600))
        }
        guard let png = resim.pngData() else { return XCTFail("png yok") }
        let kapak = Medya.kapakResmi("data:image/png;base64," + png.base64EncodedString())
        XCTAssertEqual(kapak.map { max($0.size.width, $0.size.height) }, 512)  // en çok 512
        XCTAssertNil(Medya.kapakResmi("data:image/png;base64,bozuk!!"))
        XCTAssertNil(Medya.kapakResmi("https://readcrew.app/kapak.png"))
        XCTAssertNil(Medya.kapakResmi(""))
    }

    func testBetikteMedya() {
        let betik = Kopru.betik(simgeler: [:], denemeModu: false, bildirim: false)
        for parca in ["medya: function", "__readcrewMedyaKomutu", "readcrew-medya", "navigator.mediaSession", "previoustrack", "nexttrack"] {
            XCTAssertTrue(betik.contains(parca), parca)
        }
    }
}

final class EdgeSesTestleri: XCTestCase {
    /// Değerler edge-tts 7.4.3'ün generate_sec_ms_gec_v2'sinden (Python, 30 Ara 2026).
    func testBelirtecPythonlaAyni() {
        XCTAssertEqual(EdgeBelirtec.uret(unix: 0),
                       "52BC7A17B50DFEC9-28C4394775C8751CD2F6859C030C06DB1489ACAB3B3A7651831FC26895177ED6")
        XCTAssertEqual(EdgeBelirtec.uret(unix: 1_767_225_600),
                       "723A6EBC411B23BB-214991EA6B1E401F3D777A699DDDEE75E29740EA7A5DCD1007366FA1090DD267")
        XCTAssertEqual(EdgeBelirtec.uret(unix: 1_798_586_688.5),
                       "C8273F9A0861D0F4-CBE331E22E2B3727BB64EFC722114CF894B902403A60140D88A1538A7252B68B")
        XCTAssertEqual(EdgeBelirtec.uret(unix: 1_800_000_000),
                       "99E54519B490BE5C-E162DB0977FBDCB9B86DD8148BF1BCDC3C0303176CE39852A42B415935C20654")
    }

    func testIstekCozulur() {
        let iyi = EdgeSes.coz(#"{"no":7,"metin":"  Hello   there ","ses":"en-US-AvaMultilingualNeural","oran":"+25%"}"#)
        XCTAssertEqual(iyi, EdgeSes.Istek(no: 7, metin: "Hello there", ses: "en-US-AvaMultilingualNeural", oran: "+25%"))
        XCTAssertNotNil(EdgeSes.coz(#"{"no":1,"metin":"Merhaba","ses":"tr-TR-EmelNeural","oran":"-10%"}"#))
        XCTAssertNil(EdgeSes.coz(#"{"no":1,"metin":"x","ses":"en-US-Ava'><x","oran":"+0%"}"#))
        XCTAssertNil(EdgeSes.coz(#"{"no":1,"metin":"x","ses":"en-US-AvaNeural","oran":"fast"}"#))
        XCTAssertNil(EdgeSes.coz(#"{"no":1,"metin":"   ","ses":"en-US-AvaNeural"}"#))
        XCTAssertNil(EdgeSes.coz("bozuk"))
        XCTAssertEqual(EdgeSes.numara(#"{"no":12}"#), 12)
    }

    func testSsmlKacis() {
        let s = EdgeSes.ssml(EdgeSes.Istek(no: 1, metin: "A & B <c>\u{1}", ses: "en-US-AvaNeural", oran: "+0%"))
        XCTAssertTrue(s.contains("<voice name='en-US-AvaNeural'><prosody pitch='+0Hz' rate='+0%' volume='+0%'>A &amp; B &lt;c&gt; </prosody>"), s)
    }

    func testMesajlarCozulur() {
        let yazi = "X-RequestId:abc\r\nContent-Type:application/json; charset=utf-8\r\nPath:audio.metadata\r\n\r\n"
            + #"{"Metadata":[{"Type":"WordBoundary","Data":{"Offset":1000000,"Duration":3500000,"text":{"Text":"R&amp;D","Length":3}}}]}"#
        let m = EdgeSes.yaziCoz(yazi)
        XCTAssertEqual(m?.basliklar["Path"], "audio.metadata")
        let s = EdgeSes.sinirlar(m!.govde)
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s.first?["metin"] as? String, "R&D")
        XCTAssertEqual(s.first?["bas_ms"] as? Int, 100)
        XCTAssertEqual(s.first?["sure_ms"] as? Int, 350)
        let baslik = Data("Path:audio\r\nContent-Type:audio/mpeg\r\n".utf8)
        var ikili = Data([UInt8(baslik.count >> 8), UInt8(baslik.count & 0xFF)]) + baslik
        ikili.append(contentsOf: [1, 2, 3])
        let b = EdgeSes.ikiliCoz(ikili)
        XCTAssertEqual(b?.basliklar["Content-Type"], "audio/mpeg")
        XCTAssertEqual(b?.govde, Data([1, 2, 3]))
        XCTAssertNil(EdgeSes.ikiliCoz(Data([0, 9, 1])))
        XCTAssertTrue(EdgeSes.tarih(Date(timeIntervalSince1970: 0)).hasPrefix("Thu Jan 01 1970 00:00:00 GMT+0000"))
    }

    func testBetikteEdge() {
        let betik = Kopru.betik(simgeler: [:], denemeModu: false, bildirim: false)
        XCTAssertTrue(betik.contains("edgeSes: function"))
    }

    /// Gerçek Edge hizmeti (bulut makinesinin interneti). Ağ yoksa atlanır; sonucu birim-testleri.txt'de okunur.
    func testEdgeCanli() throws {
        let bekle = expectation(description: "edge")
        var sonuc: Result<EdgeSes.Sonuc, Error>?
        EdgeSes.paylasilan.uret(EdgeSes.Istek(no: 1, metin: "Hello there, my friend.", ses: "en-US-AvaMultilingualNeural", oran: "+0%")) {
            sonuc = $0; bekle.fulfill()
        }
        wait(for: [bekle], timeout: 15)
        switch sonuc {
        case let .success(s)?:
            print("EDGE-CANLI tamam: \(s.ses.count) bayt, \(s.sinirlar.count) sınır: \(s.sinirlar.map { $0["metin"] as? String ?? "" })")
            XCTAssertGreaterThan(s.ses.count, 2000)
            XCTAssertGreaterThanOrEqual(s.sinirlar.count, 4)
        case let .failure(hata)?:
            print("EDGE-CANLI olmadı: \(hata)")
            throw XCTSkip("Edge hizmeti cevap vermedi: \(hata)")
        case nil:
            XCTFail("cevap yok")
        }
    }
}

final class TelefonSesiTestleri: XCTestCase {
    /// Yollar Apple'ın kılavuzundan (30 Ara 2026): iOS 26'dan beri Oku ve Seslendir; öncesinde Seslendirilen İçerik.
    func testYollarApplenKilavuzuylaAyni() {
        XCTAssertEqual(TelefonSesi.yol(dil: "tr-TR", anaSurum: 26), ["Ayarlar", "Erişilebilirlik", "Oku ve Seslendir", "Sesler"])
        XCTAssertEqual(TelefonSesi.yol(dil: "tr", anaSurum: 18), ["Ayarlar", "Erişilebilirlik", "Seslendirilen İçerik", "Sesler"])
        XCTAssertEqual(TelefonSesi.yol(dil: "en-US", anaSurum: 27), ["Settings", "Accessibility", "Read & Speak", "Voices"])
        XCTAssertEqual(TelefonSesi.yol(dil: "en-GB", anaSurum: 17)[2], "Spoken Content")
        XCTAssertEqual(TelefonSesi.yol(dil: "de-DE", anaSurum: 26), ["Einstellungen", "Bedienungshilfen", "Lesen & Sprechen", "Stimmen"])
        XCTAssertEqual(TelefonSesi.yol(dil: "de", anaSurum: 18)[2], "Gesprochene Inhalte")
        XCTAssertEqual(TelefonSesi.yol(dil: "fr-FR", anaSurum: 26)[0], "Settings")
    }

    func testRehber() {
        let r = TelefonSesi.rehber(dil: "tr-TR", anaSurum: 26, ipad: false, kitapDili: "en-US")
        XCTAssertEqual(r.adimlar.count, 7)
        XCTAssertEqual(Array(r.adimlar.map(\.baslik).prefix(5)), ["Ayarlar'ı aç", "Erişilebilirlik", "Oku ve Seslendir", "Sesler", "İngilizce"])
        XCTAssertTrue(r.adimlar[5].aciklama.contains("Yüksek Kaliteli"))
        XCTAssertTrue(r.adimlar[5].aciklama.contains("Geliştirilmiş"))
        XCTAssertTrue(r.adimlar[5].aciklama.contains("Ava"))
        XCTAssertTrue(r.baslik.contains("iPhone'un"))
        XCTAssertTrue(r.not.contains("izin vermiyor"))
        XCTAssertEqual(r.kapat, "Anladım")
        XCTAssertEqual(r.adimlar.filter(\.ok).count, 5)

        // İngiliz aksanıyla okunuyorsa (en-GB) 6. adım Amerikan örnek sesleri değil o lehçenin seslerini söyler.
        let uk = TelefonSesi.rehber(dil: "tr-TR", anaSurum: 26, ipad: false, kitapDili: "en", okunanDil: "en-GB")
        XCTAssertTrue(uk.adimlar[5].aciklama.contains("Birleşik Krallık"))
        XCTAssertFalse(uk.adimlar[5].aciklama.contains("Ava"))
        XCTAssertTrue(TelefonSesi.rehber(dil: "tr-TR", anaSurum: 26, ipad: false, kitapDili: "en", okunanDil: "en-US")
                        .adimlar[5].aciklama.contains("Ava"))

        let ipad = TelefonSesi.rehber(dil: "de", anaSurum: 26, ipad: true, kitapDili: "de")
        XCTAssertEqual(ipad.adimlar[4].baslik, "Deutsch")
        XCTAssertFalse(ipad.adimlar[5].aciklama.contains("Ava"))   // örnek sesler yalnız İngilizce için
        XCTAssertTrue(ipad.baslik.contains("iPad"))

        let bilinmiyor = TelefonSesi.rehber(dil: "en", anaSurum: 18, ipad: false, kitapDili: nil)
        XCTAssertEqual(bilinmiyor.adimlar[4].baslik, "Your book's language")
        XCTAssertEqual(bilinmiyor.adimlar[2].baslik, "Spoken Content")
        for adim in bilinmiyor.adimlar { XCTAssertNotNil(UIImage(systemName: adim.simge), adim.simge) }
    }

    func testKaliteliSes() {
        // (dil, kalite: 1 basit, 2 Gelişmiş, 3 Premium)
        let sesler = [("en-US", 1), ("en-GB", 1), ("de-DE", 3), ("tr-TR", 2)]
        XCTAssertFalse(TelefonSesi.kaliteliSesVar(dil: "en-US", sesler: sesler))
        XCTAssertFalse(TelefonSesi.kaliteliSesVar(dil: "en", sesler: sesler))
        XCTAssertTrue(TelefonSesi.kaliteliSesVar(dil: "de", sesler: sesler))
        XCTAssertTrue(TelefonSesi.kaliteliSesVar(dil: "tr-TR", sesler: sesler))
        XCTAssertFalse(TelefonSesi.kaliteliSesVar(dil: "ar", sesler: sesler))
        XCTAssertFalse(TelefonSesi.kaliteliSesVar(dil: "e", sesler: sesler))   // yalnız dilin tamamı eşleşir
    }

    func testOneriBandi() {
        let m = SesUyarisi.metin(.sesOnerisi)
        XCTAssertFalse(m.baslik.isEmpty)
        XCTAssertFalse(m.aciklama.isEmpty)
        XCTAssertFalse(SesUyarisi.oneriDugmesi.isEmpty)
        XCTAssertTrue(SesUyarisi.betik.contains("konusma|"))
    }

    func testBetikteSesAyarlari() {
        let betik = Kopru.betik(simgeler: [:], denemeModu: false, bildirim: false)
        XCTAssertTrue(betik.contains("sesAyarlari: function"))
        XCTAssertTrue(betik.contains("gonder('sesAyarlari')"))
    }

    func testRehberEkrani() {
        let ekran = SesRehberi(rehber: TelefonSesi.rehber(dil: "tr", anaSurum: 26, ipad: false, kitapDili: "en"))
        ekran.loadViewIfNeeded()
        XCTAssertEqual(ekran.view.accessibilityIdentifier, "sesRehberi")
    }
}

final class YerelSesTestleri: XCTestCase {
    /// Hız ve perde WebKit'in çevirdiği gibi (karşılaştırma yalnız motoru ayırsın).
    func testHizVePerde() {
        let v = AVSpeechUtteranceDefaultSpeechRate, m = AVSpeechUtteranceMaximumSpeechRate
        XCTAssertEqual(YerelSes.hiz(1), v, accuracy: 0.0001)
        XCTAssertEqual(YerelSes.hiz(0.5), 0.5 * v, accuracy: 0.0001)
        XCTAssertEqual(YerelSes.hiz(1.5), v + 0.5 * (m - v), accuracy: 0.0001)
        XCTAssertEqual(YerelSes.hiz(50), m, accuracy: 0.0001)
        XCTAssertEqual(YerelSes.hiz(.nan), v, accuracy: 0.0001)
        XCTAssertEqual(YerelSes.perde(1), 1, accuracy: 0.0001)
        XCTAssertEqual(YerelSes.perde(0), 0.5, accuracy: 0.0001)
        XCTAssertEqual(YerelSes.perde(0.5), 0.75, accuracy: 0.0001)
        XCTAssertEqual(YerelSes.perde(2), 2, accuracy: 0.0001)
        XCTAssertEqual(YerelSes.perde(9), 2, accuracy: 0.0001)
    }

    func testSesSecimi() {
        let samantha = YerelSes.Aday(kimlik: "samantha", dil: "en-US", kalite: 1, ozel: false)
        let ava = YerelSes.Aday(kimlik: "ava", dil: "en-US", kalite: 2, ozel: false)
        let serena = YerelSes.Aday(kimlik: "serena", dil: "en-GB", kalite: 3, ozel: false)
        let zoe = YerelSes.Aday(kimlik: "zoe", dil: "en_US", kalite: 3, ozel: false)
        let saka = YerelSes.Aday(kimlik: "saka", dil: "en-US", kalite: 3, ozel: true)
        let yelda = YerelSes.Aday(kimlik: "yelda", dil: "tr-TR", kalite: 1, ozel: false)
        let hepsi = [saka, samantha, ava, serena, zoe, yelda]
        // Seçili ses basitse o bölgenin en kalitelisi; şaka sesleri hiç.
        XCTAssertEqual(YerelSes.sec(hepsi, istenen: "en-US", varsayilan: "samantha"), "zoe")
        XCTAssertEqual(YerelSes.sec(hepsi, istenen: "en-GB", varsayilan: "samantha"), "serena")
        // Kişi Ayarlar'da kaliteli bir ses seçtiyse o.
        XCTAssertEqual(YerelSes.sec(hepsi, istenen: "en-US", varsayilan: "ava"), "ava")
        XCTAssertEqual(YerelSes.sec(hepsi, istenen: "en", varsayilan: "zoe"), "zoe")
        XCTAssertEqual(YerelSes.sec(hepsi, istenen: "tr-TR", varsayilan: "yelda"), "yelda")
        // Bölge verildiyse ve o bölgenin sesi varsa aksan korunur: İngiliz sesi basit olsa da Amerikan Premium'a geçilmez.
        let daniel = YerelSes.Aday(kimlik: "daniel", dil: "en-GB", kalite: 1, ozel: false)
        let ingilizler = [samantha, ava, zoe, daniel]
        XCTAssertEqual(YerelSes.sec(ingilizler, istenen: "en-GB", varsayilan: "daniel"), "daniel")
        XCTAssertEqual(YerelSes.sec(ingilizler + [serena], istenen: "en-GB", varsayilan: "daniel"), "serena")
        XCTAssertEqual(YerelSes.sec(ingilizler, istenen: "en-US", varsayilan: "samantha"), "zoe")
        // O bölgenin sesi yoksa dilin en kalitelisi; yalnız dil verildiyse de.
        XCTAssertEqual(YerelSes.sec(ingilizler, istenen: "en-AU", varsayilan: nil), "zoe")
        XCTAssertEqual(YerelSes.sec(ingilizler, istenen: "en", varsayilan: "samantha"), "zoe")
        // Hepsi basitse ve yalnız dil verildiyse olağan bölge (en → en-US): alfabede önde diye Avustralya sesi değil.
        let karen = YerelSes.Aday(kimlik: "karen", dil: "en-AU", kalite: 1, ozel: false)
        XCTAssertEqual(YerelSes.sec([karen, daniel, samantha], istenen: "en", varsayilan: nil), "samantha")
        XCTAssertEqual(YerelSes.sec([karen, daniel, samantha], istenen: "en-GB", varsayilan: nil), "daniel")
        XCTAssertNil(YerelSes.sec(hepsi, istenen: "de-DE", varsayilan: nil))
        XCTAssertNil(YerelSes.sec([saka], istenen: "en-US", varsayilan: nil))
        XCTAssertNil(YerelSes.sec(hepsi, istenen: "", varsayilan: nil))
    }

    func testBetik() {
        let acik = YerelSes.betik(acik: true), kapali = YerelSes.betik(acik: false)
        XCTAssertTrue(acik.contains("messageHandlers.\(YerelSes.ad)"))
        XCTAssertTrue(acik.contains("var acik = true;"))
        XCTAssertTrue(kapali.contains("var acik = false;"))
        XCTAssertTrue(acik.contains("__readcrewYerelSesOlay"))
    }

    func testRehberdeSesDurumu() {
        let ekran = SesRehberi(rehber: TelefonSesi.rehber(dil: "tr", anaSurum: 26, ipad: false, kitapDili: "en"),
                               sesDurumu: { $0(SesRehberi.SesDurumu(ad: "Samantha", kalite: .basit)) })
        ekran.loadViewIfNeeded()
        func bul(_ v: UIView) -> UIView? {
            if v.accessibilityIdentifier == "sesDurumu" { return v }
            for alt in v.subviews { if let s = bul(alt) { return s } }
            return nil
        }
        let kart = bul(ekran.view)
        XCTAssertNotNil(kart)
        XCTAssertEqual(kart?.isHidden, false)
        XCTAssertTrue(SesRehberi.durumMetni(.init(ad: "Samantha", kalite: .basit)).baslik.contains("Samantha"))
        XCTAssertTrue(SesRehberi.durumMetni(.init(ad: "Ava", kalite: .yuksek)).baslik.contains("Ava"))
        ekran.durumuYaz(nil)
        XCTAssertEqual(kart?.isHidden, true)
    }

    func testKaliteVeKopru() {
        XCTAssertEqual(YerelSes.kalite(.premium), .yuksek)
        XCTAssertEqual(YerelSes.kalite(.enhanced), .gelistirilmis)
        XCTAssertEqual(YerelSes.kalite(.default), .basit)
        let betik = Kopru.betik(simgeler: [:], denemeModu: false, bildirim: false)
        XCTAssertTrue(betik.contains("telefonSesi: function (dil)"))
        XCTAssertTrue(betik.contains("sesOner: function (dil)"))
        XCTAssertEqual(AnaGorunumDenetleyici.sesDurumu(["ad": "Ava", "kalite": "yuksek", "dil": "en-US"]),
                       SesRehberi.SesDurumu(ad: "Ava", kalite: .yuksek, dil: "en-US"))
        XCTAssertNil(AnaGorunumDenetleyici.sesDurumu(nil))
        // Öneri: ses basitse ya da o dilde hiç ses yoksa (sayfadaki "⚠ Ses yok"); iyi seste ya da dil yokken değil.
        XCTAssertTrue(AnaGorunumDenetleyici.oneriGerekir(.init(ad: "Daniel", kalite: .basit, dil: "en-GB"), dil: "en-GB"))
        XCTAssertFalse(AnaGorunumDenetleyici.oneriGerekir(.init(ad: "Ava", kalite: .yuksek, dil: "en-US"), dil: "en-US"))
        XCTAssertTrue(AnaGorunumDenetleyici.oneriGerekir(nil, dil: "sw-KE"))
        XCTAssertFalse(AnaGorunumDenetleyici.oneriGerekir(nil, dil: ""))
        let yok = SesRehberi.SesDurumu.yok(dil: "sw-KE")
        XCTAssertTrue(yok.sesYok)
        XCTAssertFalse(SesRehberi.SesDurumu(ad: "Ava", kalite: .yuksek).sesYok)
        XCTAssertTrue(SesRehberi.durumMetni(yok).baslik.contains(TelefonSesi.dilAdi("sw", arayuz: Metin.arayuz)))
        XCTAssertNil(AnaGorunumDenetleyici.sesDurumu(["ad": "Ava", "kalite": "bilinmez"]))
    }

    func testLehce() {
        XCTAssertEqual(TelefonSesi.lehceAdi("en-GB", arayuz: "tr")?.hasPrefix("İngilizce"), true)
        XCTAssertEqual(TelefonSesi.lehceAdi("en_GB", arayuz: "en")?.contains("United Kingdom"), true)
        XCTAssertNotNil(TelefonSesi.lehceAdi("pt-PT", arayuz: "de"))
        XCTAssertNil(TelefonSesi.lehceAdi("en-US", arayuz: "tr"))
        XCTAssertNil(TelefonSesi.lehceAdi("tr-TR", arayuz: "tr"))
        XCTAssertNil(TelefonSesi.lehceAdi("pt-BR", arayuz: "en"))
        XCTAssertNil(TelefonSesi.lehceAdi("en", arayuz: "tr"))
        XCTAssertNil(TelefonSesi.lehceAdi("ar-001", arayuz: "tr"))
        XCTAssertNil(TelefonSesi.lehceAdi("", arayuz: "tr"))
        // Rehberin durum kartı ve alttan sayfa da o lehçeyi söyler; olağan bölgede metin değişmez.
        let lehce = TelefonSesi.lehceAdi("en-GB", arayuz: Metin.arayuz) ?? "?"
        XCTAssertTrue(SesRehberi.durumMetni(.init(ad: "Daniel", kalite: .basit, dil: "en-GB")).aciklama.contains(lehce))
        XCTAssertEqual(SesRehberi.durumMetni(.init(ad: "Samantha", kalite: .basit, dil: "en-US")).aciklama,
                       SesRehberi.durumMetni(.init(ad: "Samantha", kalite: .basit)).aciklama)
        XCTAssertTrue(SesOneriSayfasi.metinler(lehce: lehce).aciklama.contains(lehce))
        // Aksan adı sayfadaki rozetle aynı: yalnız İngilizcede Amerikan / İngiliz.
        XCTAssertEqual(TelefonSesi.aksanAdi("en-GB", arayuz: "tr"), "İngiliz")
        XCTAssertEqual(TelefonSesi.aksanAdi("en_US", arayuz: "tr"), "Amerikan")
        XCTAssertEqual(TelefonSesi.aksanAdi("en-GB", arayuz: "de"), "Britisch")
        XCTAssertEqual(TelefonSesi.aksanAdi("en-US", arayuz: "en"), "American")
        XCTAssertNil(TelefonSesi.aksanAdi("en-AU", arayuz: "tr"))
        XCTAssertNil(TelefonSesi.aksanAdi("tr-TR", arayuz: "tr"))
        XCTAssertNil(TelefonSesi.aksanAdi("", arayuz: "tr"))
        let ingiliz = TelefonSesi.aksanAdi("en-GB", arayuz: Metin.arayuz) ?? "?"
        XCTAssertEqual(TelefonSesi.rozetYazisi(ad: "Daniel", dil: "en-GB", kalite: .basit),
                       "Daniel · \(ingiliz) · \(YerelSes.kaliteAdi(.basit))")
        XCTAssertEqual(TelefonSesi.rozetYazisi(ad: "Yelda", dil: "tr-TR", kalite: .basit), "Yelda · \(YerelSes.kaliteAdi(.basit))")
        XCTAssertTrue(SesRehberi.durumMetni(.init(ad: "Daniel", kalite: .basit, dil: "en-GB")).baslik.contains("Daniel · \(ingiliz)"))
        XCTAssertFalse(SesOneriSayfasi.metinler().aciklama.contains(lehce))
    }

    func testOneriSayfasi() {
        let sayfa = SesOneriSayfasi(ad: "Samantha", nasil: {})
        sayfa.loadViewIfNeeded()
        XCTAssertEqual(sayfa.view.accessibilityIdentifier, "sesOneri")
        func bul(_ v: UIView, _ kimlik: String) -> UIView? {
            if v.accessibilityIdentifier == kimlik { return v }
            for alt in v.subviews { if let s = bul(alt, kimlik) { return s } }
            return nil
        }
        XCTAssertNotNil(bul(sayfa.view, "sesOneriNasil"))
        XCTAssertNotNil(bul(sayfa.view, "sesOneriSonra"))
        XCTAssertNotNil(bul(sayfa.view, "sesOneriRozet"))
        XCTAssertEqual(SesOneriSayfasi.basamaklar.map { $0.0 }, [.yuksek, .gelistirilmis, .basit])
    }

    /// Betik gerçek WebKit'te: sayfanın speak/cancel'ı kabuğa gider, kabuğun olayları aynı sözün onstart/onboundary/
    /// onend/onerror'una döner; ses kancası (SesUyarisi) ondan sonra kurulunca da speak kabuğa ulaşır.
    func testBetikWebKitte() throws {
        final class Dinleyici: NSObject, WKScriptMessageHandler {
            var mesajlar: [[String: Any]] = []
            func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
                guard let metin = m.body as? String, let veri = metin.data(using: .utf8),
                      let o = (try? JSONSerialization.jsonObject(with: veri)) as? [String: Any] else { return }
                mesajlar.append(o)
            }
        }
        final class Bos: NSObject, WKScriptMessageHandler {
            func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {}
        }
        final class Yukleme: NSObject, WKNavigationDelegate {
            let bitti: XCTestExpectation
            var hata: Error?
            init(_ b: XCTestExpectation) { bitti = b }
            func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { bitti.fulfill() }
            func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { hata = error; bitti.fulfill() }
            func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
                hata = error
                bitti.fulfill()
            }
        }
        let dinleyici = Dinleyici()
        let ayar = WKWebViewConfiguration()
        // Uygulamada WKAppBoundDomains var: betikler ve mesajlar yalnız kendi adımızda çalışır (uygulamadaki gibi).
        ayar.limitsNavigationsToAppBoundDomains = true
        let icerik = ayar.userContentController
        icerik.add(dinleyici, contentWorld: .page, name: YerelSes.ad)
        icerik.addUserScript(WKUserScript(source: YerelSes.betik(acik: true), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        icerik.add(Bos(), contentWorld: .page, name: SesUyarisi.ad)
        icerik.addUserScript(WKUserScript(source: SesUyarisi.betik, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 480), configuration: ayar)
        let yuklendi = expectation(description: "yüklendi")
        let yukleme = Yukleme(yuklendi)
        web.navigationDelegate = yukleme
        web.loadHTMLString("<!DOCTYPE html><html><body>deneme</body></html>", baseURL: URL(string: "https://\(Ayarlar.alanAdi)/yerel-ses-testi"))
        // Intel makinedeki simülatörde ilk WebContent süreci geç açılabiliyor (bir kez 15 sn yetmedi): bol süre.
        wait(for: [yuklendi], timeout: 90)
        XCTAssertNil(yukleme.hata, "\(String(describing: yukleme.hata))")

        let senaryo = """
        if (!window.speechSynthesis || !window.__readcrewYerelSesKurulu) return ['yok'];
        const k = [], ss = speechSynthesis, ol = window.__readcrewYerelSesOlay;
        const u = new SpeechSynthesisUtterance('Hello there friend');
        u.lang = 'en-US';
        u.onstart = () => k.push('start');
        u.onboundary = e => k.push('boundary:' + e.charIndex + ':' + e.name);
        u.onend = () => k.push('end');
        ss.speak(u);
        k.push('speaking=' + ss.speaking);
        ol({ no: 1, tur: 'start' });
        ol({ no: 1, tur: 'boundary', charIndex: 6, charLength: 5 });
        ol({ no: 1, tur: 'pause' });
        k.push('paused=' + ss.paused);
        ol({ no: 1, tur: 'resume' });
        ol({ no: 1, tur: 'end' });
        k.push('speaking=' + ss.speaking);
        const u2 = new SpeechSynthesisUtterance('Second'), u3 = new SpeechSynthesisUtterance('Third');
        u2.onerror = e => k.push('error2:' + e.error);
        u3.onerror = e => k.push('error3:' + e.error);
        ss.speak(u2); ss.speak(u3);
        ol({ no: 2, tur: 'start' });
        k.push('pending=' + ss.pending);
        ss.cancel();
        k.push('iptalSonrasi=' + ss.speaking);
        ol({ no: 2, tur: 'boundary', charIndex: 0 });
        ol({ no: 2, tur: 'error', hata: 'interrupted' });
        const u4 = new SpeechSynthesisUtterance('Fourth');
        u4.onend = () => k.push('end4');
        u4.onerror = e => k.push('error4:' + e.error);
        ss.speak(u4);
        ol({ no: 4, tur: 'start' });
        ss.cancel();
        ol({ no: 4, tur: 'end' });   // iOS durdurulan söz için "bitti" diyebiliyor
        window.__readcrewYerelSesAc(false);
        k.push('acik=' + window.__readcrewYerelSesAcik);
        return k;
        """
        let bitti = expectation(description: "senaryo")
        var sonuc: [String] = []
        web.callAsyncJavaScript(senaryo, arguments: [:], in: nil, in: .page) { r in
            if case .success(let deger) = r, let dizi = deger as? [String] { sonuc = dizi }
            bitti.fulfill()
        }
        wait(for: [bitti], timeout: 45)
        XCTAssertEqual(sonuc, ["speaking=true", "start", "boundary:6:word", "paused=true", "end", "speaking=false",
                               "pending=true", "error3:canceled", "iptalSonrasi=false", "error2:interrupted",
                               "error4:interrupted", "acik=false"])

        let mesajlar = expectation(description: "mesajlar")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { mesajlar.fulfill() }
        wait(for: [mesajlar], timeout: 5)
        let turler = dinleyici.mesajlar.compactMap { $0["tur"] as? String }
        XCTAssertEqual(turler, ["konus", "konus", "konus", "sustur", "konus", "sustur"])
        XCTAssertEqual(dinleyici.mesajlar.first?["metin"] as? String, "Hello there friend")
        XCTAssertEqual(dinleyici.mesajlar.first?["dil"] as? String, "en-US")
        XCTAssertEqual((dinleyici.mesajlar.first?["hiz"] as? NSNumber)?.doubleValue, 1)
        withExtendedLifetime(yukleme) {}
    }
}

/// Ana sohbet, 30 Ara: uygulamada Edge ve Gemini (<audio>) 1 cümlede duruyordu. WebKit'in sesi ile bizim oturum
/// birbirini kesiyordu; Medya her kesintide sayfaya "duraklat" gönderiyordu.
final class SesKesintisiTestleri: XCTestCase {
    func testOturumSecenekleri() {
        XCTAssertEqual(SesOturumu.secenekler(.web), [.mixWithOthers])   // WebKit'in sesini kesmesin, ondan kesilmesin
        XCTAssertEqual(SesOturumu.secenekler(.konusma), [])
        XCTAssertEqual(SesOturumu.secenekler(.yok), [])
    }

    func testKesintiKarari() {
        XCTAssertTrue(Medya.kesintiSayfayaGitsinMi(tur: .began, askida: false, caliyor: true, kaynak: .konusma))
        XCTAssertFalse(Medya.kesintiSayfayaGitsinMi(tur: .began, askida: false, caliyor: true, kaynak: .web))
        XCTAssertFalse(Medya.kesintiSayfayaGitsinMi(tur: .ended, askida: false, caliyor: true, kaynak: .konusma))
        XCTAssertFalse(Medya.kesintiSayfayaGitsinMi(tur: .began, askida: true, caliyor: true, kaynak: .konusma))
        XCTAssertFalse(Medya.kesintiSayfayaGitsinMi(tur: .began, askida: false, caliyor: false, kaynak: .konusma))
    }

    func testKesintiKomutu() {
        let kesinti = Medya.komutBetigi("kesinti")
        XCTAssertTrue(kesinti.contains("__readcrewKesintiTanir ? 'kesinti' : 'duraklat'"))
        XCTAssertTrue(Medya.komutBetigi("duraklat").contains("__readcrewMedyaKomutu(\"duraklat\")"))
    }

    func testBetikSesinCesidiniSoyler() {
        let b = SesUyarisi.betik
        XCTAssertTrue(b.contains("caliyor('ses')"))
        XCTAssertTrue(b.contains("caliyor('konusma')"))
        XCTAssertTrue(b.contains("yolla('caliyor|' + tur)"))
        XCTAssertFalse(b.contains("yolla('caliyor')"))
    }
}
