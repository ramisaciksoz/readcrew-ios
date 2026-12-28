import FirebaseCore
import FirebaseMessaging
import os
import UIKit
import UserNotifications
import WebKit

/// Uygulamanın kendi bildirimleri (Firebase Cloud Messaging üzerinden APNs). Köprü Android'dekinin aynısı:
/// window.ReadcrewUygulama.bildirim › durum(), iste(), kapat(), ayarlar() (hepsi Promise); olay "readcrew-bildirim"
/// (detail.tur "fid" ya da "mesaj"). Kayıt yalnız kullanıcı açınca: FCM'in otomatik kaydı Info.plist'te kapalı başlar,
/// açınca açılır, kapatınca kapanır. Cihazın adresi FID (Firebase kurulum kimliği; eski "registration token" değil).
/// Açılış yavaşlamasın: Firebase'e bildirimler açıksa ilk kareden sonra, kapalıysa ancak iste() ile dokunulur.
final class Bildirimler: NSObject {
    static let paylasilan = Bildirimler()
    static let olayAdi = "readcrew-bildirim"
    static let kayitBeklemeSuresi: TimeInterval = 20  // FID bu sürede gelmezse "kayıt gecikti"; FID sonra olayla gelir
    static let durumBeklemeSuresi: TimeInterval = 4  // bildirim merkezi geç kalırsa durum() bilinen son durumu verir
    static let izinliYollar: Set<String> = ["/oku", "/"]  // dokunulan bildirim yalnız bunları açar (? ve # serbest)

    /// GoogleService-Info.plist depoda değil: bulut derlemede GitHub'daki gizli bilgiden yazılır
    /// (araclar/firebase-ayari.sh). Yoksa köprüde bildirim nesnesi olmaz, site de bildirim düğmesini göstermez.
    static var ayarDosyasi: String? { Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") }
    static var hazir: Bool { ayarDosyasi != nil }

    weak var gorunum: AnaGorunumDenetleyici?
    private let gunluk = Logger(subsystem: Ayarlar.kimlik, category: "bildirim")
    private let kayit = UserDefaults.standard
    private var yapilandirildi = false
    private var apnsJetonu: Data?
    private var apnsBekleyenler: [(Bool) -> Void] = []
    private var fidBekleyenler: [(String?) -> Void] = []
    private var bekleyenAdres: URL?  // görünüm kurulmadan dokunulan bildirimin adresi
    private var sahnedenAcilan: String?  // uygulamayı açan bildirim (adresi iki kez yüklenmesin)
    private var sonIzin: String?  // bildirim merkezinden son okunan izin

    private var acik: Bool {
        get { kayit.bool(forKey: "readcrewBildirimAcik") }
        set { kayit.set(newValue, forKey: "readcrewBildirimAcik") }
    }

    private var sonFid: String? {
        get { kayit.string(forKey: "readcrewBildirimFid") }
        set { kayit.set(newValue, forKey: "readcrewBildirimFid") }
    }

    // MARK: - Açılış ve APNs

    /// AppDelegate'in açılışında: bildirim merkezinin temsilcisi hemen kurulur (uygulamayı açan dokunuş kaçmasın).
    func acilista() {
        UNUserNotificationCenter.current().delegate = self
        guard acik, Bildirimler.hazir else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.yapilandir() else { return }
            UIApplication.shared.registerForRemoteNotifications()  // APNs adresi her açılışta tazelenir
        }
    }

    func apnsGeldi(_ jeton: Data) {
        apnsJetonu = jeton
        if yapilandirildi { Messaging.messaging().apnsToken = jeton }
        let bekleyenler = apnsBekleyenler
        apnsBekleyenler = []
        bekleyenler.forEach { $0(true) }
    }

    func apnsOlmadi(_ hata: Error) {
        gunluk.error("APNs kaydı olmadı: \(String(describing: hata), privacy: .public)")
        let bekleyenler = apnsBekleyenler
        apnsBekleyenler = []
        bekleyenler.forEach { $0(false) }
    }

    @discardableResult
    private func yapilandir() -> Bool {
        if yapilandirildi { return true }
        guard let yol = Bildirimler.ayarDosyasi, let secenekler = FirebaseOptions(contentsOfFile: yol) else {
            gunluk.error("Firebase ayar dosyası yok ya da okunamadı")
            return false
        }
        if FirebaseApp.app() == nil { FirebaseApp.configure(options: secenekler) }
        Messaging.messaging().delegate = self
        if let jeton = apnsJetonu { Messaging.messaging().apnsToken = jeton }
        yapilandirildi = true
        return true
    }

    private func apnsHazir(_ bitti: @escaping (Bool) -> Void) {
        if let jeton = apnsJetonu {
            Messaging.messaging().apnsToken = jeton
            bitti(true)
            return
        }
        apnsBekleyenler.append(bitti)
        UIApplication.shared.registerForRemoteNotifications()
    }

    // MARK: - Köprünün yöntemleri

