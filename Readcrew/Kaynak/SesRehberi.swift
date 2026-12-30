import UIKit

/// iPhone'un okuma sesini güzelleştirme rehberi (TelefonSesi.rehber): sayfanın "Ses ayarlarını aç" düğmesi ve
/// "Ses robot gibi mi?" bandının "Nasıl?" düğmesi açar. Adımlar Ayarlar'ın satırlarına benzer: renkli kare simge, ad ve
/// sağda ›. Uygulama Ayarlar'ın o sayfasını açamadığı için (TelefonSesi) yalnız yolu gösterir; "Anladım" kapatır.
final class SesRehberi: UIViewController {
    /// Deneme: Telefon seçeneği hangi motorla okusun (YerelSes). sesAdi: iPhone motorunun okuyacağı sesi bulup verir
    /// (bulunamazsa nil; arka kuyrukta bulunur, sonra ana iş parçacığında).
    struct Motor {
        let yerel: Bool
        let sesAdi: (@escaping (String?) -> Void) -> Void
        let degisti: (Bool) -> Void
    }

    private let rehber: TelefonSesi.Rehber
    private let motor: Motor?

    init(rehber: TelefonSesi.Rehber, motor: Motor? = nil) {
        self.rehber = rehber
        self.motor = motor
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
        if let motor = motor { gorunumler.append(motorKarti(motor)) }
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

    /// Deneme anahtarı: "Sayfanın sesi | iPhone motoru". Seçilince hemen geçerli (o an okunan susar).
    private func motorKarti(_ motor: Motor) -> UIView {
        let baslik = SesRehberi.etiket(Metin.sec(tr: "Deneme · okuma motoru", en: "Test · reading engine",
                                                 de: "Test · Vorlese-Engine"), SesRehberi.yazi(.headline))
        let aciklama = SesRehberi.etiket(Metin.sec(
            tr: "Telefon seçeneği hangisiyle okusun? Aynı cümleyi ikisiyle dinleyip karşılaştır.",
            en: "Which one should the Phone option read with? Listen to the same sentence with both.",
            de: "Womit soll die Option Telefon lesen? Hör dir denselben Satz mit beiden an."),
            SesRehberi.yazi(.subheadline), renk: .secondaryLabel)
        let cihaz = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        let cihazda = cihaz == "iPad" ? "iPad'de" : "iPhone'da"
        let secim = UISegmentedControl(items: [
            Metin.sec(tr: "Sayfanın sesi", en: "Web voice", de: "Web-Stimme"),
            Metin.sec(tr: "\(cihaz) motoru", en: "\(cihaz) engine", de: "\(cihaz)-Engine"),
        ])
        secim.selectedSegmentIndex = motor.yerel ? 1 : 0
        secim.accessibilityIdentifier = "sesMotoru"
        let ses = SesRehberi.etiket(Metin.sec(tr: "\(cihaz) motorunun sesi aranıyor…", en: "Finding the \(cihaz) engine's voice…",
                                              de: "Stimme der \(cihaz)-Engine wird gesucht …"),
                                    SesRehberi.yazi(.footnote), renk: .secondaryLabel)
        ses.accessibilityIdentifier = "sesMotoruSesi"
        ses.isHidden = !motor.yerel
        motor.sesAdi { [weak ses] ad in
            guard let ses = ses else { return }
            if let ad = ad {
                ses.text = Metin.sec(tr: "\(cihaz) motoru bu sesle okur: ", en: "The \(cihaz) engine reads with: ",
                                     de: "Die \(cihaz)-Engine liest mit: ") + ad
            } else {
                ses.text = Metin.sec(tr: "Bu dilde \(cihazda) ses bulunamadı.", en: "No voice for this language on this \(cihaz).",
                                     de: "Keine Stimme für diese Sprache auf diesem \(cihaz).")
            }
        }
        secim.addAction(UIAction { [weak secim, weak ses] _ in
            let yerel = secim?.selectedSegmentIndex == 1
            ses?.isHidden = !yerel
            motor.degisti(yerel)
        }, for: .valueChanged)

        let yigin = UIStackView(arrangedSubviews: [baslik, aciklama, secim, ses])
        yigin.axis = .vertical
        yigin.spacing = 8
        yigin.setCustomSpacing(12, after: aciklama)
        yigin.isLayoutMarginsRelativeArrangement = true
        yigin.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14)
        yigin.backgroundColor = .secondarySystemGroupedBackground
        yigin.layer.cornerRadius = 14
        yigin.layer.cornerCurve = .continuous
        yigin.layer.borderWidth = 2
        yigin.layer.borderColor = UIColor.systemOrange.cgColor
        return yigin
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
