import AVFoundation
import os

enum SesOturumu {
    /// Sesli dinleme telefonun sessiz düğmesi açıkken de duyulsun (kitap okuma sesi bir "oynatma"dır).
    /// Ekran kilitliyken ve başka uygulamaya geçince de sürer: Info.plist › UIBackgroundModes › audio (Ramis'in kararı, 26 Ara).
    static func hazirla() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        } catch {
            Logger(subsystem: Ayarlar.kimlik, category: "ses").error("ses oturumu ayarlanamadı: \(String(describing: error), privacy: .public)")
        }
    }
}