    func durum(_ bitti: @escaping ([String: Any]) -> Void) {
        let cevap = TekCevap(bitti)
        UNUserNotificationCenter.current().getNotificationSettings { ayarlar in
            let izin = Bildirimler.izinAdi(ayarlar.authorizationStatus)
            DispatchQueue.main.async {
                self.sonIzin = izin
                cevap.ver(Bildirimler.durumSozlugu(izin: izin, acik: self.acik, fid: self.sonFid))
            }
        }
        // Bildirim merkezi geç kalırsa sayfa beklemesin (sitenin sınırı 10 sn): bilinen son durum gider.
        DispatchQueue.main.asyncAfter(deadline: .now() + Bildirimler.durumBeklemeSuresi) {
            guard cevap.bekliyor else { return }
            self.gunluk.error("bildirim ayarları zamanında okunamadı; bilinen son durum verildi")
            cevap.ver(Bildirimler.durumSozlugu(izin: self.sonIzin ?? "sorulmadi", acik: self.acik, fid: self.sonFid))
        }
    }

    /// Yalnız kullanıcı dokununca (site öyle çağırır): izni sorar, FCM'e kaydeder, FID'i bekler.
    func iste(_ bitti: @escaping ([String: Any]) -> Void) {
        guard Bildirimler.hazir else {
            bitti(["izin": "sorulmadi", "acik": false, "hata": "yapılandırma yok"])
            return
        }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { verildi, hata in
            if let hata = hata { self.gunluk.error("bildirim izni: \(String(describing: hata), privacy: .public)") }
            DispatchQueue.main.async {
                if verildi {
                    self.kaydol(bitti)
                } else {
                    self.durum(bitti)  // iOS bir kez reddedileni bir daha sormaz: reddedildi + kalici
                }
            }
        }
    }

    private func kaydol(_ bitti: @escaping ([String: Any]) -> Void) {
        guard yapilandir() else {
            bitti(["izin": "verildi", "acik": false, "hata": "yapılandırma yok"])
            return
        }
        acik = true
        Messaging.messaging().isAutoInitEnabled = true
        let cevap = TekCevap(bitti)
        let sonuc: (String?) -> [String: Any] = { hata in
            var s = Bildirimler.durumSozlugu(izin: "verildi", acik: self.acik, fid: self.sonFid)
            if let hata = hata { s["hata"] = hata }
            return s
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Bildirimler.kayitBeklemeSuresi) {
            cevap.ver(sonuc("kayıt gecikti"))
        }
        fidBekleyenler.append { fid in cevap.ver(sonuc(fid == nil ? "kayıt olmadı" : nil)) }
        apnsHazir { tamam in
            guard tamam else {
                cevap.ver(sonuc("kayıt olmadı"))
                return
            }
            Messaging.messaging().register { hata in
                guard let hata = hata else { return }  // FID temsilciye gelir (messaging(_:didReceiveRegistration:))
                DispatchQueue.main.async {
                    self.gunluk.error("FCM kaydı olmadı: \(String(describing: hata), privacy: .public)")
                    let bekleyenler = self.fidBekleyenler
                    self.fidBekleyenler = []
                    bekleyenler.forEach { $0(nil) }
                }
            }
        }
    }

    func kapat(_ bitti: @escaping (Bool) -> Void) {
        let oncedenAcik = acik
        acik = false
        sonFid = nil
        guard Bildirimler.hazir, oncedenAcik || yapilandirildi, yapilandir() else {
            bitti(true)
            return
        }
        Messaging.messaging().isAutoInitEnabled = false  // yoksa sonraki açılışta yeniden kaydolur
        Messaging.messaging().unregister { hata in
            DispatchQueue.main.async {
                if let hata = hata { self.gunluk.error("FCM kaydı kaldırılamadı: \(String(describing: hata), privacy: .public)") }
                bitti(hata == nil)
            }
        }
    }

    func ayarlar(_ bitti: @escaping (Bool) -> Void) {
        guard let adres = URL(string: UIApplication.openNotificationSettingsURLString) else {
            bitti(false)
            return
        }
        UIApplication.shared.open(adres, options: [:]) { bitti($0) }
    }

    // MARK: - Dokunulan bildirim

    /// Uygulamayı bir bildirime dokunuş açtıysa (sahne bağlanırken) açılacak adres.
    func sahneyleGelen(_ yanit: UNNotificationResponse?) -> URL? {
        guard let yanit = yanit, yanit.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let adres = Bildirimler.acilacakAdres(yanit.notification.request.content.userInfo) else { return nil }
        sahnedenAcilan = yanit.notification.request.identifier
        return adres
    }

    func bekleyenAdresiAl() -> URL? {
        defer { bekleyenAdres = nil }
        return bekleyenAdres
    }

    private func ac(_ adres: URL, kimlik: String) {
        if kimlik == sahnedenAcilan {
            sahnedenAcilan = nil
            return
        }
        if let gorunum = gorunum {
            gorunum.yukle(adres: adres)
        } else {
            bekleyenAdres = adres
        }
    }

    private func sayfayaGonder(_ ayrinti: [String: Any]) {
        guard let web = gorunum?.webView, Ayarlar.bizimMi(web.url) else { return }
        web.callAsyncJavaScript("window.dispatchEvent(new CustomEvent(ad, { detail: ayrinti }));",
                                arguments: ["ad": Bildirimler.olayAdi, "ayrinti": ayrinti], in: nil, in: .page) { _ in }
    }

