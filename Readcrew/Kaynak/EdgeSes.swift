import Foundation
import os

/// Edge sesi telefondan (ana sohbet 30 Ara, Ramis'in kararı K3; Android'le aynı köprü).
/// Sayfa `ReadcrewUygulama.edgeSes(json)` ile `{no, metin, ses, oran}` verir; kabuk Microsoft Edge'in çevrimiçi
/// okuma hizmetinden MP3'ü ve kelime sınırlarını alır, sayfaya `readcrew-edge` olayıyla
/// `{no, ses: MP3'ün base64'ü, sinirlar: [{metin, bas_ms, sure_ms}]}` ya da `{no, hata}` döner.
/// Sunucudaki seslendirme.py › _edge_uret'in (edge-tts 7.4.3) aynısı: aynı adres, başlıklar, belirteç (Sec-MS-GEC v2),
/// ses biçimi (audio-24khz-48kbitrate-mono-mp3) ve kelime sınırı. Sayfa 8 sn bekler; kabuk 7,5 sn'de bırakır.
final class EdgeSes: NSObject {
    static let paylasilan = EdgeSes()
    static let sureSiniri: TimeInterval = 7.5
    static let enCokBayt = 4096   // edge-tts metni 4096 baytta böler; cümleler kısa, uzunsa sayfa sunucuya döner

    struct Istek: Equatable {
        let no: Int
        let metin: String
        let ses: String
        let oran: String
    }

    struct Sonuc {
        let ses: Data
        let sinirlar: [[String: Any]]
    }

    private let gunluk = Logger(subsystem: Ayarlar.kimlik, category: "edge")
    private lazy var oturum: URLSession = {
        let ayar = URLSessionConfiguration.ephemeral
        ayar.timeoutIntervalForRequest = EdgeSes.sureSiniri
        ayar.httpShouldSetCookies = false   // muid çerezi elle (edge-tts'teki gibi)
        return URLSession(configuration: ayar)
    }()
    /// Telefonun saati kayıksa (403) sunucunun Date başlığına göre düzeltilir (edge-tts'teki gibi).
    static var saatFarki: Double = 0

    // MARK: - Sayfadan gelen istek

    static func numara(_ json: String?) -> Int {
        guard let veri = json?.data(using: .utf8),
              let s = try? JSONSerialization.jsonObject(with: veri) as? [String: Any] else { return 0 }
        return (s["no"] as? NSNumber)?.intValue ?? 0
    }

    private static let sesDeseni = try! NSRegularExpression(pattern: "^[a-z]{2,3}-[A-Z]{2}(-[A-Za-z0-9]+)*-[A-Za-z0-9]+Neural$")
    private static let oranDeseni = try! NSRegularExpression(pattern: "^[+-][0-9]{1,3}%$")

    private static func uyar(_ desen: NSRegularExpression, _ metin: String) -> Bool {
        desen.firstMatch(in: metin, range: NSRange(metin.startIndex..., in: metin)) != nil
    }

    /// Geçersizse nil: ses adı ve oran yalnız beklenen biçimde (SSML'e başka bir şey girmesin), metin boş değil.
    static func coz(_ json: String?) -> Istek? {
        guard let veri = json?.data(using: .utf8),
              let s = try? JSONSerialization.jsonObject(with: veri) as? [String: Any],
              let no = (s["no"] as? NSNumber)?.intValue,
              let metin = s["metin"] as? String,
              let ses = s["ses"] as? String else { return nil }
        let oran = (s["oran"] as? String) ?? "+0%"
        let temiz = metin.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !temiz.isEmpty, uyar(sesDeseni, ses), uyar(oranDeseni, oran),
              xmlKacis(temiz).utf8.count <= enCokBayt else { return nil }
        return Istek(no: no, metin: temiz, ses: ses, oran: oran)
    }

    // MARK: - Edge'in mesajları (edge-tts › communicate.py)

    /// edge-tts: remove_incompatible_characters + xml.sax.saxutils.escape.
    static func xmlKacis(_ metin: String) -> String {
        var cikti = ""
        for birim in metin.unicodeScalars {
            switch birim.value {
            case 0...8, 11...12, 14...31: cikti.append(" ")
            case 0x26: cikti.append("&amp;")
            case 0x3C: cikti.append("&lt;")
            case 0x3E: cikti.append("&gt;")
            default: cikti.unicodeScalars.append(birim)
            }
        }
        return cikti
    }

