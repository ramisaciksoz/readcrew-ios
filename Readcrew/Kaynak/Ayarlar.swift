import Foundation
import UIKit

enum Ayarlar {
    static let alanAdi = bilgi("ReadcrewAlanAdi").lowercased()  // project.yml › READCREW_ALAN_ADI
    static let baslangicYolu = "/oku"
    static let bizimAdlar: Set<String> = {
        let liste = Bundle.main.object(forInfoDictionaryKey: "WKAppBoundDomains") as? [String] ?? []
        return Set(liste.map { $0.lowercased() }.filter { !$0.isEmpty && !$0.contains("$(") }).union([alanAdi])
    }()  // Info.plist › WKAppBoundDomains: ana ad, www ve kapanana dek eski ad
    static let kimlik = Bundle.main.bundleIdentifier ?? "Readcrew"  // project.yml › READCREW_KIMLIK
    static let koyu = UIColor(red: 30 / 255, green: 30 / 255, blue: 46 / 255, alpha: 1)  // sitenin koyu temadaki rengi (#1E1E2E)
    static let acik = UIColor(red: 238 / 255, green: 241 / 255, blue: 244 / 255, alpha: 1)  // sitenin açık temadaki rengi (#EEF1F4)
    static let zemin = UIColor { $0.userInterfaceStyle == .dark ? koyu : acik }  // sayfa yüklenene dek (açılış ekranıyla aynı)
    static let mavi = UIColor(red: 11 / 255, green: 87 / 255, blue: 164 / 255, alpha: 1)  // simgenin mavisi (#0B57A4)

    static var baslangicAdresi: URL {
        var parca = URLComponents()
        parca.scheme = "https"
        parca.host = alanAdi
        parca.path = baslangicYolu
        guard let adres = parca.url else { preconditionFailure("Başlangıç adresi kurulamadı") }
        return adres
    }

    static var surum: String {
        let kisa = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let derleme = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        return "\(kisa).\(derleme)"
    }

    static var kullaniciAraciEki: String { "ReadcrewUygulama/\(surum) (ios)" }

    static var incelenebilir: Bool {
        let deger = Bundle.main.object(forInfoDictionaryKey: "ReadcrewIncelenebilir") as? String ?? "NO"
        return ["YES", "1", "TRUE"].contains(deger.uppercased())
    }

    /// Google Cloud'daki "iOS" türü istemcinin kimliği (Info.plist › GIDClientID); yoksa ya da bozuksa nil.
    static var googleIosIstemcisi: String? {
        let deger = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String ?? ""
        return GoogleGiris.istemciGecerliMi(deger) ? deger : nil
    }

    private static func bilgi(_ anahtar: String) -> String {
        guard let deger = Bundle.main.object(forInfoDictionaryKey: anahtar) as? String, !deger.isEmpty, !deger.contains("$(") else {
            preconditionFailure("Info.plist'te \(anahtar) yok; project.yml'e bak")
        }
        return deger
    }

    static func bizimMi(_ url: URL?) -> Bool {
        guard let host = url?.host else { return false }
        return bizimAd(host)
    }

    static func bizimAd(_ host: String) -> Bool { bizimAdlar.contains(host.lowercased()) }

    /// Site bağıyla (Universal Links) gelen adres: yalnız https ve bizim adlarımızdan biriyse uygulamada açılır.
    static func uygulamaAdresi(_ url: URL?) -> URL? {
        guard let url = url, url.scheme?.lowercased() == "https", bizimMi(url) else { return nil }
        return url
    }
}

enum Metin {
    static var turkceMi: Bool {
        (Locale.preferredLanguages.first ?? "tr").lowercased().hasPrefix("tr")
    }

    static var almancaMi: Bool {
        (Locale.preferredLanguages.first ?? "").lowercased().hasPrefix("de")
    }

    static func sec(tr: String, en: String) -> String { turkceMi ? tr : en }

    /// sec(tr:en:de:) hangi dili seçiyorsa onun kodu (dil ve bölge adlarını aynı dilde yazmak için).
    static var arayuz: String { turkceMi ? "tr" : (almancaMi ? "de" : "en") }

    /// Almancası verilmişse Almanca cihazda o (sitenin de Almanca arayüzü var); yoksa Türkçe ya da İngilizce.
    static func sec(tr: String, en: String, de: String) -> String { turkceMi ? tr : (almancaMi ? de : en) }
}

extension UIColor {
    var parlaklik: CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard getRed(&r, green: &g, blue: &b, alpha: &a) else { return 0 }
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }
}