    private func fidGeldi(_ fid: String?) {
        guard let fid = fid, !fid.isEmpty else { return }
        if acik { sonFid = fid }
        let bekleyenler = fidBekleyenler
        fidBekleyenler = []
        bekleyenler.forEach { $0(fid) }
        if acik { sayfayaGonder(["tur": "fid", "fid": fid]) }
    }

    // MARK: - Saf yardımcılar (birim testleri)

    static func izinAdi(_ durum: UNAuthorizationStatus) -> String {
        switch durum {
        case .authorized, .provisional, .ephemeral: return "verildi"
        case .denied: return "reddedildi"
        case .notDetermined: return "sorulmadi"
        @unknown default: return "sorulmadi"
        }
    }

    static func durumSozlugu(izin: String, acik: Bool, fid: String?) -> [String: Any] {
        let gercektenAcik = acik && izin == "verildi"
        var s: [String: Any] = ["izin": izin, "acik": gercektenAcik]
        if izin == "reddedildi" { s["kalici"] = true }  // iOS bir daha sormaz: "Telefonun ayarlarını aç"
        if gercektenAcik, let fid = fid, !fid.isEmpty { s["fid"] = fid }
        return s
    }

    /// Sunucunun verisi (baslik, metin, tur, url, kimlik, deneme); APNs'in ve Firebase'in kendi alanları çıkar.
    static func veriAlanlari(_ bilgi: [AnyHashable: Any]) -> [String: String] {
        var veri: [String: String] = [:]
        for (anahtar, deger) in bilgi {
            guard let ad = anahtar as? String, ad != "aps", !ad.hasPrefix("gcm."), !ad.hasPrefix("google.") else { continue }
            if let metin = deger as? String {
                veri[ad] = metin
            } else if let sayi = deger as? NSNumber {
                veri[ad] = sayi.stringValue
            }
        }
        return veri
    }

    static func mesajAyrintisi(_ bilgi: [AnyHashable: Any], baslik: String, metin: String) -> [String: Any] {
        let veri = veriAlanlari(bilgi)
        return ["tur": "mesaj", "baslik": veri["baslik"] ?? baslik, "metin": veri["metin"] ?? metin, "veri": veri]
    }

    /// Uygulama öndeyken bildirim gösterilmez (sayfa kendi bandını gösterir); deneme bildirimi gösterilir.
    static func ondeGosterilsinMi(_ bilgi: [AnyHashable: Any]) -> Bool {
        veriAlanlari(bilgi)["deneme"] == "1"
    }

    static func acilacakAdres(_ bilgi: [AnyHashable: Any]) -> URL? {
        guard let metin = veriAlanlari(bilgi)["url"] else { return nil }
        return siteIciAdres(metin)
    }

    /// Bildirimin adresi: site içi yol ("/oku?…") ya da bizim adımızla tam adres; yalnız /oku ve /.
    static func siteIciAdres(_ metin: String) -> URL? {
        let temiz = metin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !temiz.isEmpty, !temiz.hasPrefix("//") else { return nil }
        let adres = temiz.hasPrefix("/") ? URL(string: temiz, relativeTo: Ayarlar.baslangicAdresi)?.absoluteURL : URL(string: temiz)
        guard let url = adres, url.scheme?.lowercased() == "https", Ayarlar.bizimMi(url),
              url.user == nil, url.password == nil, url.port == nil else { return nil }
        let yol = url.path.isEmpty ? "/" : url.path
        return izinliYollar.contains(yol) ? url : nil
    }
}

/// iste()'nin cevabı bir kez gider (FID, hata ya da süre dolması: hangisi önce gelirse).
private final class TekCevap {
    private var bitti: (([String: Any]) -> Void)?

    init(_ bitti: @escaping ([String: Any]) -> Void) { self.bitti = bitti }

    var bekliyor: Bool { bitti != nil }

    func ver(_ sonuc: [String: Any]) {
        bitti?(sonuc)
        bitti = nil
    }
}

extension Bildirimler: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistration installationId: String?) {
        DispatchQueue.main.async { self.fidGeldi(installationId) }
    }

    func messaging(_ messaging: Messaging, didUnregister installationId: String) {
        gunluk.info("FCM kaydı kaldırıldı")
    }
}

extension Bildirimler: UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let icerik = notification.request.content
        let ayrinti = Bildirimler.mesajAyrintisi(icerik.userInfo, baslik: icerik.title, metin: icerik.body)
        DispatchQueue.main.async { self.sayfayaGonder(ayrinti) }
        completionHandler(Bildirimler.ondeGosterilsinMi(icerik.userInfo) ? [.banner, .list, .sound] : [])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let kimlik = response.notification.request.identifier
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let adres = Bildirimler.acilacakAdres(response.notification.request.content.userInfo) {
            DispatchQueue.main.async { self.ac(adres, kimlik: kimlik) }
        }
        completionHandler()
    }
}