    static func xmlCoz(_ metin: String) -> String {
        metin.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    static func ssml(_ istek: Istek) -> String {
        "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='en-US'>"
            + "<voice name='\(istek.ses)'><prosody pitch='+0Hz' rate='\(istek.oran)' volume='+0%'>"
            + xmlKacis(istek.metin) + "</prosody></voice></speak>"
    }

    /// Javascript'in Date().toString()'i gibi, hep UTC (edge-tts › date_to_string).
    static func tarih(_ an: Date = Date()) -> String {
        let b = DateFormatter()
        b.locale = Locale(identifier: "en_US_POSIX")
        b.timeZone = TimeZone(identifier: "UTC")
        b.dateFormat = "EEE MMM dd yyyy HH:mm:ss"
        return b.string(from: an) + " GMT+0000 (Coordinated Universal Time)"
    }

    static func ayarMesaji(_ an: Date = Date()) -> String {
        "X-Timestamp:\(tarih(an))\r\nContent-Type:application/json; charset=utf-8\r\nPath:speech.config\r\n\r\n"
            + "{\"context\":{\"synthesis\":{\"audio\":{\"metadataoptions\":{"
            + "\"sentenceBoundaryEnabled\":\"false\",\"wordBoundaryEnabled\":\"true\"},"
            + "\"outputFormat\":\"audio-24khz-48kbitrate-mono-mp3\"}}}}\r\n"
    }

    static func ssmlMesaji(_ istek: Istek, an: Date = Date()) -> String {
        "X-RequestId:\(baglantiNo())\r\nContent-Type:application/ssml+xml\r\nX-Timestamp:\(tarih(an))Z\r\nPath:ssml\r\n\r\n"
            + ssml(istek)   // "Z" bir hata değil: Edge'in kendisi de böyle gönderiyor (edge-tts'teki not)
    }

    static func baglantiNo() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }

    static func basliklar(_ veri: Data) -> [String: String] {
        var sonuc: [String: String] = [:]
        for satir in String(decoding: veri, as: UTF8.self).components(separatedBy: "\r\n") {
            guard let iki = satir.firstIndex(of: ":") else { continue }
            sonuc[String(satir[..<iki])] = String(satir[satir.index(after: iki)...])
        }
        return sonuc
    }

    /// Yazılı mesaj: başlıklar, boş satır, gövde.
    static func yaziCoz(_ metin: String) -> (basliklar: [String: String], govde: Data)? {
        let veri = Data(metin.utf8)
        guard let ayrac = veri.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        return (basliklar(veri[..<ayrac.lowerBound]), Data(veri[ayrac.upperBound...]))
    }

    /// İkili mesaj: 2 baytlık başlık boyu (big-endian), başlıklar, ses.
    static func ikiliCoz(_ veri: Data) -> (basliklar: [String: String], govde: Data)? {
        let v = Data(veri)
        guard v.count >= 2 else { return nil }
        let boy = Int(v[0]) << 8 | Int(v[1])
        guard boy + 2 <= v.count else { return nil }
        return (basliklar(v[2..<(2 + boy)]), Data(v[(2 + boy)...]))
    }

    /// audio.metadata → kelime sınırları (100 ns → ms, sunucudaki gibi).
    static func sinirlar(_ govde: Data) -> [[String: Any]] {
        guard let kok = try? JSONSerialization.jsonObject(with: govde) as? [String: Any],
              let liste = kok["Metadata"] as? [[String: Any]] else { return [] }
        var sonuc: [[String: Any]] = []
        for oge in liste where (oge["Type"] as? String) == "WordBoundary" {
            guard let d = oge["Data"] as? [String: Any] else { continue }
            let bas = (d["Offset"] as? NSNumber)?.int64Value ?? 0
            let sure = (d["Duration"] as? NSNumber)?.int64Value ?? 0
            let yazi = ((d["text"] as? [String: Any])?["Text"] as? String) ?? ""
            sonuc.append(["metin": xmlCoz(yazi), "bas_ms": Int(bas / 10_000), "sure_ms": Int(sure / 10_000)])
        }
        return sonuc
    }

