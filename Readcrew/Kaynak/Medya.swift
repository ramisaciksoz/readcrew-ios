import AVFoundation
import MediaPlayer
import os
import UIKit
import WebKit

/// Kilit ekranında ve Denetim Merkezi'nde dinleme kartı (ana sohbet, 29 Ara 2026; Android'le aynı köprü).
///
/// - Sayfa → kabuk: `ReadcrewUygulama.medya(json)`; json `{durum: caliyor | duraklatildi | kapandi, kitap, bolum, kapak}`
///   (kapak data: adresi, en çok 512 nk; yoksa Readcrew amblemi). Dinleme başlayınca, duraklayınca, sürünce, bölüm ya da
///   kitap değişince ve kapanınca gelir.
/// - Kart: başlık kitabın adı, alt satır bölüm, resim kapak; ortada Oynat/Duraklat, solda ⏮ (önceki cümle), sağda ⏭
///   (sonraki cümle). Süre verilmez (süre çubuğu yok); ileri-geri sarma ve konum değiştirme kapalı.
/// - Kabuk → sayfa: `readcrew-medya` olayı `{komut: oynat | duraklat | onceki | sonraki}`. İşi sayfa yapar.
/// - Kulaklık: tek basış oynat/duraklat, iki basış sonraki, üç basış önceki (iOS bunları togglePlayPause, nextTrack,
///   previousTrack komutu olarak verir).
/// - Telefon gelince ya da başka uygulama sesi alınca (gerçek dış kesinti) sayfaya "kesinti" gider (sayfa tanımıyorsa
///   "duraklat"); kulaklık çıkınca "duraklat". Kendiliğinden sürmez. WebKit <audio>'su çalarken bizim oturumun kesintisi
///   sayfaya gitmez: o sesi WebKit kendi oturumunda çalar, gerçek kesintide onu WebKit durdurur (SesOturumu).
///   Eskiden her kesinti "duraklat"tı: WebKit'in kendi sesi bizim oturumu kesince Edge ve Gemini 1 cümlede duruyordu.
/// - WebKit çalan <audio> için kendi kartını da kurar ve aynı komut merkezine bağlanır: betik aynı bilgiyi
///   navigator.mediaSession'a da yazar (kart iki yoldan da aynı görünsün), aynı komut iki yoldan gelirse sayfaya bir
///   kez gider (betikteki __readcrewMedyaKomutu).
final class Medya {
    static let paylasilan = Medya()
    static let enBuyukKapak: CGFloat = 512
    static let enUzunKapakMetni = 4_000_000  // data: adresi (≈ 3 MB resim); daha uzunu yok sayılır

    struct Durum: Equatable {
        enum Tur: String { case caliyor, duraklatildi, kapandi }
        let tur: Tur
        let kitap: String
        let bolum: String
        let kapak: String

