import AVFoundation
import os
import UIKit
import WebKit

/// Telefonun sesi tamamen kısıkken sayfa bir şey çalmaya başlarsa (dinleme, kelime sesi, sesli mesaj, cihazın
/// konuşması) üstte kısa bir bant çıkar: "Sesin kapalı. Dinlemek için yandaki ses tuşuyla sesi aç." Ses açılınca,
/// dokununca ya da birkaç saniye sonra kaybolur. Sitede değişiklik gerekmez: sayfanın çalma çağrılarını kabuğun
/// kendi küçük betiği haber verir (HTMLMediaElement.play, speechSynthesis.speak). Sessiz düğmesi sorun değil:
/// ses oturumu .playback (SesOturumu), yani yalnız ses seviyesi sıfırken uyarılır.
final class SesUyarisi: NSObject, WKScriptMessageHandler {
    static let ad = "readcrewSes"
    static let bekleme: TimeInterval = 0.4  // çalma başladıktan sonra seviyeye bakılır (ses oturumu o an etkin)
    static let gorunmeSuresi: TimeInterval = 4.5
    static let tekrarAraligi: TimeInterval = 15  // ses hâlâ kapalıysa bant en çok bu kadar sürede bir çıkar

    weak var sahip: AnaGorunumDenetleyici?
    private var bant: SesBandi?
    private var sonGosterim: Date?
    private var seviyeGozlemcisi: NSKeyValueObservation?
    private let gunluk = Logger(subsystem: Ayarlar.kimlik, category: "ses")

    /// Sayfanın betiklerinden önce (yalnız ana çerçevede) çalışır. Sessiz "kilit açma" sesi (kısa data: WAV),
    /// sessize alınmış (muted) ya da sesi 0 olan çalar haber verilmez.
    static let betik = """
    (function () {
      var kanal = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(ad);
      if (!kanal || window.__readcrewSesKancasi) return;
      Object.defineProperty(window, '__readcrewSesKancasi', { value: true });
      var son = 0;
      var bildir = function () {
        var simdi = Date.now();
        if (simdi - son < 1000) return;
        son = simdi;
        try { kanal.postMessage('caliyor'); } catch (e) {}
      };
      var M = window.HTMLMediaElement && window.HTMLMediaElement.prototype;
      if (M && typeof M.play === 'function') {
        var oynat = M.play;
        M.play = function () {
          try {
            var k = String(this.src || this.currentSrc || '');
            var hazirlik = /^data:audio\\//i.test(k) && k.length < 4096;
            if (!this.muted && this.volume > 0 && !hazirlik) bildir();
          } catch (e) {}
          return oynat.apply(this, arguments);
        };
      }
      var S = window.speechSynthesis && Object.getPrototypeOf(window.speechSynthesis);
      if (S && typeof S.speak === 'function') {
        var konus = S.speak;
        S.speak = function (u) {
          try { if (!u || u.volume !== 0) bildir(); } catch (e) {}
          return konus.apply(this, arguments);
        };
      }
    })();
    """

    static func kapaliMi(_ seviye: Float) -> Bool { seviye <= 0.001 }

    static func gosterilsinMi(simdi: Date, sonGosterim: Date?, bantAcik: Bool) -> Bool {
        if bantAcik { return false }
        guard let son = sonGosterim else { return true }
        return simdi.timeIntervalSince(son) >= tekrarAraligi
    }

