import AVFoundation
import Foundation

/// Ses'te "Telefon" seçiliyken sayfanın "Ses ayarlarını aç" düğmesi (köprü `sesAyarlari`; Android'de telefonun konuşma
/// ayarlarını açar; Ramis 30 Ara 2026: "telefon ayarlarına git gibi bişi"). iPhone'da bir uygulama Ayarlar'ın ses
/// sayfasını açamaz: UIApplication.openSettingsURLString yalnız uygulamanın kendi sayfasını açar (Ramis denedi: yalnız
/// "Hücresel Veri" çıkıyor, alakasız); AccessibilitySettings.openSettings(for:) yalnız birkaç sayfayı açıyor (Aralık
/// 2026: Personal Voice, AssistiveTouch, altyazı stili, Dwell vb.; Oku ve Seslendir yok); App-Prefs: adresleri iOS 18'den
/// beri o sayfaya gitmiyor, iOS 26'da Ayarlar › Uygulamalar'a düşüyor ve App Store kural 2.5.1'e aykırı.
/// Bu yüzden düğme adım adım bir rehber açar (SesRehberi) ve sesi güzelleştirmeyi güçlü biçimde önerir (Ramis: "şiddetle
/// tavsiye edip yönlendirelim"). Ramis denedi: oradaki ses değişince Readcrew'un Telefon okuması da değişiyor.
/// Telefonun sesiyle okuma başlayınca o dilde iPhone'da indirilmiş kaliteli ses (Gelişmiş ya da Premium) yoksa
/// SesUyarisi "Ses robot gibi mi?" bandını bir kez gösterir (düğmesi bu rehberi açar).
/// Yollar Apple'ın kılavuzundan (30 Ara 2026, tr/en/de): iOS 26'dan beri Oku ve Seslendir (Read & Speak, Lesen &
/// Sprechen); öncesinde Seslendirilen İçerik (Spoken Content, Gesprochene Inhalte). Ayarlar'ın dili cihazın dili olduğu
/// için metin de cihazın dilinde (Metin.sec gibi): Türkçe, Almanca, öbürlerinde İngilizce.
enum TelefonSesi {
    struct Adim: Equatable {
        let simge: String   // SF Symbol
        let renk: String    // gri, mavi, mor, yesil, turuncu (SesRehberi renge çevirir)
        let baslik: String
        let aciklama: String
        let ok: Bool        // Ayarlar'daki gibi sağda ›
    }

    struct Rehber: Equatable {
        let baslik: String
        let giris: String
        let adimlar: [Adim]
        let not: String
        let kapat: String
    }

    /// Sayfanın telefonun sesiyle son okuttuğu dil ("en", "de"…; SesUyarisi yazar). Rehberin 5. adımı onu söyler.
    static var sonKitapDili: String?
    /// Okunan dilin tamamı (ör. en-US): okuyan sesi bulmak için (YerelSes.sesBilgisi).
    static var sonOkunanDil: String?

    private enum Dil { case tr, de, en }

    private static func dil(_ kod: String) -> Dil {
        let d = kod.lowercased()
        return d.hasPrefix("tr") ? .tr : (d.hasPrefix("de") ? .de : .en)
    }

    /// Ayarlar'daki yol, cihazın dilinde.
    static func yol(dil kod: String, anaSurum: Int) -> [String] {
        let yeni = anaSurum >= 26
        switch dil(kod) {
        case .tr: return ["Ayarlar", "Erişilebilirlik", yeni ? "Oku ve Seslendir" : "Seslendirilen İçerik", "Sesler"]
        case .de: return ["Einstellungen", "Bedienungshilfen", yeni ? "Lesen & Sprechen" : "Gesprochene Inhalte", "Stimmen"]
        case .en: return ["Settings", "Accessibility", yeni ? "Read & Speak" : "Spoken Content", "Voices"]
        }
    }

    /// Dilin adı arayüzün dilinde ("en" → İngilizce / English / Englisch), baş harfi büyük.
    static func dilAdi(_ kod: String, arayuz: String) -> String {
        let yerel = Locale(identifier: arayuz)
        let kok = String(kod.split(separator: "-").first ?? Substring(kod)).lowercased()
        guard let ad = yerel.localizedString(forLanguageCode: kok), !ad.isEmpty else { return kod }
        return ad.prefix(1).uppercased(with: yerel) + ad.dropFirst()
    }

