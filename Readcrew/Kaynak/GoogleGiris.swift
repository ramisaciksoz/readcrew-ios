import Foundation
import GoogleSignIn
import UIKit

/// Google ile giriş, Google'ın iOS kitaplığıyla (Google, WebView'ın içinden girişi engelliyor).
/// iOS istemcisi (GIDClientID) uygulamada; sunucunun web istemcisi sayfadan gelir (serverClientID).
/// Böylece jetonun aud'u web istemcisi olur ve POST /hesap/google bugünkü haliyle çalışır. Sayfaya `{ id_token }` döner.
final class GoogleGiris {
    static let hataAlani = kGIDSignInErrorDomain
    static let iptalKodu = GIDSignInError.canceled.rawValue
    private var suruyor = false

    static func istemciGecerliMi(_ kimlik: String) -> Bool {
        kimlik.range(of: #"^[0-9]{6,20}-[a-z0-9]{10,64}\.apps\.googleusercontent\.com$"#, options: .regularExpression) != nil
    }

    static func hata(_ hata: Error) -> KopruSonucu {
        let ns = hata as NSError
        if ns.domain == hataAlani, ns.code == iptalKodu {
            return .hata("iptal")
        }
        return .hata("basarisiz", "\(ns.domain) \(ns.code)")
    }

    func baslat(sunucuIstemcisi: String, sunan: UIViewController, bitti: @escaping (KopruSonucu) -> Void) {
        guard !suruyor else {
            bitti(.hata("basarisiz", "mesgul"))
            return
        }
        guard let ios = Ayarlar.googleIosIstemcisi else {
            bitti(.hata("basarisiz", "ios-istemcisi-yok"))
            return
        }
        guard GoogleGiris.istemciGecerliMi(sunucuIstemcisi) else {
            bitti(.hata("basarisiz", "istemci-gecersiz"))
            return
        }
        suruyor = true
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: ios, serverClientID: sunucuIstemcisi)
        GIDSignIn.sharedInstance.signIn(withPresenting: sunan) { [weak self] sonuc, hata in
            self?.suruyor = false
            if let hata = hata {
                bitti(GoogleGiris.hata(hata))
                return
            }
            guard let jeton = sonuc?.user.idToken?.tokenString, !jeton.isEmpty else {
                bitti(.hata("basarisiz", "jeton-yok"))
                return
            }
            // Oturumu sayfa tutar; Google'ın jetonları telefonda saklanmasın.
            GIDSignIn.sharedInstance.signOut()
            bitti(.tamam(["id_token": jeton]))
        }
    }
}
