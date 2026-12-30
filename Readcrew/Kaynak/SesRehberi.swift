import UIKit

/// iPhone'un okuma sesini güzelleştirme rehberi (TelefonSesi.rehber): sayfanın "Ses ayarlarını aç" düğmesi ve
/// "Ses robot gibi mi?" bandının "Nasıl?" düğmesi açar. Adımlar Ayarlar'ın satırlarına benzer: renkli kare simge, ad ve
/// sağda ›. Uygulama Ayarlar'ın o sayfasını açamadığı için (TelefonSesi) yalnız yolu gösterir; "Anladım" kapatır.
final class SesRehberi: UIViewController {
    /// Okuyan ses (rehberin en üstünde): basitse turuncu uyarı, iyiyse yeşil ✓ (Ramis, 30 Ara 2026; deneme anahtarının
    /// yerine). sesDurumu sesi arka kuyrukta bulur; Ayarlar'dan dönünce (YerelSes.seslerDegisti) yeniden sorulur.
    struct SesDurumu: Equatable {
        let ad: String
        let kalite: YerelSes.Kalite
        var dil: String = ""   // okuyan sesin dili (en-GB gibi); lehçesi olağan değilse metin o lehçeyi söyler

        /// O dilde telefonda hiç ses yok (sayfadaki uyarı "⚠ Ses yok"): kart indirmeyi söyler.
        static func yok(dil: String) -> SesDurumu { SesDurumu(ad: "", kalite: .basit, dil: dil) }
        var sesYok: Bool { ad.isEmpty }
    }

    private let rehber: TelefonSesi.Rehber
    private let sesDurumu: ((@escaping (SesDurumu?) -> Void) -> Void)?
    private let durumKarti = UIStackView()
    private let durumSimge = UIImageView()
    private let durumBaslik = UILabel()
    private let durumAciklama = UILabel()

    init(rehber: TelefonSesi.Rehber, sesDurumu: ((@escaping (SesDurumu?) -> Void) -> Void)? = nil) {
        self.rehber = rehber
        self.sesDurumu = sesDurumu
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = UIDevice.current.userInterfaceIdiom == .pad ? .formSheet : .pageSheet
        if let sayfa = sheetPresentationController {
            sayfa.detents = [.large()]
            sayfa.prefersGrabberVisible = true
        }
        preferredContentSize = CGSize(width: 560, height: 780)   // iPad'de (formSheet) adımların çoğu görünsün
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) kullanılmaz") }

    static func renk(_ ad: String) -> UIColor {
        switch ad {
        case "mavi": return .systemBlue
        case "mor": return .systemPurple
        case "yesil": return .systemGreen
        case "turuncu": return .systemOrange
        default: return .systemGray
        }
    }

    private static func yazi(_ stil: UIFont.TextStyle, kalin: Bool = false) -> UIFont {
        let temel = UIFont.preferredFont(forTextStyle: stil)
        guard kalin, let kalinTanim = temel.fontDescriptor.withSymbolicTraits(.traitBold) else { return temel }
        return UIFont(descriptor: kalinTanim, size: 0)
    }

    private static func etiket(_ metin: String, _ yazi: UIFont, renk: UIColor = .label, ortali: Bool = false) -> UILabel {
        let e = UILabel()
        e.text = metin
        e.font = yazi
        e.textColor = renk
        e.numberOfLines = 0
        e.adjustsFontForContentSizeCategory = true
        if ortali { e.textAlignment = .center }
        return e
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        view.accessibilityIdentifier = "sesRehberi"

        let kaydir = UIScrollView()
        kaydir.alwaysBounceVertical = true
        kaydir.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(kaydir)

        let yigin = UIStackView()
        yigin.axis = .vertical
        yigin.spacing = 14
        yigin.translatesAutoresizingMaskIntoConstraints = false
        kaydir.addSubview(yigin)

        let simge = UIImageView(image: UIImage(systemName: "waveform.circle.fill"))
        simge.tintColor = .systemBlue
        simge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 48, weight: .semibold)
        simge.contentMode = .center
        simge.isAccessibilityElement = false

