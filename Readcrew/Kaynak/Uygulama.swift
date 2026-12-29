import GoogleSignIn
import UIKit
import UserNotifications

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        SesOturumu.hazirla()
        Bildirimler.paylasilan.acilista()
        return true
    }

    // Bildirimler (Firebase'in yöntem değiştirmesi kapalı: Info.plist › FirebaseAppDelegateProxyEnabled = NO).
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Bildirimler.paylasilan.apnsGeldi(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Bildirimler.paylasilan.apnsOlmadi(error)
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let ayar = UISceneConfiguration(name: "Default", sessionRole: connectingSceneSession.role)
        ayar.delegateClass = SceneDelegate.self
        return ayar
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var ana: AnaGorunumDenetleyici?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let sahne = scene as? UIWindowScene else { return }
        let deneme = DenemeModu.argumanlardan()
        var ilk = Ayarlar.baslangicAdresi
        let baglanti = connectionOptions.userActivities.first { $0.activityType == NSUserActivityTypeBrowsingWeb }
        if let adres = Ayarlar.uygulamaAdresi(baglanti?.webpageURL) { ilk = adres }
        // Uygulamayı bir bildirime dokunuş açtıysa onun adresi (yalnız /oku ve /).
        if let adres = Bildirimler.paylasilan.sahneyleGelen(connectionOptions.notificationResponse) ?? Bildirimler.paylasilan.bekleyenAdresiAl() {
            ilk = adres
        }
        if let yol = deneme?.yol, let adres = URL(string: yol, relativeTo: Ayarlar.baslangicAdresi)?.absoluteURL { ilk = adres }
        let denetleyici = AnaGorunumDenetleyici(ilkAdres: ilk, denemeModu: deneme)
        let pencere = UIWindow(windowScene: sahne)
        pencere.rootViewController = denetleyici
        pencere.makeKeyAndVisible()
        window = pencere
        ana = denetleyici
        baglantilariAc(connectionOptions.urlContexts)
    }

    // Site bağı (Universal Links): davet ve grup bağlantıları (/oku?davet=KOD, /oku?grup=KOD) uygulamada açılır.
    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb, let adres = Ayarlar.uygulamaAdresi(userActivity.webpageURL) else { return }
        ana?.yukle(adres: adres)
    }

    // Google girişinin dönüşü (com.googleusercontent.apps.… şeması) ve "Readcrew'da aç" ile gelen dosyalar.
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        baglantilariAc(URLContexts)
    }

    private func baglantilariAc(_ baglamlar: Set<UIOpenURLContext>) {
        for baglam in baglamlar {
            if baglam.url.isFileURL {
                ana?.dosyaAc(baglam.url)
            } else {
                _ = GIDSignIn.sharedInstance.handle(baglam.url)
            }
        }
    }
}