    /// Okunan dilin lehçesi, dilin olağan bölgesinden başkaysa (en-GB, fr-CA, pt-PT gibi) arayüzün dilinde adı:
    /// "İngilizce (Birleşik Krallık)". Olağan bölgeyse (en-US, tr-TR) ya da bölge yoksa nil: metinler değişmez.
    /// Telefon'da sayfa aksanı lang'la seçer (en-GB) ve o bölgenin sesiyle okunur (YerelSes.sec): kaliteli sesi de
    /// Ayarlar'da o lehçenin sesleri arasından seçmek gerekir.
    static func lehceAdi(_ kod: String, arayuz: String) -> String? {
        let parcalar = kod.replacingOccurrences(of: "_", with: "-").split(separator: "-").map(String.init)
        guard parcalar.count >= 2, let bolge = parcalar.last?.uppercased(), bolge.count == 2, bolge.allSatisfy(\.isLetter)
        else { return nil }
        let kok = parcalar[0].lowercased()
        let olagan = Locale.Language(identifier: kok).maximalIdentifier.split(separator: "-").last.map { $0.uppercased() }
        guard bolge != olagan else { return nil }
        let yerel = Locale(identifier: arayuz)
        guard let ad = yerel.localizedString(forIdentifier: "\(kok)_\(bolge)"), !ad.isEmpty else { return nil }
        return ad.prefix(1).uppercased(with: yerel) + ad.dropFirst()
    }

    /// Sayfadaki "Okuyan ses" rozetiyle aynı aksan adı (sayfanın Aa'daki okunuş aksanları): yalnız İngilizcede,
    /// en-US → Amerikan, en-GB → İngiliz. Başka dil ya da bölgede nil (rozet de aksan yazmaz).
    static func aksanAdi(_ kod: String, arayuz: String) -> String? {
        let tr = arayuz.lowercased().hasPrefix("tr"), de = arayuz.lowercased().hasPrefix("de")
        switch kod.replacingOccurrences(of: "_", with: "-").lowercased() {
        case "en-us": return tr ? "Amerikan" : (de ? "Amerikanisch" : "American")
        case "en-gb": return tr ? "İngiliz" : (de ? "Britisch" : "British")
        default: return nil
        }
    }

    /// Rozet yazısı, sayfadakiyle aynı: "Daniel · İngiliz · Basit" (aksan yalnız İngilizcede).
    static func rozetYazisi(ad: String, dil: String, kalite: YerelSes.Kalite) -> String {
        ([ad] + [aksanAdi(dil, arayuz: Metin.arayuz)].compactMap { $0 } + [YerelSes.kaliteAdi(kalite)]).joined(separator: " · ")
    }

