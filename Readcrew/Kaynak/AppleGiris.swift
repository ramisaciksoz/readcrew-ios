import AuthenticationServices
import Foundation
import Security
import UIKit

/// Yerel Sign in with Apple. Sayfaya `{ id_token, nonce, ad?, code? }` döner; sayfa bunu POST /hesap/apple'a
/// `donus` olmadan gönderir. Sunucu jetondaki nonce'u gönderilenle birebir karşılaştırır: Apple'a verilen yazı aynen döner.
final class AppleGiris: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var denetleyici: ASAuthorizationController?
    private weak var pencere: UIWindow?
    private var nonce = ""
    private var bitti: ((KopruSonucu) -> Void)?

    /// 32 rastgele bayt, base64url (43 harf). Yalnız harf, rakam, - ve _.
    static func nonceUret() -> String {
        var bayt = [UInt8](repeating: 0, count: 32)
        if SecRandomCopyBytes(kSecRandomDefault, bayt.count, &bayt) != errSecSuccess {
            bayt = (0..<32).map { _ in UInt8.random(in: 0...255) }
        }
        return Data(bayt).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func cevap(kimlik: String, nonce: String, kod: String?, ad: String?) -> KopruSonucu {
        var alanlar = ["id_token": kimlik, "nonce": nonce]
        if let kod = kod, !kod.isEmpty { alanlar["code"] = kod }
        if let ad = ad?.trimmingCharacters(in: .whitespacesAndNewlines), !ad.isEmpty { alanlar["ad"] = ad }
        return .tamam(alanlar)
    }

    static func hata(_ hata: Error) -> KopruSonucu {
        let ns = hata as NSError
        if ns.domain == ASAuthorizationError.errorDomain, ns.code == ASAuthorizationError.Code.canceled.rawValue {
            return .hata("iptal")
        }
        return .hata("basarisiz", "\(ns.domain) \(ns.code)")
    }

    func baslat(pencere: UIWindow?, bitti: @escaping (KopruSonucu) -> Void) {
        guard denetleyici == nil else {
            bitti(.hata("basarisiz", "mesgul"))
            return
        }
        self.pencere = pencere
        self.bitti = bitti
        nonce = AppleGiris.nonceUret()
        let talep = ASAuthorizationAppleIDProvider().createRequest()
        talep.requestedScopes = [.fullName, .email]
        talep.nonce = nonce
        let yeni = ASAuthorizationController(authorizationRequests: [talep])
        yeni.delegate = self
        yeni.presentationContextProvider = self
        denetleyici = yeni
        yeni.performRequests()
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        if let pencere = pencere { return pencere }
        let sahne = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return sahne?.keyWindow ?? ASPresentationAnchor()
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let bilgi = authorization.credential as? ASAuthorizationAppleIDCredential,
              let kimlikVerisi = bilgi.identityToken, let kimlik = String(data: kimlikVerisi, encoding: .utf8), !kimlik.isEmpty else {
            bitir(.hata("basarisiz", "jeton-yok"))
            return
        }
        let kod = bilgi.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
        var ad: String?
        if let parcalar = bilgi.fullName {
            ad = PersonNameComponentsFormatter.localizedString(from: parcalar, style: .default, options: [])
        }
        bitir(AppleGiris.cevap(kimlik: kimlik, nonce: nonce, kod: kod, ad: ad))
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        bitir(AppleGiris.hata(error))
    }

    private func bitir(_ sonuc: KopruSonucu) {
        denetleyici = nil
        let geri = bitti
        bitti = nil
        geri?(sonuc)
    }
}
