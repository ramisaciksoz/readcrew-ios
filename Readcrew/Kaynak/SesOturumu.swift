import AVFoundation
import os

/// Uygulamanın ses oturumu.
///
/// Sesli dinleme telefonun sessiz düğmesi açıkken de duyulsun (kitap okuma sesi bir "oynatma"dır). Ekran kilitliyken ve
/// başka uygulamaya geçince de sürer: Info.plist › UIBackgroundModes › audio (Ramis'in kararı, 26 Ara).
///
/// İki çeşit ses var (ana sohbet, 30 Ara: uygulamada Edge ve Gemini 1 cümlede duruyordu):
/// - web: sayfanın <audio>'su (Edge, Gemini, kelime sesleri). WebKit onu kendi (ayrı) ses oturumunda çalar. Bizim oturum
///   karışmayan (.playback) olarak etkinken ikisi birbirini keser: WebKit'inki başlayınca bizimki "kesinti" alır (Medya
///   sayfaya "duraklat" gönderiyordu), bizimki etkinleşince (SesUyarisi ses düzeyi için setActive) WebKit'in sesi durur.
///   Bu yüzden <audio> çalarken oturumumuz karışan (mixWithOthers) olur: ses düzeyi yine okunur, kimse kesilmez.
/// - konusma: telefonun sesi (AVSpeechSynthesizer, YerelSes). Uygulamanın oturumunda çalar: o zaman karışmayan.
enum SesOturumu {
    enum Kaynak: String { case yok, web, konusma }

    /// Son başlayan sesin çeşidi (ana iş parçacığında okunur ve yazılır).
    private(set) static var kaynak: Kaynak = .yok
    /// Son web sesinin (WebKit <audio>) başladığı an.
    private(set) static var sonWebSesi: Date?

    private static let kuyruk = DispatchQueue(label: "app.readcrew.sesOturumu", qos: .userInitiated)
    private static let gunluk = Logger(subsystem: Ayarlar.kimlik, category: "ses")

    static func hazirla() {
        ayarla(karisik: false)
    }

    /// Kaynağa göre oturumun seçenekleri: web sesi çalarken karışan, telefonun sesinde karışmayan.
    static func secenekler(_ kaynak: Kaynak) -> AVAudioSession.CategoryOptions {
        kaynak == .web ? [.mixWithOthers] : []
    }

    /// Bir ses başlıyor (SesUyarisi'nin "caliyor|ses" / "caliyor|konusma" haberi ya da YerelSes): oturum o sese göre
    /// ayarlanır ve etkin olur (ses düzeyi haberleri gelsin); o anki düzey ana iş parçacığında verilir.
    static func calmaBasladi(_ yeni: Kaynak, seviye: ((Float) -> Void)? = nil) {
        kaynak = yeni
        if yeni == .web { sonWebSesi = Date() }
        let karisik = yeni == .web
        kuyruk.async {
            ayarla(karisik: karisik)
            do { try AVAudioSession.sharedInstance().setActive(true) } catch {
                gunluk.error("ses oturumu etkinleşmedi: \(String(describing: error), privacy: .public)")
            }
            let deger = AVAudioSession.sharedInstance().outputVolume
            if let seviye = seviye { DispatchQueue.main.async { seviye(deger) } }
        }
    }

    /// Oturumu o anki ayarıyla etkinleştirir (ses kısıkken düzeyi yoklamak için).
    static func etkinlestir() {
        kuyruk.async { try? AVAudioSession.sharedInstance().setActive(true) }
    }

    private static func ayarla(karisik: Bool) {
        let oturum = AVAudioSession.sharedInstance()
        let secenek: AVAudioSession.CategoryOptions = karisik ? [.mixWithOthers] : []
        if oturum.category == .playback && oturum.categoryOptions == secenek { return }
        do {
            try oturum.setCategory(.playback, mode: .default, options: secenek)
        } catch {
            gunluk.error("ses oturumu ayarlanamadı: \(String(describing: error), privacy: .public)")
        }
    }
}
