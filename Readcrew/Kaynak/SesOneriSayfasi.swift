import UIKit

/// Telefon seçilince okuyan ses basitse alttan açılan sayfa (Ramis'in seçimi, 30 Ara 2026: Soru 2 › B). Okuyan sesi ve
/// kalite sırasını gösterir (Yüksek Kaliteli › Geliştirilmiş › Basit); "Nasıl yapılır?" adımları (SesRehberi) açar,
/// "Sonra" kapatır. Sayfa açtırır: ReadcrewUygulama.sesOner(dil) (AnaGorunumDenetleyici.sesOner).
final class SesOneriSayfasi: UIViewController {
    private let ad: String
    private let dil: String
    private let nasil: () -> Void
    private let yigin = UIStackView()
    private var icerikYuksekligi: CGFloat = 600

    /// dil: okuyan sesin dili (en-GB gibi); lehçesi olağan değilse metin o lehçenin seslerini söyler.
    init(ad: String, dil: String = "", nasil: @escaping () -> Void) {
        self.ad = ad
        self.dil = dil
        self.nasil = nasil
        super.init(nibName: nil, bundle: nil)
        let ipad = UIDevice.current.userInterfaceIdiom == .pad
        modalPresentationStyle = ipad ? .formSheet : .pageSheet
        if let sayfa = sheetPresentationController {
            sayfa.prefersGrabberVisible = true
            sayfa.detents = [.custom(identifier: .init("icerik")) { [weak self] baglam in
                min(baglam.maximumDetentValue, self?.icerikYuksekligi ?? 600)
            }, .large()]
        }
        preferredContentSize = CGSize(width: 500, height: 640)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) kullanılmaz") }

    private static var cihaz: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    static func metinler(lehce: String? = nil) -> (baslik: String, aciklama: String, nasil: String, sonra: String, onerilen: String) {
        let ipad = UIDevice.current.userInterfaceIdiom == .pad
        let ayarlar = ipad ? "iPad'inin" : "telefonunun"
        let aciklama = lehce.map { l in
            Metin.sec(tr: "Daha doğal ses için \(ayarlar) ayarlarından \(l) sesleri arasından Yüksek Kaliteli bir ses seç; yoksa Geliştirilmiş olanı.",
                      en: "For a more natural voice, pick a Premium voice among the \(l) voices in your \(cihaz)'s settings, or else an Enhanced one.",
                      de: "Für eine natürlichere Stimme wähle in den Einstellungen deines \(cihaz) bei den Stimmen für \(l) eine Premium-Stimme, sonst eine erweiterte.")
        } ?? Metin.sec(tr: "Daha doğal ses için \(ayarlar) ayarlarından bu dilin Yüksek Kaliteli sesini seç; yoksa Geliştirilmiş olanı.",
                       en: "For a more natural voice, pick this language's Premium voice in your \(cihaz)'s settings, or else an Enhanced one.",
                       de: "Für eine natürlichere Stimme wähle in den Einstellungen deines \(cihaz) die Premium-Stimme dieser Sprache, sonst eine erweiterte.")
        return (Metin.sec(tr: "Okuyan ses basit", en: "The reading voice is basic", de: "Die Vorlesestimme ist einfach"),
                aciklama,
                Metin.sec(tr: "Nasıl yapılır?", en: "Show me how", de: "Wie geht das?"),
                Metin.sec(tr: "Sonra", en: "Later", de: "Später"),
                Metin.sec(tr: "önerilen", en: "recommended", de: "empfohlen"))
    }

    /// Kalite sırası: (kalite, renk, sağdaki açıklama).
    static var basamaklar: [(YerelSes.Kalite, UIColor, String)] {
        [(.yuksek, .systemGreen, Metin.sec(tr: "en doğal", en: "most natural", de: "am natürlichsten")),
         (.gelistirilmis, .systemYellow, Metin.sec(tr: "iyi", en: "good", de: "gut")),
         (.basit, .systemRed, Metin.sec(tr: "robot gibi · şu anki", en: "robotic · current", de: "roboterhaft · aktuell"))]
    }

