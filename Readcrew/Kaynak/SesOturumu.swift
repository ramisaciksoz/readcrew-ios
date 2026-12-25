import AVFoundation
import os

enum SesOturumu {
    /// Sesli dinleme telefonun sessiz düğmesi açıkken de duyulsun (kitap okuma sesi bir "oynatma"dır).
    /// Ekran kilitliyken sürmesi ayrıca Info.plist'te UIBackgroundModes › audio ister (Ramis'in kararı).
    static func hazirla() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        } catch {
            Logger(subsystem: Ayarlar.kimlik, category: "ses").error("ses oturumu ayarlanamadı: \(String(describing: error), privacy: .public)")
        }
    }
}