        let baslik = SesRehberi.etiket(rehber.baslik, SesRehberi.yazi(.title2, kalin: true), ortali: true)
        baslik.accessibilityTraits = .header
        let giris = SesRehberi.etiket(rehber.giris, SesRehberi.yazi(.body), renk: .secondaryLabel, ortali: true)

        let kart = UIStackView()
        kart.axis = .vertical
        kart.backgroundColor = .secondarySystemGroupedBackground
        kart.layer.cornerRadius = 14
        kart.layer.cornerCurve = .continuous
        kart.clipsToBounds = true
        for (i, adim) in rehber.adimlar.enumerated() {
            kart.addArrangedSubview(satir(no: i + 1, adim))
            if i < rehber.adimlar.count - 1 { kart.addArrangedSubview(ayirac()) }
        }

        let not = SesRehberi.etiket(rehber.not, SesRehberi.yazi(.footnote), renk: .secondaryLabel, ortali: true)

        var ayar = UIButton.Configuration.filled()
        ayar.title = rehber.kapat
        ayar.cornerStyle = .large
        ayar.buttonSize = .large
        let kapat = UIButton(configuration: ayar, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        kapat.accessibilityIdentifier = "sesRehberiKapat"

        var gorunumler: [UIView] = [simge, baslik, giris]
        if sesDurumu != nil {
            durumKartiniKur()
            gorunumler.append(durumKarti)
        }
        gorunumler += [kart, not]
        for gorunum in gorunumler { yigin.addArrangedSubview(gorunum) }
        yigin.setCustomSpacing(6, after: simge)
        yigin.setCustomSpacing(8, after: baslik)
        yigin.setCustomSpacing(20, after: giris)

        // "Anladım" altta sabit (adımlar uzun: kaydırmadan da görünsün).
        let alt = UIView()
        alt.backgroundColor = .systemGroupedBackground
        alt.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(alt)
        let cizgi = UIView()
        cizgi.backgroundColor = .separator
        cizgi.translatesAutoresizingMaskIntoConstraints = false
        alt.addSubview(cizgi)
        kapat.translatesAutoresizingMaskIntoConstraints = false
        alt.addSubview(kapat)

        let icerik = kaydir.contentLayoutGuide, cerceve = kaydir.frameLayoutGuide
        NSLayoutConstraint.activate([
            kaydir.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            kaydir.bottomAnchor.constraint(equalTo: alt.topAnchor),
            kaydir.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            kaydir.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            yigin.topAnchor.constraint(equalTo: icerik.topAnchor, constant: 26),
            yigin.bottomAnchor.constraint(equalTo: icerik.bottomAnchor, constant: -18),
            yigin.leadingAnchor.constraint(equalTo: cerceve.leadingAnchor, constant: 20),
            yigin.trailingAnchor.constraint(equalTo: cerceve.trailingAnchor, constant: -20),
            alt.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            alt.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            alt.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            cizgi.topAnchor.constraint(equalTo: alt.topAnchor),
            cizgi.leadingAnchor.constraint(equalTo: alt.leadingAnchor),
            cizgi.trailingAnchor.constraint(equalTo: alt.trailingAnchor),
            cizgi.heightAnchor.constraint(equalToConstant: 1 / max(1, view.traitCollection.displayScale)),
            kapat.topAnchor.constraint(equalTo: alt.topAnchor, constant: 12),
            kapat.leadingAnchor.constraint(equalTo: alt.leadingAnchor, constant: 20),
            kapat.trailingAnchor.constraint(equalTo: alt.trailingAnchor, constant: -20),
            kapat.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10),
            kapat.heightAnchor.constraint(greaterThanOrEqualToConstant: 50),
        ])
    }

    static func durumMetni(_ durum: SesDurumu) -> (baslik: String, aciklama: String) {
        if durum.sesYok {
            let dil = TelefonSesi.dilAdi(durum.dil.isEmpty ? "en" : durum.dil, arayuz: Metin.arayuz)
            let cihaz = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
            return (Metin.sec(tr: "\(dil) için \(cihaz == "iPad" ? "iPad'inde" : "telefonunda") ses yok",
                              en: "No \(dil) voice on your \(cihaz)", de: "Keine Stimme für \(dil) auf deinem \(cihaz)"),
                    Metin.sec(tr: "Aşağıdaki adımlarla bu dilin bir sesini indir; en doğalı Yüksek Kaliteli olanı. İnince burada görürsün.",
                              en: "Use the steps below to download a voice for this language; Premium ones sound most natural. Then you'll see it here.",
                              de: "Lade mit den Schritten unten eine Stimme für diese Sprache; Premium klingt am natürlichsten. Dann siehst du sie hier."))
        }
        if durum.kalite == .basit {
            // Ad ve aksan, sayfadaki rozetle aynı ("Daniel · İngiliz").
            let kim = ([durum.ad] + [TelefonSesi.aksanAdi(durum.dil, arayuz: Metin.arayuz)].compactMap { $0 }).joined(separator: " · ")
            let baslik = Metin.sec(tr: "Şu an okuyan ses basit: \(kim)", en: "The reading voice is basic: \(kim)",
                                   de: "Die Vorlesestimme ist einfach: \(kim)")
            if let lehce = TelefonSesi.lehceAdi(durum.dil, arayuz: Metin.arayuz) {
                return (baslik, Metin.sec(
                    tr: "Aşağıdaki adımlarla \(lehce) sesleri arasından Yüksek Kaliteli bir ses seç; yoksa Geliştirilmiş olanı. Seçince burada yeşil ✓ görürsün.",
                    en: "Use the steps below to pick a Premium voice among the \(lehce) voices, or else an Enhanced one. Then you'll see a green ✓ here.",
                    de: "Wähle mit den Schritten unten bei den Stimmen für \(lehce) eine Premium-Stimme, sonst eine erweiterte. Dann siehst du hier ein grünes ✓."))
            }
            return (baslik,
                    Metin.sec(tr: "Aşağıdaki adımlarla bu dilin Yüksek Kaliteli sesini seç; yoksa Geliştirilmiş olanı. Seçince burada yeşil ✓ görürsün.",
                              en: "Use the steps below to pick this language's Premium voice, or else an Enhanced one. Then you'll see a green ✓ here.",
                              de: "Wähle mit den Schritten unten die Premium-Stimme dieser Sprache, sonst eine erweiterte. Dann siehst du hier ein grünes ✓."))
        }
        let ad = TelefonSesi.rozetYazisi(ad: durum.ad, dil: durum.dil, kalite: durum.kalite)
        return (Metin.sec(tr: "Okuyan ses: \(ad)", en: "Reading voice: \(ad)", de: "Vorlesestimme: \(ad)"),
                Metin.sec(tr: "Güzel, bu dilde iyi bir ses okuyor.", en: "Nice, a good voice reads this language.",
                          de: "Gut, eine gute Stimme liest diese Sprache."))
    }

    private func durumKartiniKur() {
        durumSimge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .title3)
        durumSimge.setContentHuggingPriority(.required, for: .horizontal)
        durumBaslik.font = SesRehberi.yazi(.headline)
        durumBaslik.numberOfLines = 0
        durumBaslik.adjustsFontForContentSizeCategory = true
        durumAciklama.font = SesRehberi.yazi(.subheadline)
        durumAciklama.textColor = .secondaryLabel
        durumAciklama.numberOfLines = 0
        durumAciklama.adjustsFontForContentSizeCategory = true
        let yazilar = UIStackView(arrangedSubviews: [durumBaslik, durumAciklama])
        yazilar.axis = .vertical
        yazilar.spacing = 4
        durumKarti.axis = .horizontal
        durumKarti.alignment = .top
        durumKarti.spacing = 10
        durumKarti.addArrangedSubview(durumSimge)
        durumKarti.addArrangedSubview(yazilar)
        durumKarti.isLayoutMarginsRelativeArrangement = true
        durumKarti.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14)
        durumKarti.layer.cornerRadius = 14
        durumKarti.layer.cornerCurve = .continuous
        durumKarti.layer.borderWidth = 2
        durumKarti.accessibilityIdentifier = "sesDurumu"
        durumKarti.isHidden = true
        NotificationCenter.default.addObserver(self, selector: #selector(durumuSor), name: YerelSes.seslerDegisti, object: nil)
        durumuSor()
    }

    @objc private func durumuSor() {
        sesDurumu?({ [weak self] durum in self?.durumuYaz(durum) })
    }

    func durumuYaz(_ durum: SesDurumu?) {
        guard let durum = durum else { durumKarti.isHidden = true; return }
        let renk: UIColor = durum.kalite == .basit ? .systemOrange : .systemGreen
        let m = SesRehberi.durumMetni(durum)
        durumSimge.image = UIImage(systemName: durum.kalite == .basit ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
        durumSimge.tintColor = renk
        durumBaslik.text = m.baslik
        durumAciklama.text = m.aciklama
        durumKarti.backgroundColor = renk.withAlphaComponent(0.12)
        durumKarti.layer.borderColor = renk.cgColor
        durumKarti.isHidden = false
    }

    /// Ayarlar'daki gibi bir satır: sıra numarası, renkli kare simge, ad (ve açıklama), sağda ›.
    private func satir(no: Int, _ adim: TelefonSesi.Adim) -> UIView {
        let numara = UILabel()
        numara.text = "\(no)"
        numara.font = .monospacedDigitSystemFont(ofSize: 13, weight: .bold)
        numara.textColor = .white
        numara.textAlignment = .center
        numara.backgroundColor = .systemBlue
        numara.layer.cornerRadius = 11
        numara.clipsToBounds = true
        numara.isAccessibilityElement = false

        let kare = UIView()
        kare.backgroundColor = SesRehberi.renk(adim.renk)
        kare.layer.cornerRadius = 7
        kare.layer.cornerCurve = .continuous
        let simge = UIImageView(image: UIImage(systemName: adim.simge))
        simge.tintColor = .white
        simge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        simge.contentMode = .center
        simge.translatesAutoresizingMaskIntoConstraints = false
        kare.addSubview(simge)

        let ad = SesRehberi.etiket(adim.baslik, SesRehberi.yazi(.body, kalin: true))
        let yazilar = UIStackView(arrangedSubviews: [ad])
        yazilar.axis = .vertical
        yazilar.spacing = 2
        if !adim.aciklama.isEmpty {
            yazilar.addArrangedSubview(SesRehberi.etiket(adim.aciklama, SesRehberi.yazi(.subheadline), renk: .secondaryLabel))
        }

        let satir = UIStackView(arrangedSubviews: [numara, kare, yazilar])
        satir.axis = .horizontal
        satir.alignment = .center
        satir.spacing = 12
        if adim.ok {
            let ok = UIImageView(image: UIImage(systemName: "chevron.right"))
            ok.tintColor = .tertiaryLabel
            ok.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
            ok.setContentHuggingPriority(.required, for: .horizontal)
            satir.addArrangedSubview(ok)
        }
        satir.isLayoutMarginsRelativeArrangement = true
        satir.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14)
        satir.isAccessibilityElement = true
        satir.accessibilityLabel = "\(no). \(adim.baslik)" + (adim.aciklama.isEmpty ? "" : ". \(adim.aciklama)")

        NSLayoutConstraint.activate([
            numara.widthAnchor.constraint(equalToConstant: 22),
            numara.heightAnchor.constraint(equalToConstant: 22),
            kare.widthAnchor.constraint(equalToConstant: 30),
            kare.heightAnchor.constraint(equalToConstant: 30),
            simge.centerXAnchor.constraint(equalTo: kare.centerXAnchor),
            simge.centerYAnchor.constraint(equalTo: kare.centerYAnchor),
        ])
        yazilar.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return satir
    }

    private func ayirac() -> UIView {
        let kap = UIView()
        let cizgi = UIView()
        cizgi.backgroundColor = .separator
        cizgi.translatesAutoresizingMaskIntoConstraints = false
        kap.addSubview(cizgi)
        NSLayoutConstraint.activate([
            kap.heightAnchor.constraint(equalToConstant: 1 / max(1, view.traitCollection.displayScale)),
            cizgi.topAnchor.constraint(equalTo: kap.topAnchor),
            cizgi.bottomAnchor.constraint(equalTo: kap.bottomAnchor),
            cizgi.leadingAnchor.constraint(equalTo: kap.leadingAnchor, constant: 92),  // simgenin hizasından (Ayarlar gibi)
            cizgi.trailingAnchor.constraint(equalTo: kap.trailingAnchor),
        ])
        return kap
    }
}
