import Foundation

/// Ses'te "Telefon" seçiliyken sayfanın "Ses ayarlarını aç" düğmesi (köprü `sesAyarlari`; Android'de telefonun konuşma
/// ayarlarını açar; Ramis 30 Ara 2026: "telefon ayarlarına git gibi bişi"). iPhone'da bir uygulama Ayarlar'ın ses
/// sayfasını doğrudan açamaz: yalnız kendi sayfasını açabilir; Ayarlar'ın gizli adresleri (App-Prefs:) App Store kural
/// 2.5.1'e aykırı. Bu yüzden kabuk kısa bir pencerede yolu söyler; "Ayarlar'ı aç" Ayarlar'ı Readcrew'un sayfasında açar.
/// Yollar Apple'ın kılavuzundan (30 Ara 2026, tr/en/de): iOS 26'dan beri Oku ve Seslendir (Read & Speak, Lesen &
/// Sprechen); öncesinde Seslendirilen İçerik (Spoken Content, Gesprochene Inhalte). Ayarlar'ın dili cihazın dili olduğu
/// için metin de cihazın dilinde (Metin.sec gibi): Türkçe, Almanca, öbürlerinde İngilizce.
enum TelefonSesi {
    struct Metinler: Equatable {
        let baslik: String
        let mesaj: String
        let ac: String
        let tamam: String
    }

    static func metinler(dil: String, anaSurum: Int, ipad: Bool) -> Metinler {
        let yeni = anaSurum >= 26
        let d = dil.lowercased()
        if d.hasPrefix("tr") {
            let yol = "Ayarlar › Erişilebilirlik › " + (yeni ? "Oku ve Seslendir" : "Seslendirilen İçerik") + " › Sesler"
            return Metinler(
                baslik: "Telefonun sesi",
                mesaj: "Bu seçenekte Readcrew \(ipad ? "iPad'in" : "iPhone'un") kendi sesiyle okur. Sesi değiştirmek ya da "
                    + "daha doğal bir ses indirmek için:\n\n\(yol)\n\nOrada önce dili, sonra sesi seç. Ayarlar, Readcrew'un "
                    + "sayfasında açılır; sol üstten geri gel.",
                ac: "Ayarlar'ı aç", tamam: "Tamam")
        }
        if d.hasPrefix("de") {
            let yol = "Einstellungen › Bedienungshilfen › " + (yeni ? "Lesen & Sprechen" : "Gesprochene Inhalte") + " › Stimmen"
            return Metinler(
                baslik: "Stimme des Telefons",
                mesaj: "Bei dieser Option liest Readcrew mit der eigenen Stimme deines \(ipad ? "iPad" : "iPhone"). Um die Stimme "
                    + "zu ändern oder eine natürlichere zu laden:\n\n\(yol)\n\nWähle zuerst die Sprache, dann die Stimme. "
                    + "Die Einstellungen öffnen sich auf der Seite von Readcrew; geh oben links zurück.",
                ac: "Einstellungen öffnen", tamam: "OK")
        }
        let yol = "Settings › Accessibility › " + (yeni ? "Read & Speak" : "Spoken Content") + " › Voices"
        return Metinler(
            baslik: "Phone voice",
            mesaj: "With this option Readcrew reads with your \(ipad ? "iPad" : "iPhone")'s own voice. To change the voice or "
                + "download a more natural one:\n\n\(yol)\n\nChoose the language first, then the voice. Settings opens on "
                + "Readcrew's page; go back from the top left.",
            ac: "Open Settings", tamam: "OK")
    }
}
