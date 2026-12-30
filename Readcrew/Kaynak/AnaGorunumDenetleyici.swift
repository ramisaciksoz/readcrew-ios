import os
import UIKit
import WebKit

/// Readcrew'un canlı sitesini (https://readcrew.app/oku) tam ekran açan WKWebView.
final class AnaGorunumDenetleyici: UIViewController {
    let denemeModu: DenemeModu?
    private(set) var webView: WKWebView!
    private let ilkAdres: URL
    private let kopru = Kopru()
    private let yerelSes = YerelSes()
    private let sesUyarisi = SesUyarisi()
    private let gelenDosya = GelenDosya()
    private let indirici = Indirici()
    private var hataEkrani: HataEkrani?
    private var yukleniyorEkrani: YukleniyorEkrani?
    private var temaGozlemcisi: NSKeyValueObservation?
    private var sonIstenenAdres: URL?
    private var acikYazi: Bool?
    private let gunluk = Logger(subsystem: Ayarlar.kimlik, category: "gorunum")

    init(ilkAdres: URL, denemeModu: DenemeModu?) {
        self.ilkAdres = ilkAdres
        self.denemeModu = denemeModu
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) kullanılmaz") }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        guard let acikYazi = acikYazi else { return .default }
        return acikYazi ? .lightContent : .darkContent
    }

    override func loadView() {
        let kok = UIView()
        kok.backgroundColor = Ayarlar.zemin
        view = kok
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        GeciciDosya.eskileriSil()
        kopru.sahip = self
        kopru.denemeModu = denemeModu != nil
        Bildirimler.paylasilan.gorunum = self
        Medya.paylasilan.sahip = self
        sesUyarisi.sahip = self
        yerelSes.sahip = self
        gelenDosya.sahip = self
        indirici.sahip = self
        webView = webGorunumuKur()
        yerelSes.webView = webView
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        temaGozlemcisi = webView.observe(\.themeColor, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.renkleriGuncelle() }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(onePlanaGeldi), name: UIApplication.willEnterForegroundNotification, object: nil)
        yukleniyorGoster()
        yukle(adres: ilkAdres)
    }

    private func webGorunumuKur() -> WKWebView {
        let ayar = WKWebViewConfiguration()
        ayar.websiteDataStore = .default()  // oturum, ayarlar ve telefona indirilen kitaplar kalıcı
        ayar.allowsInlineMediaPlayback = true
        ayar.mediaTypesRequiringUserActionForPlayback = []  // sesli dinlemede sıradaki cümle kendiliğinden çalar
        ayar.allowsAirPlayForMediaPlayback = true
        ayar.allowsPictureInPictureMediaPlayback = true
        ayar.preferences.javaScriptCanOpenWindowsAutomatically = true
        // Uygulama arkadayken (ekran kilitli, ses çalıyor) sayfa askıya alınmasın: iPhone motoruyla okurken sıradaki
        // cümleyi sayfa söyler (YerelSes); kabuktan gelen olaylar beklemesin.
        if #available(iOS 17.0, *) { ayar.preferences.inactiveSchedulingPolicy = .none }
        ayar.dataDetectorTypes = []
        ayar.limitsNavigationsToAppBoundDomains = true  // hizmet çalışanı (çevrimdışı okuma) bunu ister
        let varsayilanAd = ayar.applicationNameForUserAgent ?? ""
        ayar.applicationNameForUserAgent = varsayilanAd.isEmpty ? Ayarlar.kullaniciAraciEki : "\(varsayilanAd) \(Ayarlar.kullaniciAraciEki)"
        let icerik = ayar.userContentController
        icerik.addScriptMessageHandler(kopru, contentWorld: .page, name: Kopru.ad)
        let betik = Kopru.betik(simgeler: Simgeler.hepsi(), denemeModu: denemeModu != nil)
        icerik.addUserScript(WKUserScript(source: betik, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        icerik.addUserScript(WKUserScript(source: AnaGorunumDenetleyici.yakinlastirmaYok, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        icerik.add(yerelSes, contentWorld: .page, name: YerelSes.ad)  // deneme: telefonun sesi iPhone'un motoruyla
        icerik.addUserScript(WKUserScript(source: YerelSes.betik(), injectionTime: .atDocumentStart,
                                          forMainFrameOnly: true))  // (ses kancasından önce: kanca bunu da sarar)
        icerik.add(sesUyarisi, contentWorld: .page, name: SesUyarisi.ad)  // ses kapalıyken uyarı ve bekleme
        icerik.addUserScript(WKUserScript(source: SesUyarisi.betik, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        icerik.addUserScript(WKUserScript(source: GelenDosya.betik, injectionTime: .atDocumentStart, forMainFrameOnly: true))  // "Readcrew'da aç"

        let gorunum = WKWebView(frame: .zero, configuration: ayar)
        gorunum.navigationDelegate = self
        gorunum.uiDelegate = self
        gorunum.isOpaque = false
        gorunum.backgroundColor = Ayarlar.zemin
        gorunum.scrollView.backgroundColor = Ayarlar.zemin
        // underPageBackgroundColor verilmez: WebKit sayfanın kendi zeminini kullanır (theme-color'sız sayfalarda üst şerit)
        gorunum.allowsBackForwardNavigationGestures = false
        gorunum.allowsLinkPreview = false
        AnaGorunumDenetleyici.yakinlastirmayiKapat(gorunum.scrollView)
        gorunum.isInspectable = Ayarlar.incelenebilir || denemeModu != nil
        gorunum.accessibilityIdentifier = "readcrewWeb"
        return gorunum
    }

    /// Uygulamada iki parmakla yakınlaştırma (ve çift dokunarak büyütme) olmasın: sayfanın viewport'una
    /// maximum-scale=1, user-scalable=no eklenir, öbür değerleri (viewport-fit=cover…) kalır. Yazı boyu Readcrew'un
    /// kendi ayarından (Aa) büyütülür. WKWebView bu sınırlara uyar (ignoresViewportScaleLimits kapalı).
    static let yakinlastirmaYok = """
    (function () {
      var m = document.querySelector('meta[name="viewport"]');
      if (!m) {
        m = document.createElement('meta');
        m.name = 'viewport';
        m.content = 'width=device-width, initial-scale=1';
        (document.head || document.documentElement).appendChild(m);
      }
      var c = (m.getAttribute('content') || '').split(',').map(function (s) { return s.trim(); })
        .filter(function (s) { return s && !/^(maximum-scale|minimum-scale|user-scalable)\\s*=/i.test(s); });
      c.push('maximum-scale=1', 'user-scalable=no');
      m.setAttribute('content', c.join(', '));
    })();
    """

    /// Kabukta da: iki parmakla büyütme ve iki parmakla yana çekip bırakınca yerine oturma olmasın. WebKit sayfa
    /// değişince kaydırma görünümünü yeniden ayarlayabildiği için her sayfa açılışında yeniden uygulanır.
    static func yakinlastirmayiKapat(_ kaydirma: UIScrollView) {
        kaydirma.bouncesZoom = false
        kaydirma.alwaysBounceHorizontal = false
        kaydirma.pinchGestureRecognizer?.isEnabled = false
    }

    /// Yalnız deneme kipinde (ekran görüntüsü): ses bandını gösterir (bekliyor | uyari | cokKisik).
    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        // Döndürünce oynatıcının yeri değişir: ses bandı yeniden yerleşir.
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.sesUyarisi.boyutDegisti() }
    }

    func denemeSesBandi(_ ad: String, yer: String? = nil) {
        guard denemeModu != nil else { return }
        // "<bant>Cubuk": "Sesi aç"a basılmış hâli (ör. bekliyorCubuk).
        let cubuk = ad.hasSuffix("Cubuk")
        let tur = cubuk ? String(ad.dropLast(5)) : ad
        if tur == "sesayar" {
            // Tasarım soruları için gerçek ekran: Dinleme ayarları, Ses'te Telefon seçili (notu ve "Ses ayarlarını aç").
            // Seçim kaydedilmez, dinleme yeniden başlamaz (motoruSec değil: o telefonla okumaya başlardı).
            webView?.evaluateJavaScript("""
                try { O.motor = 'telefon'; } catch (e) {}
                try { yapragiAc(true); } catch (e) {}
                """, completionHandler: nil)
            return
        }
        if tur == "sesoner" {                                     // basit ses sayfası (ekran görüntüsü için)
            _ = ustteGoster(SesOneriSayfasi(ad: "Samantha", nasil: {}))
            return
        }
        if tur == "rehber" {                                      // iPhone'un sesi rehberi (ekran görüntüsü için)
            if TelefonSesi.sonKitapDili == nil { TelefonSesi.sonKitapDili = "en" }
            telefonSesiRehberi(zorla: true)
            return
        }
        let bant: SesUyarisi.Bant
        switch tur {
        case "oneri", "sesOnerisi": bant = .sesOnerisi
        case "uyari": bant = .uyari
        case "cokKisik", "cokkisik": bant = .cokKisik
        default: bant = .bekliyor
        }
        sesUyarisi.denemeGoster(bant, yer: yer.flatMap { SesUyarisi.Yer(rawValue: $0) }, cubuk: cubuk)
    }

    /// Başka uygulamadan "Readcrew'da aç" ile gelen kitap dosyası (EPUB, PDF, metin): Kitaplık'a eklenir.
    func dosyaAc(_ url: URL) {
        gelenDosya.ac(url)
    }

    func yukle(adres: URL) {
        hataEkraniniKaldir()
        sonIstenenAdres = adres
        webView.load(URLRequest(url: adres))
    }

    @objc private func onePlanaGeldi() {
        if hataEkrani != nil { yenidenDene() }
    }

    private func yenidenDene() {
        hataEkraniniKaldir()
        webView.load(URLRequest(url: sonIstenenAdres ?? ilkAdres))
    }

    /// Durum çubuğunun yazısı sayfanın rengine göre: theme-color, yoksa sayfanın kendi zemini.
    private func renkleriGuncelle() {
        let tema = webView.themeColor
        view.backgroundColor = tema ?? Ayarlar.zemin
        let renk = (tema ?? webView.underPageBackgroundColor ?? Ayarlar.zemin).resolvedColor(with: traitCollection)
        acikYazi = renk.parlaklik < 0.6
        setNeedsStatusBarAppearanceUpdate()
    }

    private func yukleniyorGoster() {
        let ekran = YukleniyorEkrani()
        ekran.frame = view.bounds
        ekran.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(ekran)
        yukleniyorEkrani = ekran
    }

    private func yukleniyorKaldir() {
        guard let ekran = yukleniyorEkrani else { return }
        yukleniyorEkrani = nil
        UIView.animate(withDuration: 0.25, animations: { ekran.alpha = 0 }, completion: { _ in ekran.removeFromSuperview() })
    }

    private func hataGoster() {
        yukleniyorKaldir()
        guard hataEkrani == nil else { return }
        let ekran = HataEkrani { [weak self] in self?.yenidenDene() }
        ekran.frame = view.bounds
        ekran.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(ekran)
        hataEkrani = ekran
    }

    private func hataEkraniniKaldir() {
        hataEkrani?.removeFromSuperview()
        hataEkrani = nil
    }

    func disaridaAc(_ url: URL, bitti: ((Bool) -> Void)? = nil) {
        gunluk.info("dışarıda açılıyor: \(url.absoluteString, privacy: .public)")
        if let deneme = denemeModu {
            deneme.kaydet(olay: "disarida", deger: url.absoluteString)
            bitti?(true)
            return
        }
        UIApplication.shared.open(url, options: [:]) { tamam in bitti?(tamam) }
    }

    func uyari(_ metin: String, tamam: (() -> Void)? = nil) {
        if let deneme = denemeModu {
            deneme.kaydet(olay: "uyari", deger: metin)
            tamam?()
            return
        }
        let uyari = UIAlertController(title: nil, message: metin, preferredStyle: .alert)
        uyari.addAction(UIAlertAction(title: Metin.sec(tr: "Tamam", en: "OK"), style: .default) { _ in tamam?() })
        if !ustteGoster(uyari) { tamam?() }
    }

    /// Sayfanın "Ses ayarlarını aç" düğmesi (köprü sesAyarlari): iPhone'un sesini güzelleştirme rehberi (TelefonSesi).
    func telefonSesiAyarlari() { telefonSesiRehberi() }

    /// Rehberi açar (öneri bandının "Nasıl?"ı da). Deneme kipinde yalnız kaydeder; zorla: ekran görüntüsü için açar.
    func telefonSesiRehberi(zorla: Bool = false) {
        let rehber = TelefonSesi.rehber(dil: Locale.preferredLanguages.first ?? "tr",
                                        anaSurum: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
                                        ipad: UIDevice.current.userInterfaceIdiom == .pad,
                                        kitapDili: TelefonSesi.sonKitapDili, okunanDil: TelefonSesi.sonOkunanDil)
        if let deneme = denemeModu, !zorla {
            deneme.kaydet(olay: "sesAyarlari", deger: rehber.baslik + " | " + rehber.adimlar.map(\.baslik).joined(separator: " › "))
            return
        }
        guard !(enUstteki() is SesRehberi) else { return }
        let dil = TelefonSesi.sonOkunanDil ?? TelefonSesi.sonKitapDili ?? "en"
        _ = ustteGoster(SesRehberi(rehber: rehber, sesDurumu: { bitti in
            // O dilde hiç ses yoksa kart bunu söyler (sayfadaki "⚠ Ses yok" uyarısı buraya getirir).
            YerelSes.sesBilgisi(dil: dil) { bilgi in bitti(AnaGorunumDenetleyici.sesDurumu(bilgi) ?? .yok(dil: dil)) }
        }))
    }

    static func sesDurumu(_ bilgi: [String: String]?) -> SesRehberi.SesDurumu? {
        guard let bilgi = bilgi, let ad = bilgi["ad"], let kalite = bilgi["kalite"].flatMap(YerelSes.Kalite.init(rawValue:)) else {
            return nil
        }
        return SesRehberi.SesDurumu(ad: ad, kalite: kalite, dil: bilgi["dil"] ?? "")
    }

    /// Sayfa Telefon seçilince ve "⚠ Basit ses" / "⚠ Ses yok" uyarısına basılınca sorar (ReadcrewUygulama.sesOner):
    /// okuyan ses basitse alttan sayfa açılır (Ramis'in seçimi, Soru 2 › B); o dilde hiç ses yoksa doğrudan indirme
    /// adımları (rehber; kartı "ses yok" der). Ses iyiyse bir şey olmaz. Açıldıysa true.
    func sesOner(dil: String, bitti: @escaping (Bool) -> Void) {
        if !dil.isEmpty {
            TelefonSesi.sonOkunanDil = dil
            TelefonSesi.sonKitapDili = String(dil.split(separator: "-").first ?? Substring(dil)).lowercased()
        }
        YerelSes.sesBilgisi(dil: dil) { [weak self] bilgi in
            guard let self = self else { return bitti(false) }
            let durum = AnaGorunumDenetleyici.sesDurumu(bilgi)
            guard AnaGorunumDenetleyici.oneriGerekir(durum, dil: dil) else { return bitti(false) }
            if let deneme = self.denemeModu {
                deneme.kaydet(olay: "sesOner", deger: "\(dil) \(durum?.ad ?? "-")")
                return bitti(false)
            }
            let ust = self.enUstteki()
            guard !(ust is SesOneriSayfasi), !(ust is SesRehberi) else { return bitti(false) }
            if let durum = durum {
                _ = self.ustteGoster(SesOneriSayfasi(ad: durum.ad, dil: durum.dil, nasil: { [weak self] in self?.telefonSesiRehberi() }))
            } else {
                self.telefonSesiRehberi()
            }
            bitti(true)
        }
    }

    /// Öneri gerekir mi: okuyan ses basitse ya da (dil bilinirken) o dilde hiç ses yoksa.
    static func oneriGerekir(_ durum: SesRehberi.SesDurumu?, dil: String) -> Bool {
        guard let durum = durum else { return !dil.isEmpty }
        return durum.kalite == .basit
    }

    func paylas(_ yol: URL, bitti: @escaping (Bool) -> Void) {
        if let deneme = denemeModu {
            deneme.kaydet(olay: "paylas", deger: yol.lastPathComponent)
            bitti(true)
            return
        }
        let pencere = UIActivityViewController(activityItems: [yol], applicationActivities: nil)
        var cagrildi = false
        pencere.completionWithItemsHandler = { _, tamam, _, _ in
            guard !cagrildi else { return }
            cagrildi = true
            bitti(tamam)
        }
        if let balon = pencere.popoverPresentationController {
            balon.sourceView = view
            balon.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            balon.permittedArrowDirections = []
        }
        if !ustteGoster(pencere) {
            cagrildi = true
            bitti(false)
        }
    }

    /// Google girişinin penceresini açacak en üstteki denetleyici.
    func enUstteki() -> UIViewController {
        var ust: UIViewController = self
        while let sunulan = ust.presentedViewController, !sunulan.isBeingDismissed { ust = sunulan }
        return ust
    }

    @discardableResult
    private func ustteGoster(_ denetleyici: UIViewController) -> Bool {
        let ust = enUstteki()
        guard ust.viewIfLoaded?.window != nil else { return false }
        ust.present(denetleyici, animated: true)
        return true
    }

    private func yuklemeHatasi(_ hata: Error) {
        let ns = hata as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        if ns.domain == "WebKitErrorDomain" && (ns.code == 102 || ns.code == 204) { return }  // indirmeye dönüşen ya da durdurulan yükleme
        gunluk.error("yükleme hatası: \(ns.domain, privacy: .public) \(ns.code)")
        denemeModu?.kaydet(olay: "yuklemeHatasi", deger: "\(ns.domain) \(ns.code)")
        hataGoster()
    }
}

extension AnaGorunumDenetleyici: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, preferences: WKWebpagePreferences, decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download, preferences)
            return
        }
        let yeniPencere = navigationAction.targetFrame == nil
        let anaCerceve = navigationAction.targetFrame?.isMainFrame ?? false
        let url = navigationAction.request.url
        switch YonlendirmeKarari.karar(url: url, anaCerceve: anaCerceve, yeniPencere: yeniPencere) {
        case .icerde:
            if anaCerceve, let url = url, let sema = url.scheme?.lowercased(), sema == "http" || sema == "https" { sonIstenenAdres = url }
            decisionHandler(.allow, preferences)
        case let .disarida(hedef):
            decisionHandler(.cancel, preferences)
            disaridaAc(hedef)
        case .engelle:
            decisionHandler(.cancel, preferences)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if !navigationResponse.canShowMIMEType {
            decisionHandler(.download)
            return
        }
        if let http = navigationResponse.response as? HTTPURLResponse,
           let ek = http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased(), ek.hasPrefix("attachment") {
            decisionHandler(.download)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = indirici
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = indirici
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        Medya.paylasilan.sayfaDegisti()  // eski sayfanın dinlemesi bitti: kilit ekranı kartı kalkar
        yerelSes.sayfaDegisti()  // iPhone motoru eski sayfanın cümlesini okumaya devam etmesin
        hataEkraniniKaldir()
        AnaGorunumDenetleyici.yakinlastirmayiKapat(webView.scrollView)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.yukleniyorKaldir() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        yukleniyorKaldir()
        hataEkraniniKaldir()
        renkleriGuncelle()
        AnaGorunumDenetleyici.yakinlastirmayiKapat(webView.scrollView)
        sesUyarisi.sayfaYuklendi()  // yeni sayfadaki ses betiğine kabuğun bildiği ses durumu
        gelenDosya.sayfaYuklendi()  // bekleyen "Readcrew'da aç" dosyası varsa şimdi
        denemeModu?.sayfaYuklendi(self)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        yuklemeHatasi(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        yuklemeHatasi(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        gunluk.error("içerik süreci kapandı; sayfa yeniden yükleniyor")
        Medya.paylasilan.sayfaDegisti()
        yerelSes.sayfaDegisti()
        denemeModu?.kaydet(olay: "surecKapandi", deger: sonIstenenAdres?.absoluteString ?? "")
        webView.load(URLRequest(url: sonIstenenAdres ?? ilkAdres))
    }
}

extension AnaGorunumDenetleyici: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, let sema = url.scheme?.lowercased(), sema == "http" || sema == "https" {
            disaridaAc(url)
        }
        return nil
    }

    // Mikrofon ve kamera: telefonun izni yeter; bizim sayfamız için WebKit ikinci kez sormasın.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(origin.protocol.lowercased() == "https" && Ayarlar.bizimAd(origin.host) ? .grant : .deny)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        uyari(message, tamam: completionHandler)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        if let deneme = denemeModu {
            deneme.kaydet(olay: "onay", deger: message)
            completionHandler(false)
            return
        }
        let uyari = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        uyari.addAction(UIAlertAction(title: Metin.sec(tr: "Vazgeç", en: "Cancel"), style: .cancel) { _ in completionHandler(false) })
        uyari.addAction(UIAlertAction(title: Metin.sec(tr: "Tamam", en: "OK"), style: .default) { _ in completionHandler(true) })
        if !ustteGoster(uyari) { completionHandler(false) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        if let deneme = denemeModu {
            deneme.kaydet(olay: "soru", deger: prompt)
            completionHandler(nil)
            return
        }
        let uyari = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        uyari.addTextField { alan in alan.text = defaultText }
        uyari.addAction(UIAlertAction(title: Metin.sec(tr: "Vazgeç", en: "Cancel"), style: .cancel) { _ in completionHandler(nil) })
        uyari.addAction(UIAlertAction(title: Metin.sec(tr: "Tamam", en: "OK"), style: .default) { [weak uyari] _ in
            completionHandler(uyari?.textFields?.first?.text ?? "")
        })
        if !ustteGoster(uyari) { completionHandler(nil) }
    }
}