        /// Sayfanın json'u (metin ya da nesne olarak gelir; köprü metne çevirir).
        static func coz(_ metin: String?) -> Durum? {
            guard let veri = metin?.data(using: .utf8),
                  let kok = (try? JSONSerialization.jsonObject(with: veri)) as? [String: Any],
                  let tur = (kok["durum"] as? String).flatMap(Tur.init(rawValue:)) else { return nil }
            let yazi = { (anahtar: String) -> String in
                (kok[anahtar] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return Durum(tur: tur, kitap: yazi("kitap"), bolum: yazi("bolum"), kapak: yazi("kapak"))
        }
    }

    weak var sahip: AnaGorunumDenetleyici?
    private(set) var son: Durum?
    private var komutlarKurulu = false
    private var gozlemciler: [NSObjectProtocol] = []
    private var kapakOnbellegi: (metin: String, resim: UIImage)?
    private var denemeKomutuGitti = false
    private let gunluk = Logger(subsystem: "app.readcrew.ios", category: "medya")

    /// Kartın bilgisi (süre ve konum yok: süre çubuğu çıkmaz).
    static func bilgi(_ durum: Durum, kapak: UIImage?) -> [String: Any] {
        var bilgi: [String: Any] = [
            MPMediaItemPropertyTitle: durum.kitap.isEmpty ? "Readcrew" : durum.kitap,
            MPNowPlayingInfoPropertyPlaybackRate: durum.tur == .caliyor ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if !durum.bolum.isEmpty { bilgi[MPMediaItemPropertyArtist] = durum.bolum }
        if let resim = kapak {
            bilgi[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: resim.size) { _ in resim }
        }
        return bilgi
    }

    /// data:image/...;base64,... → resim (en çok 512 nk'ye küçültülür). Bozuksa nil.
    static func kapakResmi(_ metin: String) -> UIImage? {
        guard metin.hasPrefix("data:image/"), metin.count <= enUzunKapakMetni,
              let virgul = metin.range(of: ";base64,") else { return nil }
        guard let veri = Data(base64Encoded: String(metin[virgul.upperBound...]), options: .ignoreUnknownCharacters),
              let resim = UIImage(data: veri), resim.size.width > 0, resim.size.height > 0 else { return nil }
        let enBuyuk = max(resim.size.width, resim.size.height)
        guard enBuyuk > enBuyukKapak else { return resim }
        let olcek = enBuyukKapak / enBuyuk
        let boyut = CGSize(width: (resim.size.width * olcek).rounded(), height: (resim.size.height * olcek).rounded())
        let bicim = UIGraphicsImageRendererFormat.default()
        bicim.scale = 1
        return UIGraphicsImageRenderer(size: boyut, format: bicim).image { _ in resim.draw(in: CGRect(origin: .zero, size: boyut)) }
    }

    /// Sayfadan gelen durum. Geçersiz json: false.
    @discardableResult
    func guncelle(_ metin: String?) -> Bool {
        guard let durum = Durum.coz(metin) else { return false }
        guncelle(durum)
        return true
    }

    func guncelle(_ durum: Durum) {
        son = durum
        let merkez = MPNowPlayingInfoCenter.default()
        if let deneme = sahip?.denemeModu {
            deneme.kaydet(olay: "medya", deger: "\(durum.tur.rawValue) \(durum.kitap) / \(durum.bolum) kapak=\(durum.kapak.isEmpty ? "yok" : "var")")
        }
        guard durum.tur != .kapandi else {
            merkez.nowPlayingInfo = nil
            komutlariAc(false)
            if let deneme = sahip?.denemeModu { deneme.kaydet(olay: "medyaKarti", deger: merkez.nowPlayingInfo == nil ? "kalkti" : "duruyor") }
            return
        }
        kur()
        komutlariAc(true)
        merkez.nowPlayingInfo = Medya.bilgi(durum, kapak: kapak(durum.kapak))
        if let deneme = sahip?.denemeModu {
            let b = merkez.nowPlayingInfo ?? [:]
            deneme.kaydet(olay: "medyaKarti", deger: "\(b[MPMediaItemPropertyTitle] ?? "-") / \(b[MPMediaItemPropertyArtist] ?? "-") hiz=\(b[MPNowPlayingInfoPropertyPlaybackRate] ?? "-") resim=\(b[MPMediaItemPropertyArtwork] == nil ? "yok" : "var")")
            // Denemede bir kez sayfaya "sonraki" gider: komutun sayfaya ulaştığı ölçülür.
            if durum.tur == .caliyor, !denemeKomutuGitti {
                denemeKomutuGitti = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in _ = self?.sayfaya("sonraki") }
            }
        }
    }

    /// Yeni sayfa açıldı ya da içerik süreci kapandı: eski sayfanın dinlemesi bitti, kart kalkar.
    func sayfaDegisti() {
        guard let son = son, son.tur != .kapandi else { return }
        guncelle(Durum(tur: .kapandi, kitap: son.kitap, bolum: son.bolum, kapak: ""))
    }

    private func kapak(_ metin: String) -> UIImage? {
        if let onbellek = kapakOnbellegi, onbellek.metin == metin { return onbellek.resim }
        guard let resim = (metin.isEmpty ? nil : Medya.kapakResmi(metin)) ?? UIImage(named: "LaunchLogo") else { return nil }
        kapakOnbellegi = (metin, resim)
        return resim
    }

    // MARK: - Düğmeler ve kesintiler

    private func kur() {
        guard !komutlarKurulu else { return }
        komutlarKurulu = true
        let m = MPRemoteCommandCenter.shared()
        m.playCommand.addTarget { [weak self] _ in self?.sayfaya("oynat") ?? .commandFailed }
        m.pauseCommand.addTarget { [weak self] _ in self?.sayfaya("duraklat") ?? .commandFailed }
        m.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            return self.sayfaya(self.son?.tur == .caliyor ? "duraklat" : "oynat")
        }
        m.previousTrackCommand.addTarget { [weak self] _ in self?.sayfaya("onceki") ?? .commandFailed }
        m.nextTrackCommand.addTarget { [weak self] _ in self?.sayfaya("sonraki") ?? .commandFailed }
        // İleri-geri sarma, konum, hız ve öbürleri kapalı (iOS önceki/sonraki yerine sarma düğmesi göstermesin).
        for komut in [m.skipForwardCommand, m.skipBackwardCommand, m.seekForwardCommand, m.seekBackwardCommand,
                      m.changePlaybackPositionCommand, m.changePlaybackRateCommand, m.stopCommand,
                      m.changeRepeatModeCommand, m.changeShuffleModeCommand, m.likeCommand, m.dislikeCommand,
                      m.bookmarkCommand, m.ratingCommand, m.enableLanguageOptionCommand, m.disableLanguageOptionCommand] {
            komut.isEnabled = false
        }
        let bildirim = NotificationCenter.default
        // Telefon, Siri, alarm ya da başka bir uygulamanın sesi: sayfa duraklar; kesinti bitince kendiliğinden sürmez.
        gozlemciler.append(bildirim.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            self?.kesintiGeldi(n.userInfo ?? [:])
        })
        // Kulaklık (ya da Bluetooth hoparlör) çıktı: duraklat.
        gozlemciler.append(bildirim.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            guard let ham = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: ham) == .oldDeviceUnavailable, self?.son?.tur == .caliyor else { return }
            _ = self?.sayfaya("duraklat")
        })
    }

    /// Ses oturumu kesintisi: neyse günlüğe yazılır; gerçek dış kesintiyse sayfa duraklar.
    private func kesintiGeldi(_ bilgi: [AnyHashable: Any]) {
        guard let ham = bilgi[AVAudioSessionInterruptionTypeKey] as? UInt,
              let tur = AVAudioSession.InterruptionType(rawValue: ham) else { return }
        let askida = (bilgi[AVAudioSessionInterruptionWasSuspendedKey] as? NSNumber)?.boolValue ?? false
        let neden = (bilgi[AVAudioSessionInterruptionReasonKey] as? UInt).map(String.init) ?? "-"
        let kaynak = SesOturumu.kaynak
        let karar = Medya.kesintiSayfayaGitsinMi(tur: tur, askida: askida, caliyor: son?.tur == .caliyor, kaynak: kaynak)
        let tanim = "tur=\(tur == .began ? "basladi" : "bitti") neden=\(neden) askida=\(askida) ses=\(kaynak.rawValue) " +
            (karar ? "sayfaya gitti" : "sayfaya gitmedi")
        gunluk.info("ses kesintisi: \(tanim, privacy: .public)")
        sahip?.denemeModu?.kaydet(olay: "kesinti", deger: tanim)
        if karar { _ = sayfaya("kesinti") }
    }

    /// Kesinti sayfayı duraklatsın mı: yalnız başlarken, uygulama askıdayken birikmiş değilse, sayfa çalıyorken ve son
    /// ses telefonun sesiyse (uygulamanın oturumunda). WebKit <audio>'su çalarken bizim oturumun kesintisi ya WebKit'in
    /// kendi sesidir ya da WebKit'in sesini de kesen bir dış kesintidir; o sesi WebKit kendisi durdurur.
    static func kesintiSayfayaGitsinMi(tur: AVAudioSession.InterruptionType, askida: Bool, caliyor: Bool,
                                       kaynak: SesOturumu.Kaynak) -> Bool {
        tur == .began && !askida && caliyor && kaynak != .web
    }

    private func komutlariAc(_ acik: Bool) {
        let m = MPRemoteCommandCenter.shared()
        for komut in [m.playCommand, m.pauseCommand, m.togglePlayPauseCommand, m.previousTrackCommand, m.nextTrackCommand] {
            komut.isEnabled = acik
        }
    }

    /// "kesinti"yi tanımayan sayfaya "duraklat" gider (sayfa tanıyınca window.__readcrewKesintiTanir = true der).
    static func komutBetigi(_ komut: String) -> String {
        let js = komut == "kesinti"
            ? "(window.__readcrewKesintiTanir ? 'kesinti' : 'duraklat')"
            : Kopru.json(komut)
        return "window.__readcrewMedyaKomutu && window.__readcrewMedyaKomutu(\(js))"
    }

    /// Komutu sayfaya iletir (readcrew-medya). Kart yoksa ya da sayfa bizim değilse komut işlenmez.
    func sayfaya(_ komut: String) -> MPRemoteCommandHandlerStatus {
        guard let son = son, son.tur != .kapandi else { return .noActionableNowPlayingItem }
        guard let web = sahip?.webView, Ayarlar.bizimMi(web.url) else { return .commandFailed }
        gunluk.info("medya komutu: \(komut, privacy: .public)")
        sahip?.denemeModu?.kaydet(olay: "medyaKomutu", deger: komut)
        web.evaluateJavaScript(Medya.komutBetigi(komut)) { _, hata in
            if let hata = hata { self.gunluk.error("medya komutu sayfaya gitmedi: \(String(describing: hata), privacy: .public)") }
        }
        return .success
    }
}
