import UIKit

final class HataEkrani: UIView {
    private let yenidenDene: () -> Void

    init(yenidenDene: @escaping () -> Void) {
        self.yenidenDene = yenidenDene
        super.init(frame: .zero)
        backgroundColor = Ayarlar.koyu
        accessibilityIdentifier = "hataEkrani"

        let baslik = UILabel()
        baslik.text = Metin.sec(tr: "Bağlanılamadı", en: "Can't connect")
        baslik.font = UIFont.systemFont(ofSize: 24, weight: .bold)
        baslik.textColor = .white
        baslik.textAlignment = .center

        let aciklama = UILabel()
        aciklama.text = Metin.sec(tr: "İnternet bağlantını kontrol edip yeniden dene.", en: "Check your internet connection and try again.")
        aciklama.font = UIFont.preferredFont(forTextStyle: .body)
        aciklama.adjustsFontForContentSizeCategory = true
        aciklama.textColor = UIColor.white.withAlphaComponent(0.75)
        aciklama.textAlignment = .center
        aciklama.numberOfLines = 0

        var ayar = UIButton.Configuration.filled()
        ayar.title = Metin.sec(tr: "Yeniden dene", en: "Try again")
        ayar.baseBackgroundColor = Ayarlar.mavi
        ayar.baseForegroundColor = .white
        ayar.cornerStyle = .capsule
        ayar.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 28, bottom: 12, trailing: 28)
        let dugme = UIButton(configuration: ayar, primaryAction: UIAction { [weak self] _ in self?.yenidenDene() })
        dugme.accessibilityIdentifier = "yenidenDene"

        let yigin = UIStackView(arrangedSubviews: [baslik, aciklama, dugme])
        yigin.axis = .vertical
        yigin.alignment = .center
        yigin.spacing = 16
        yigin.translatesAutoresizingMaskIntoConstraints = false
        addSubview(yigin)
        NSLayoutConstraint.activate([
            yigin.centerXAnchor.constraint(equalTo: safeAreaLayoutGuide.centerXAnchor),
            yigin.centerYAnchor.constraint(equalTo: safeAreaLayoutGuide.centerYAnchor),
            yigin.leadingAnchor.constraint(greaterThanOrEqualTo: safeAreaLayoutGuide.leadingAnchor, constant: 24),
            yigin.trailingAnchor.constraint(lessThanOrEqualTo: safeAreaLayoutGuide.trailingAnchor, constant: -24),
            aciklama.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) kullanılmaz") }
}

final class YukleniyorEkrani: UIView {
    init() {
        super.init(frame: .zero)
        backgroundColor = Ayarlar.koyu
        isUserInteractionEnabled = false
        let resim = UIImageView(image: UIImage(named: "LaunchLogo"))
        resim.contentMode = .scaleAspectFit
        resim.translatesAutoresizingMaskIntoConstraints = false
        let donen = UIActivityIndicatorView(style: .medium)
        donen.color = UIColor.white.withAlphaComponent(0.7)
        donen.startAnimating()
        donen.translatesAutoresizingMaskIntoConstraints = false
        addSubview(resim)
        addSubview(donen)
        NSLayoutConstraint.activate([
            resim.centerXAnchor.constraint(equalTo: centerXAnchor),
            resim.centerYAnchor.constraint(equalTo: centerYAnchor),
            resim.widthAnchor.constraint(equalToConstant: 120),
            resim.heightAnchor.constraint(equalToConstant: 120),
            donen.centerXAnchor.constraint(equalTo: centerXAnchor),
            donen.topAnchor.constraint(equalTo: resim.bottomAnchor, constant: 28),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) kullanılmaz") }
}
