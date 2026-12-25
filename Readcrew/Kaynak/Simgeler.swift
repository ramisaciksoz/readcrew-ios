import UIKit

/// Giriş düğmelerinin resmi simgeleri; sayfa onları ReadcrewUygulama.simgeler'den alır (data: adresi, 18×18 çizilir).
/// Apple: SF Symbols'taki apple.logo, beyaz. Google: Google'ın kitaplığındaki "G" (GoogleSignIn_GoogleSignIn.bundle).
enum Simgeler {
    static let kenar: CGFloat = 18

    static func hepsi() -> [String: String] {
        var simgeler: [String: String] = [:]
        if let apple = apple() { simgeler["apple"] = apple }
        if let google = google() { simgeler["google"] = google }
        return simgeler
    }

    static func apple() -> String? {
        let ayar = UIImage.SymbolConfiguration(pointSize: kenar, weight: .semibold)
        guard let simge = UIImage(systemName: "apple.logo", withConfiguration: ayar)?.withTintColor(.white, renderingMode: .alwaysOriginal) else { return nil }
        let bicim = UIGraphicsImageRendererFormat()
        bicim.scale = 3
        bicim.opaque = false
        let resim = UIGraphicsImageRenderer(size: CGSize(width: kenar, height: kenar), format: bicim).image { _ in
            let boyut = simge.size
            guard boyut.width > 0, boyut.height > 0 else { return }
            let olcek = min(kenar / boyut.width, kenar / boyut.height)
            let gen = boyut.width * olcek, yuk = boyut.height * olcek
            simge.draw(in: CGRect(x: (kenar - gen) / 2, y: (kenar - yuk) / 2, width: gen, height: yuk))
        }
        return veriAdresi(resim.pngData())
    }

    static func google() -> String? {
        guard let yol = Bundle.main.path(forResource: "GoogleSignIn_GoogleSignIn", ofType: "bundle"), let paket = Bundle(path: yol) else { return nil }
        for ad in ["google@3x", "google@2x", "google"] {
            // Yeniden PNG'ye çevir: Xcode'un sıkıştırdığı PNG her yerde açılmayabilir.
            if let dosya = paket.path(forResource: ad, ofType: "png"), let resim = UIImage(contentsOfFile: dosya), let veri = resim.pngData() {
                return veriAdresi(veri)
            }
        }
        return nil
    }

    static func veriAdresi(_ veri: Data?) -> String? {
        guard let veri = veri, !veri.isEmpty else { return nil }
        return "data:image/png;base64," + veri.base64EncodedString()
    }
}