    static func adres() -> URL {
        let gec = EdgeBelirtec.uret(unix: Date().timeIntervalSince1970 + saatFarki)
        return URL(string: "wss://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1"
                   + "?TrustedClientToken=\(EdgeBelirtec.istemci)&ConnectionId=\(baglantiNo())"
                   + "&Sec-MS-GEC=\(gec)&Sec-MS-GEC-Version=\(EdgeBelirtec.surumBelirteci)")!
    }

    static func istekBasliklari() -> [String: String] {
        let ana = EdgeBelirtec.anaSurum
        let cerez = (0..<16).map { _ in String(format: "%02X", UInt8.random(in: 0...255)) }.joined()
        return [
            "Pragma": "no-cache",
            "Cache-Control": "no-cache",
            "Origin": "chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold",
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) "
                + "Chrome/\(ana).0.0.0 Safari/537.36 Edg/\(ana).0.0.0",
            "Accept-Language": "en-US,en;q=0.9",
            "Cookie": "muid=\(cerez);",
        ]
    }

    // MARK: - Üretim

    /// bitti ana iş parçacığında, bir kez çağrılır.
    func uret(_ istek: Istek, bitti: @escaping (Result<Sonuc, Error>) -> Void) {
        uret(istek, saatDuzeltildi: false, bitti: bitti)
    }

    enum Hata: Error { case zaman, bozuk, sessiz }

    private func uret(_ istek: Istek, saatDuzeltildi: Bool, bitti: @escaping (Result<Sonuc, Error>) -> Void) {
        var istekAdresi = URLRequest(url: EdgeSes.adres())
        for (ad, deger) in EdgeSes.istekBasliklari() { istekAdresi.setValue(deger, forHTTPHeaderField: ad) }
        let gorev = oturum.webSocketTask(with: istekAdresi)
        gorev.maximumMessageSize = 16 * 1024 * 1024
        var bitmis = false
        var ses = Data()
        var sinirlar: [[String: Any]] = []
        let son: (Result<Sonuc, Error>) -> Void = { [weak self] sonuc in
            DispatchQueue.main.async {
                guard !bitmis else { return }
                bitmis = true
                gorev.cancel(with: .normalClosure, reason: nil)
                if case let .failure(hata) = sonuc, !saatDuzeltildi, let self = self,
                   let http = gorev.response as? HTTPURLResponse, http.statusCode == 403,
                   let tarih = http.value(forHTTPHeaderField: "Date"), let sunucu = EdgeSes.httpTarihi(tarih) {
                    EdgeSes.saatFarki += sunucu.timeIntervalSince1970 - (Date().timeIntervalSince1970 + EdgeSes.saatFarki)
                    self.gunluk.info("edge: 403, saat düzeltildi (\(hata.localizedDescription, privacy: .public))")
                    return self.uret(istek, saatDuzeltildi: true, bitti: bitti)
                }
                bitti(sonuc)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + EdgeSes.sureSiniri) { son(.failure(Hata.zaman)) }

        func al() {
            gorev.receive { sonuc in
                switch sonuc {
                case let .failure(hata):
                    son(.failure(hata))
                case let .success(.string(metin)):
                    guard let m = EdgeSes.yaziCoz(metin) else { return son(.failure(Hata.bozuk)) }
                    let govde = m.govde
                    switch m.basliklar["Path"] ?? "" {
                    case "audio.metadata":
                        sinirlar += EdgeSes.sinirlar(govde)
                    case "turn.end":
                        return son(ses.isEmpty ? .failure(Hata.sessiz) : .success(Sonuc(ses: ses, sinirlar: sinirlar)))
                    default:
                        break   // turn.start, response
                    }
                    al()
                case let .success(.data(veri)):
                    guard let m = EdgeSes.ikiliCoz(veri), m.basliklar["Path"] == "audio" else { return son(.failure(Hata.bozuk)) }
                    if m.basliklar["Content-Type"] == "audio/mpeg" { ses.append(m.govde) }
                    else if !m.govde.isEmpty { return son(.failure(Hata.bozuk)) }
                    al()
                @unknown default:
                    son(.failure(Hata.bozuk))
                }
            }
        }
        gorev.resume()
        gorev.send(.string(EdgeSes.ayarMesaji())) { hata in
            if let hata = hata { return son(.failure(hata)) }
            gorev.send(.string(EdgeSes.ssmlMesaji(istek))) { hata in
                if let hata = hata { return son(.failure(hata)) }
            }
        }
        al()
    }

    static func httpTarihi(_ metin: String) -> Date? {
        let b = DateFormatter()
        b.locale = Locale(identifier: "en_US_POSIX")
        b.timeZone = TimeZone(identifier: "GMT")
        b.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return b.date(from: metin)
    }

    /// Sayfaya gidecek cevap (readcrew-edge olayının detail'i).
    static func cevap(no: Int, _ sonuc: Result<Sonuc, Error>) -> [String: Any] {
        switch sonuc {
        case let .success(s): return ["no": no, "ses": s.ses.base64EncodedString(), "sinirlar": s.sinirlar]
        case let .failure(hata):
            if case Hata.zaman = hata { return ["no": no, "hata": "zaman"] }
            return ["no": no, "hata": "basarisiz"]
        }
    }
}