    static var metin: (baslik: String, aciklama: String) {
        (Metin.sec(tr: "Sesin kapalı", en: "Your volume is off"),
         Metin.sec(tr: "Dinlemek için yandaki ses tuşuyla sesi aç.", en: "Use the volume buttons to turn it up and listen."))
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let koken = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame, koken.protocol.lowercased() == "https", Ayarlar.bizimAd(koken.host),
              message.body as? String == "caliyor" else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + SesUyarisi.bekleme) { [weak self] in self?.denetle() }
    }

    private func denetle() {
        let oturum = AVAudioSession.sharedInstance()
        guard SesUyarisi.kapaliMi(oturum.outputVolume) else { return }
        guard SesUyarisi.gosterilsinMi(simdi: Date(), sonGosterim: sonGosterim, bantAcik: bant != nil) else { return }
        sonGosterim = Date()
        gunluk.info("ses kapalıyken çalma: bant gösterildi")
        if let deneme = sahip?.denemeModu {
            deneme.kaydet(olay: "sesKapali", deger: "bant")
        }
        goster()
        seviyeGozlemcisi = oturum.observe(\.outputVolume, options: [.new]) { [weak self] _, degisim in
            guard let yeni = degisim.newValue, !SesUyarisi.kapaliMi(yeni) else { return }
            DispatchQueue.main.async { self?.gizle() }
        }
    }

    private func goster() {
        guard let kok = sahip?.view else { return }
        let yazi = SesUyarisi.metin
        let bant = SesBandi(baslik: yazi.baslik, aciklama: yazi.aciklama) { [weak self] in self?.gizle() }
        bant.translatesAutoresizingMaskIntoConstraints = false
        kok.addSubview(bant)
        NSLayoutConstraint.activate([
            bant.topAnchor.constraint(equalTo: kok.safeAreaLayoutGuide.topAnchor, constant: 10),
            bant.centerXAnchor.constraint(equalTo: kok.centerXAnchor),
            bant.leadingAnchor.constraint(greaterThanOrEqualTo: kok.leadingAnchor, constant: 16),
            bant.trailingAnchor.constraint(lessThanOrEqualTo: kok.trailingAnchor, constant: -16),
            bant.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
        ])
        self.bant = bant
        bant.alpha = 0
        bant.transform = CGAffineTransform(translationX: 0, y: -24)
        UIView.animate(withDuration: 0.25) {
            bant.alpha = 1
            bant.transform = .identity
        }
        UIAccessibility.post(notification: .announcement, argument: "\(yazi.baslik). \(yazi.aciklama)")
        DispatchQueue.main.asyncAfter(deadline: .now() + SesUyarisi.gorunmeSuresi) { [weak self, weak bant] in
            guard let self = self, let bant = bant, self.bant === bant else { return }
            self.gizle()
        }
    }

    private func gizle() {
        seviyeGozlemcisi = nil
        guard let bant = bant else { return }
        self.bant = nil
        UIView.animate(withDuration: 0.25, animations: {
            bant.alpha = 0
            bant.transform = CGAffineTransform(translationX: 0, y: -24)
        }, completion: { _ in bant.removeFromSuperview() })
    }
}

/// Üstte çıkan kısa bant (sistemin bulanık zemini, ses kapalı simgesi, iki satır yazı); dokununca kapanır.
final class SesBandi: UIView {
    private let kapat: () -> Void

    init(baslik: String, aciklama: String, kapat: @escaping () -> Void) {
        self.kapat = kapat
        super.init(frame: .zero)
        accessibilityIdentifier = "sesBandi"
        isAccessibilityElement = true
        accessibilityLabel = "\(baslik). \(aciklama)"
        layer.cornerRadius = 18
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 4)

        let zemin = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        zemin.layer.cornerRadius = 18
        zemin.clipsToBounds = true
        zemin.translatesAutoresizingMaskIntoConstraints = false
        addSubview(zemin)

        let simge = UIImageView(image: UIImage(systemName: "speaker.slash.fill"))
        simge.tintColor = Ayarlar.mavi
        simge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        simge.setContentHuggingPriority(.required, for: .horizontal)

        let ust = UILabel()
        ust.text = baslik
        ust.font = UIFont.preferredFont(forTextStyle: .headline)
        ust.adjustsFontForContentSizeCategory = true
        ust.textColor = .label
        ust.numberOfLines = 0

        let alt = UILabel()
        alt.text = aciklama
        alt.font = UIFont.preferredFont(forTextStyle: .subheadline)
        alt.adjustsFontForContentSizeCategory = true
        alt.textColor = .secondaryLabel
        alt.numberOfLines = 0

        let yazilar = UIStackView(arrangedSubviews: [ust, alt])
        yazilar.axis = .vertical
        yazilar.spacing = 2
        let yigin = UIStackView(arrangedSubviews: [simge, yazilar])
        yigin.axis = .horizontal
        yigin.alignment = .center
        yigin.spacing = 12
        yigin.translatesAutoresizingMaskIntoConstraints = false
        zemin.contentView.addSubview(yigin)

        NSLayoutConstraint.activate([
            zemin.topAnchor.constraint(equalTo: topAnchor),
            zemin.bottomAnchor.constraint(equalTo: bottomAnchor),
            zemin.leadingAnchor.constraint(equalTo: leadingAnchor),
            zemin.trailingAnchor.constraint(equalTo: trailingAnchor),
            yigin.topAnchor.constraint(equalTo: zemin.contentView.topAnchor, constant: 12),
            yigin.bottomAnchor.constraint(equalTo: zemin.contentView.bottomAnchor, constant: -12),
            yigin.leadingAnchor.constraint(equalTo: zemin.contentView.leadingAnchor, constant: 16),
            yigin.trailingAnchor.constraint(equalTo: zemin.contentView.trailingAnchor, constant: -18),
        ])
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dokunuldu)))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) kullanılmaz") }

    @objc private func dokunuldu() { kapat() }
}