    /// okunanDil: Telefon'un son okuduğu lang (en-GB gibi); lehçesi olağan değilse 6. adım o lehçenin seslerini söyler.
    static func rehber(dil kod: String, anaSurum: Int, ipad: Bool, kitapDili: String?, okunanDil: String? = nil) -> Rehber {
        let y = yol(dil: kod, anaSurum: anaSurum)
        let kitap = kitapDili.map { String($0.split(separator: "-").first ?? Substring($0)).lowercased() }
        let ingilizce = kitap == nil || kitap == "en"
        let lehce: (String) -> String? = { arayuz in okunanDil.flatMap { lehceAdi($0, arayuz: arayuz) } }
        let cihaz = ipad ? "iPad" : "iPhone"
        switch dil(kod) {
        case .tr:
            let ornek = lehce("tr").map { " (\($0) seslerinde)" } ?? (ingilizce ? " (İngilizcede ör. Ava, Zoe)" : "")
            let iyelik = ipad ? "iPad'in" : "iPhone'un"
            return Rehber(
                baslik: "\(iyelik) sesini güzelleştir",
                giris: "Telefon seçeneği \(iyelik) kendi sesiyle okur. İlk gelen ses basittir, robot gibi gelir. Birkaç "
                    + "dakikada çok daha doğal bir ses indirebilirsin; kesinlikle öneririz.",
                adimlar: [
                    Adim(simge: "gearshape.fill", renk: "gri", baslik: "Ayarlar'ı aç",
                         aciklama: "Ana ekrandaki Ayarlar uygulaması", ok: true),
                    Adim(simge: "accessibility", renk: "mavi", baslik: y[1], aciklama: "", ok: true),
                    Adim(simge: "text.bubble.fill", renk: "mavi", baslik: y[2], aciklama: "", ok: true),
                    Adim(simge: "waveform", renk: "mor", baslik: y[3], aciklama: "", ok: true),
                    Adim(simge: "globe", renk: "yesil", baslik: kitap.map { dilAdi($0, arayuz: kod) } ?? "Kitabın dili",
                         aciklama: kitap == nil ? "Ör. İngilizce" : "Okuduğun kitabın dili", ok: true),
                    Adim(simge: "icloud.and.arrow.down", renk: "turuncu", baslik: "Doğal bir ses indir",
                         aciklama: "En doğalları Yüksek Kaliteli yazanlar" + ornek
                            + "; yoksa Geliştirilmiş. Bulut simgesine bas; ses 100 MB'tan büyük olabilir, Wi‑Fi'de indir. "
                            + "İnince sese dokunup seç.",
                         ok: false),
                    Adim(simge: "checkmark.circle.fill", renk: "yesil", baslik: "Readcrew'a dön",
                         aciklama: "Telefon seçiliyken artık bu sesle okur.", ok: false),
                ],
                not: "\(cihaz) bu ayar sayfasını uygulamaların açmasına izin vermiyor; bu yüzden yolu adım adım gösteriyoruz.",
                kapat: "Anladım")
        case .de:
            let ornek = lehce("de").map { " (bei den Stimmen für \($0))" } ?? (ingilizce ? " (auf Englisch z. B. Ava, Zoe)" : "")
            return Rehber(
                baslik: "Bessere Stimme für dein \(cihaz)",
                giris: "Die Option Telefon liest mit der eigenen Stimme deines \(cihaz). Die vorinstallierte Stimme ist einfach "
                    + "und klingt roboterhaft. In ein paar Minuten kannst du eine viel natürlichere laden – wir empfehlen es sehr.",
                adimlar: [
                    Adim(simge: "gearshape.fill", renk: "gri", baslik: "Einstellungen öffnen",
                         aciklama: "Die App Einstellungen auf dem Home-Bildschirm", ok: true),
                    Adim(simge: "accessibility", renk: "mavi", baslik: y[1], aciklama: "", ok: true),
                    Adim(simge: "text.bubble.fill", renk: "mavi", baslik: y[2], aciklama: "", ok: true),
                    Adim(simge: "waveform", renk: "mor", baslik: y[3], aciklama: "", ok: true),
                    Adim(simge: "globe", renk: "yesil", baslik: kitap.map { dilAdi($0, arayuz: kod) } ?? "Sprache deines Buchs",
                         aciklama: kitap == nil ? "z. B. Englisch" : "Die Sprache deines Buchs", ok: true),
                    Adim(simge: "icloud.and.arrow.down", renk: "turuncu", baslik: "Natürliche Stimme laden",
                         aciklama: "Am natürlichsten sind die mit Premium" + ornek
                            + ". Tippe auf die Wolke; eine Stimme kann über 100 MB groß sein, nutze WLAN. Danach tippe auf die "
                            + "Stimme, um sie zu wählen.",
                         ok: false),
                    Adim(simge: "checkmark.circle.fill", renk: "yesil", baslik: "Zurück zu Readcrew",
                         aciklama: "Mit Telefon liest es jetzt mit dieser Stimme.", ok: false),
                ],
                not: "Das \(cihaz) lässt Apps diese Einstellungsseite nicht öffnen, darum zeigen wir dir den Weg Schritt für Schritt.",
                kapat: "Verstanden")
        case .en:
            let ornek = lehce("en").map { " (among the \($0) voices)" } ?? (ingilizce ? " (in English e.g. Ava, Zoe)" : "")
            return Rehber(
                baslik: "Make your \(cihaz)'s voice better",
                giris: "The Phone option reads with your \(cihaz)'s own voice. The voice it comes with is basic and sounds "
                    + "robotic. In a few minutes you can download a much more natural one. We strongly recommend it.",
                adimlar: [
                    Adim(simge: "gearshape.fill", renk: "gri", baslik: "Open Settings",
                         aciklama: "The Settings app on your Home Screen", ok: true),
                    Adim(simge: "accessibility", renk: "mavi", baslik: y[1], aciklama: "", ok: true),
                    Adim(simge: "text.bubble.fill", renk: "mavi", baslik: y[2], aciklama: "", ok: true),
                    Adim(simge: "waveform", renk: "mor", baslik: y[3], aciklama: "", ok: true),
                    Adim(simge: "globe", renk: "yesil", baslik: kitap.map { dilAdi($0, arayuz: kod) } ?? "Your book's language",
                         aciklama: kitap == nil ? "e.g. English" : "The language of your book", ok: true),
                    Adim(simge: "icloud.and.arrow.down", renk: "turuncu", baslik: "Download a natural voice",
                         aciklama: "The most natural ones say Premium" + ornek
                            + ". Tap the cloud icon; a voice can be over 100 MB, so use Wi‑Fi. When it's done, tap the voice "
                            + "to choose it.",
                         ok: false),
                    Adim(simge: "checkmark.circle.fill", renk: "yesil", baslik: "Go back to Readcrew",
                         aciklama: "With Phone selected it now reads with this voice.", ok: false),
                ],
                not: "\(cihaz) doesn't let apps open this settings page, so we show you the way step by step.",
                kapat: "Got it")
        }
    }

    /// Bu dilde iPhone'da indirilmiş kaliteli ses (Gelişmiş ya da Premium) var mı. Yoksa okuma basit, robot gibi seste.
    static func kaliteliSesVar(dil: String) -> Bool {
        kaliteliSesVar(dil: dil, sesler: AVSpeechSynthesisVoice.speechVoices().map { ($0.language, $0.quality.rawValue) })
    }

    static func kaliteliSesVar(dil: String, sesler: [(String, Int)]) -> Bool {
        let kok = String(dil.split(separator: "-").first ?? Substring(dil)).lowercased()
        guard !kok.isEmpty else { return true }
        return sesler.contains { ses in
            let sesKok = String(ses.0.split(separator: "-").first ?? Substring(ses.0)).lowercased()
            return sesKok == kok && ses.1 >= AVSpeechSynthesisVoiceQuality.enhanced.rawValue
        }
    }
}