    private static func yazi(_ stil: UIFont.TextStyle, kalin: Bool = false) -> UIFont {
        let temel = UIFont.preferredFont(forTextStyle: stil)
        guard kalin, let tanim = temel.fontDescriptor.withSymbolicTraits(.traitBold) else { return temel }
        return UIFont(descriptor: tanim, size: 0)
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
        view.accessibilityIdentifier = "sesOneri"
        let m = SesOneriSayfasi.metinler(lehce: TelefonSesi.lehceAdi(dil, arayuz: Metin.arayuz))

        let kaydir = UIScrollView()
        kaydir.alwaysBounceVertical = false
        kaydir.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(kaydir)
        yigin.axis = .vertical
        yigin.alignment = .fill
        yigin.spacing = 14
        yigin.translatesAutoresizingMaskIntoConstraints = false
        kaydir.addSubview(yigin)

        // Simge: turuncu daire içinde ses dalgası
        let daire = UIView()
        daire.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.2)
        daire.layer.cornerRadius = 30
        daire.translatesAutoresizingMaskIntoConstraints = false
        let dalga = UIImageView(image: UIImage(systemName: "waveform"))
        dalga.tintColor = .systemOrange
        dalga.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 26, weight: .semibold)
        dalga.translatesAutoresizingMaskIntoConstraints = false
        daire.addSubview(dalga)
        let simgeSatiri = UIView()
        simgeSatiri.addSubview(daire)
        NSLayoutConstraint.activate([
            daire.widthAnchor.constraint(equalToConstant: 60), daire.heightAnchor.constraint(equalToConstant: 60),
            daire.centerXAnchor.constraint(equalTo: simgeSatiri.centerXAnchor),
            daire.topAnchor.constraint(equalTo: simgeSatiri.topAnchor), daire.bottomAnchor.constraint(equalTo: simgeSatiri.bottomAnchor),
            dalga.centerXAnchor.constraint(equalTo: daire.centerXAnchor), dalga.centerYAnchor.constraint(equalTo: daire.centerYAnchor),
        ])

        let baslik = SesOneriSayfasi.etiket(m.baslik, SesOneriSayfasi.yazi(.title2, kalin: true), ortali: true)
        baslik.accessibilityTraits = .header

        // Rozet: ⚠ Samantha · Basit
        let rozet = UIStackView()
        rozet.axis = .horizontal
        rozet.spacing = 6
        rozet.alignment = .center
        rozet.isLayoutMarginsRelativeArrangement = true
        rozet.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        rozet.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.2)
        rozet.layer.cornerRadius = 15
        let ucgen = UIImageView(image: UIImage(systemName: "exclamationmark.triangle.fill"))
        ucgen.tintColor = .systemOrange
        ucgen.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .subheadline)
        let rozetYazi = SesOneriSayfasi.etiket(TelefonSesi.rozetYazisi(ad: ad, dil: dil, kalite: .basit),
                                               SesOneriSayfasi.yazi(.subheadline, kalin: true),
                                               renk: .systemOrange)
        rozetYazi.numberOfLines = 1
        rozet.addArrangedSubview(ucgen)
        rozet.addArrangedSubview(rozetYazi)
        rozet.accessibilityIdentifier = "sesOneriRozet"
        let rozetSatiri = UIView()
        rozet.translatesAutoresizingMaskIntoConstraints = false
        rozetSatiri.addSubview(rozet)
        NSLayoutConstraint.activate([
            rozet.centerXAnchor.constraint(equalTo: rozetSatiri.centerXAnchor),
            rozet.topAnchor.constraint(equalTo: rozetSatiri.topAnchor), rozet.bottomAnchor.constraint(equalTo: rozetSatiri.bottomAnchor),
            rozet.leadingAnchor.constraint(greaterThanOrEqualTo: rozetSatiri.leadingAnchor),
        ])

        let aciklama = SesOneriSayfasi.etiket(m.aciklama, SesOneriSayfasi.yazi(.body), renk: .secondaryLabel, ortali: true)

        // Kalite sırası
        let kart = UIStackView()
        kart.axis = .vertical
        kart.backgroundColor = .secondarySystemGroupedBackground
        kart.layer.cornerRadius = 14
        kart.layer.cornerCurve = .continuous
        kart.clipsToBounds = true
        for (i, (kalite, renk, sag)) in SesOneriSayfasi.basamaklar.enumerated() {
            kart.addArrangedSubview(basamak(kalite, renk: renk, sag: sag, onerilen: i == 0 ? m.onerilen : nil))
            if i < 2 {
                let cizgi = UIView()
                cizgi.backgroundColor = .separator
                cizgi.heightAnchor.constraint(equalToConstant: 1 / max(1, view.traitCollection.displayScale)).isActive = true
                kart.addArrangedSubview(cizgi)
            }
        }

        var ayar = UIButton.Configuration.filled()
        ayar.title = m.nasil
        ayar.cornerStyle = .capsule
        ayar.buttonSize = .large
        let nasilDugme = UIButton(configuration: ayar, primaryAction: UIAction { [weak self] _ in
            guard let self = self else { return }
            let nasil = self.nasil
            self.dismiss(animated: true) { nasil() }
        })
        nasilDugme.accessibilityIdentifier = "sesOneriNasil"
        var ayar2 = UIButton.Configuration.plain()
        ayar2.title = m.sonra
        let sonraDugme = UIButton(configuration: ayar2, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        sonraDugme.accessibilityIdentifier = "sesOneriSonra"

        for g in [simgeSatiri, baslik, rozetSatiri, aciklama, kart, nasilDugme, sonraDugme] as [UIView] { yigin.addArrangedSubview(g) }
        yigin.setCustomSpacing(12, after: simgeSatiri)
        yigin.setCustomSpacing(10, after: baslik)
        yigin.setCustomSpacing(18, after: aciklama)
        yigin.setCustomSpacing(20, after: kart)
        yigin.setCustomSpacing(4, after: nasilDugme)

        let icerik = kaydir.contentLayoutGuide, cerceve = kaydir.frameLayoutGuide
        NSLayoutConstraint.activate([
            kaydir.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            kaydir.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            kaydir.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            kaydir.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            yigin.topAnchor.constraint(equalTo: icerik.topAnchor, constant: 26),
            yigin.bottomAnchor.constraint(equalTo: icerik.bottomAnchor, constant: -16),
            yigin.leadingAnchor.constraint(equalTo: cerceve.leadingAnchor, constant: 20),
            yigin.trailingAnchor.constraint(equalTo: cerceve.trailingAnchor, constant: -20),
        ])
    }

    /// Sayfanın yüksekliği içeriğe göre (iPhone'da alttan; uzun yazı boyunda en çok tam ekran, kaydırılır).
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let gen = max(200, view.bounds.width - 40)
        let h = yigin.systemLayoutSizeFitting(CGSize(width: gen, height: UIView.layoutFittingCompressedSize.height),
                                               withHorizontalFittingPriority: .required,
                                               verticalFittingPriority: .fittingSizeLevel).height + 26 + 16 + view.safeAreaInsets.bottom
        guard abs(h - icerikYuksekligi) > 1 else { return }
        icerikYuksekligi = h
        sheetPresentationController?.animateChanges { self.sheetPresentationController?.invalidateDetents() }
    }

    private func basamak(_ kalite: YerelSes.Kalite, renk: UIColor, sag: String, onerilen: String?) -> UIView {
        let nokta = UIView()
        nokta.backgroundColor = renk
        nokta.layer.cornerRadius = 6
        nokta.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([nokta.widthAnchor.constraint(equalToConstant: 12), nokta.heightAnchor.constraint(equalToConstant: 12)])
        let ad = SesOneriSayfasi.etiket(YerelSes.kaliteAdi(kalite), SesOneriSayfasi.yazi(.body, kalin: true))
        ad.numberOfLines = 1
        let satir = UIStackView(arrangedSubviews: [nokta, ad])
        satir.axis = .horizontal
        satir.spacing = 12
        satir.alignment = .center
        if let onerilen = onerilen {
            let etiket = SesOneriSayfasi.etiket(onerilen, SesOneriSayfasi.yazi(.caption1, kalin: true), renk: .systemGreen)
            etiket.numberOfLines = 1
            let kap = UIView()
            kap.backgroundColor = UIColor.systemGreen.withAlphaComponent(0.2)
            kap.layer.cornerRadius = 9
            etiket.translatesAutoresizingMaskIntoConstraints = false
            kap.addSubview(etiket)
            NSLayoutConstraint.activate([
                etiket.leadingAnchor.constraint(equalTo: kap.leadingAnchor, constant: 8),
                etiket.trailingAnchor.constraint(equalTo: kap.trailingAnchor, constant: -8),
                etiket.topAnchor.constraint(equalTo: kap.topAnchor, constant: 2),
                etiket.bottomAnchor.constraint(equalTo: kap.bottomAnchor, constant: -2),
            ])
            satir.addArrangedSubview(kap)
        }
        let bosluk = UIView()
        bosluk.setContentHuggingPriority(.defaultLow, for: .horizontal)
        satir.addArrangedSubview(bosluk)
        let sagYazi = SesOneriSayfasi.etiket(sag, SesOneriSayfasi.yazi(.subheadline),
                                             renk: kalite == .basit ? .systemRed : .secondaryLabel)
        sagYazi.numberOfLines = 1
        sagYazi.setContentCompressionResistancePriority(.required, for: .horizontal)
        satir.addArrangedSubview(sagYazi)
        satir.isLayoutMarginsRelativeArrangement = true
        satir.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 13, leading: 16, bottom: 13, trailing: 16)
        return satir
    }
}