/// Edge'in Sec-MS-GEC belirteci, v2 (edge-tts 7.4.3 › drm.py'nin birebir aktarımı; birim testlerinde Python'un
/// verdiği değerlerle karşılaştırılır). Biçim "<16 onaltılı>-<64 onaltılı>".
enum EdgeBelirtec {
    static let istemci = "6A5AA1D4EAFF4E9FB37E23D68491D6F4"
    static let tamSurum = "143.0.3650.75"
    static var anaSurum: String { String(tamSurum.split(separator: ".")[0]) }
    static var surumBelirteci: String { "2-\(tamSurum)" }

    private static let ilk: [UInt32] = [0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
                                        0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19]
    private static let durum: [UInt32] = [0xFD9FBEA2, 0x91243CE7, 0xBE499094, 0xCD2E1E0A,
                                          0x6C006F49, 0x04BD35AB, 0xFEB0A7E4, 0x03EFFBD2]
    private static let cizelge: [UInt32] = [0xEB24BF9E, 0x1558691F, 0xA0C09EE2, 0x0CFA32BA, 0xA622EE8C, 0xD1DD9491,
                                            0xC0DD25A0, 0xF9E70AB6, 0xF0C31573, 0x7058CE4E, 0x7188E606, 0x00E5AB33,
                                            0xD258B060, 0x72766564]
    private static let k: [UInt32] = [
        0x428A2F98, 0x71374491, 0xB5C0FBCF, 0xE9B5DBA5, 0x3956C25B, 0x59F111F1, 0x923F82A4, 0xAB1C5ED5,
        0xD807AA98, 0x12835B01, 0x243185BE, 0x550C7DC3, 0x72BE5D74, 0x80DEB1FE, 0x9BDC06A7, 0xC19BF174,
        0xE49B69C1, 0xEFBE4786, 0x0FC19DC6, 0x240CA1CC, 0x2DE92C6F, 0x4A7484AA, 0x5CB0A9DC, 0x76F988DA,
        0x983E5152, 0xA831C66D, 0xB00327C8, 0xBF597FC7, 0xC6E00BF3, 0xD5A79147, 0x06CA6351, 0x14292967,
        0x27B70A85, 0x2E1B2138, 0x4D2C6DFC, 0x53380D13, 0x650A7354, 0x766A0ABB, 0x81C2C92E, 0x92722C85,
        0xA2BFE8A1, 0xA81A664B, 0xC24B8B70, 0xC76C51A3, 0xD192E819, 0xD6990624, 0xF40E3585, 0x106AA070,
        0x19A4C116, 0x1E376C08, 0x2748774C, 0x34B0BCB5, 0x391C0CB3, 0x4ED8AA4A, 0x5B9CCA4F, 0x682E6FF3,
        0x748F82EE, 0x78A5636F, 0x84C87814, 0x8CC70208, 0x90BEFFFA, 0xA4506CEB, 0xBEF9A3F7, 0xC67178F2]
    private static let ayar: UInt32 = 0xC9DC06A7
    private static var blokK: [UInt32] { var x = k; x[14] = ayar; return x }
    private static let sigma0Ayar: UInt32 = 0x059C0B80
    private static let sigma1Ayar: UInt32 = 0x000B92C0
    private static let cs64Katsayi: [(UInt32, UInt32)] = [
        (0xE82E91B1, 0xB32700D0), (0x44DE24C6, 0x88DFF51D), (0x3BEB65BC, 0x29514038), (0xC89C5933, 0xB328CBDF),
        (0x8D1EC211, 0xD405B4D5), (0x314EF5D5, 0x26E55F3C), (0xE92491B1, 0x607801C6), (0xF0A5B9D5, 0x82B2C1FB),
        (0x06064CF3, 0xFA51A3DA), (0xDA79FA60, 0x207CC464), (0xBED20560, 0x3C3C74F3), (0x89F9C9F8, 0xD2D14B61),
        (0x35FA38C6, 0xBB04A2C1), (0xCB49E3C6, 0xC5626167)]
    private static let cs64Carpan: UInt32 = 0x82893933
    private static let cs64Ayar0: UInt32 = 0xF2F90B1A
    private static let cs64Ayar1: UInt32 = 0x0B1A0000

