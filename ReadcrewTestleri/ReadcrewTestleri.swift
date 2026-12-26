import AuthenticationServices
import UIKit
import WebKit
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
        for yontem in ["googleGiris", "appleGiris", "disAc", "bildirimJetonu", "simgeler", "window.webkit.messageHandlers.readcrew"] {
            XCTAssertTrue(betik.contains(yontem), yontem)
        }
        XCTAssertTrue(betik.contains("{\"apple\":\"data:image/png;base64,AAAA\"}"))
        XCTAssertFalse(betik.contains("_dene"))
        XCTAssertTrue(Kopru.betik(simgeler: [:], denemeModu: true).contains("_dene"))
        XCTAssertTrue(betik.contains("ReadcrewUygulama"))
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