    private static func rol16(_ v: UInt32) -> UInt32 { (v << 16) | (v >> 16) }
    private static func rotr(_ v: UInt32, _ n: UInt32) -> UInt32 { (v >> n) | (v << (32 - n)) }
    private static func s0(_ v: UInt32) -> UInt32 { rotr(v, 7) ^ rotr(v, 18) ^ (v >> 3) }
    private static func s1(_ v: UInt32) -> UInt32 { rotr(v, 17) ^ rotr(v, 19) ^ (v >> 10) }

    private static func genislet(_ w: inout [UInt32], ilkKelime: Int = 16) {
        for i in ilkKelime..<64 { w.append(s1(w[i - 2]) &+ w[i - 7] &+ s0(w[i - 15]) &+ w[i - 16]) }
    }

    private static func turlar(_ st: [UInt32], _ w: [UInt32], ilkTur: Int = 0) -> [UInt32] {
        let kk = ilkTur == 14 ? blokK : k
        var a = st[0], b = st[1], c = st[2], d = st[3], e = st[4], f = st[5], g = st[6], h = st[7]
        for i in ilkTur..<64 {
            let t1 = h &+ (rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)) &+ (g ^ (e & (f ^ g))) &+ kk[i] &+ w[i]
            let t2 = (rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)) &+ ((a & b) | (c & (a | b)))
            h = g; g = f; f = e; e = d &+ t1; d = c; c = b; b = a; a = t1 &+ t2
        }
        return [a, b, c, d, e, f, g, h]
    }

    private static func buyuk(_ v: [UInt8], _ i: Int, _ n: Int) -> UInt32 {
        var x: UInt32 = 0
        for j in 0..<n { x = x << 8 | UInt32(v[i + j]) }
        return x
    }

    private static func baslangic(_ v: [UInt8]) -> [UInt32] {
        var w = [UInt32](repeating: 0, count: 14) + [buyuk(v, 0, 3), buyuk(v, 3, 4)]
        for i in 16..<30 {
            var deger = cizelge[i - 16]
            if i - 2 >= 14 { deger = deger &+ (i == 16 ? (s1(w[i - 2]) ^ sigma1Ayar) : s1(w[i - 2])) }
            if i - 7 >= 14 { deger = deger &+ w[i - 7] }
            if i - 15 >= 14 { deger = deger &+ (i == 29 ? (s0(w[i - 15]) ^ sigma0Ayar) : s0(w[i - 15])) }
            w.append(deger)
        }
        w.append(s1(w[28]) &+ w[23] &+ s0(w[15]) &+ w[14] &+ ayar &- k[14])
        genislet(&w, ilkKelime: 31)
        let calisan = turlar(durum, w, ilkTur: 14)
        return zip(ilk, calisan).map { $0 &+ $1 }
    }

    static func sha(_ v: [UInt8]) -> [UInt8] {
        let boy = 57 + v.count
        var dolgu = Array(v[7...]) + [0x80]
        dolgu += [UInt8](repeating: 0, count: ((55 - boy) % 64 + 64) % 64)
        let bit = UInt64(boy * 8)
        dolgu += (0..<8).map { UInt8(truncatingIfNeeded: bit >> (56 - 8 * $0)) }
        var st = baslangic(Array(v[0..<7]))
        var o = 0
        while o < dolgu.count {
            var w = (0..<16).map { buyuk(dolgu, o + 4 * $0, 4) }
            genislet(&w)
            st = zip(st, turlar(st, w)).map { $0 &+ $1 }
            o += 64
        }
        return st.flatMap { x in (0..<4).map { UInt8(truncatingIfNeeded: x >> (24 - 8 * $0)) } }
    }

    private static func kucuk(_ v: [UInt8], _ i: Int) -> UInt32 {
        UInt32(v[i]) | UInt32(v[i + 1]) << 8 | UInt32(v[i + 2]) << 16 | UInt32(v[i + 3]) << 24
    }

    static func cs64(_ v: [UInt8], _ ozet: [UInt8]) -> (UInt32, UInt32) {
        let ka = kucuk(ozet, 0) | 1, kb = kucuk(ozet, 4) | 1
        let carpanlar = [ka &* cs64Carpan, kb &* cs64Carpan]
        var terimler = cs64Katsayi.enumerated().map { $0.element.0 &* carpanlar[$0.offset % 2] }
        var kaymalar = cs64Katsayi.map { $0.1 }
        var veri: [UInt8] = [0] + v
        veri += [UInt8](repeating: 0, count: (4 - veri.count % 4) % 4)
        var kelimeler = stride(from: 0, to: veri.count, by: 4).map { kucuk(veri, $0) }
        if kelimeler.count % 2 == 1 { kelimeler.append(0) }
        for (i, kelime) in kelimeler.enumerated() {
            var terim = kelime &* (i % 2 == 0 ? ka : kb)
            var kayma = rol16(kelime) &* (i % 2 == 0 ? 0xEF0569FB : 0xC31713DB)
            if i == 0 { terim = terim &+ cs64Ayar0 &* carpanlar[0]; kayma = kayma &+ cs64Ayar1 }
            terimler.append(terim)
            kaymalar.append(kayma)
        }
        var takasToplam: UInt32 = 0, takasSon: UInt32 = 0, st: UInt32 = 0, toplam: UInt32 = 0
        for i in stride(from: 0, to: terimler.count, by: 2) {
            let x = terimler[i], y = terimler[i + 1]
            var t = rol16(kaymalar[i] &+ x)
            var q = t &* 0x76F50F34
            takasToplam = takasToplam &+ (rol16(q) &* 0xC3EFEA97 &+ q)
            t = rol16(kaymalar[i + 1] &+ y)
            q = t &* 0x1881CE3C
            takasSon = rol16(q) &* 0x35BD1EC9 &+ q
            takasToplam = takasToplam &+ takasSon
            st = st &* ka &+ x
            st = rol16(st) &* 0xCF98B111
            st = rol16(st) &* 0x87085B9F
            st = rol16(st) &* 0x12CEB96D
            st = rol16(st) &* 0x257E1D83
            toplam = toplam &+ st
            var u = st &* kb &+ y
            u = rol16(u) &* 0xA27416F5
            u = rol16(u) &* 0xD38396FF
            st = rol16(rol16(u) &* 0x7C932B89) &* 0xBFA49F69
            toplam = toplam &+ st
        }
        return (takasSon ^ st, takasToplam ^ toplam)
    }

    static func uret(unix: Double) -> String {
        var t = unix + 11_644_473_600
        t -= t.truncatingRemainder(dividingBy: 300)
        t *= 1e9 / 100
        let v = Array((String(format: "%.0f", t) + istemci).utf8)
        let ozet = sha(v)
        let (c1, c2) = cs64(v, ozet)
        let kucukBayt: (UInt32) -> String = { x in (0..<4).map { String(format: "%02X", UInt8(truncatingIfNeeded: x >> (8 * $0))) }.joined() }
        return kucukBayt(c1) + kucukBayt(c2) + "-" + ozet.map { String(format: "%02X", $0) }.joined()
    }
}
