import Foundation
import os
import UIKit
import WebKit

/// Gelen kitap dosyasının çeşidi: sitenin hangi gizli dosya girdisine gittiği (bugünkü sitede).
enum DosyaCesidi: String {
    case epub, pdf, metin

    var girdi: String {
        switch self {
        case .epub: return "kitap_dosya"
        case .pdf: return "pdf_dosya"
        case .metin: return "metin_dosya"
        }
    }
}

/// Başka bir uygulamadan "Readcrew'da aç" ya da paylaşımla gelen kitap dosyası (EPUB, PDF, metin). iOS dosyayı
/// uygulamanın Documents/Inbox'ına kopyalar (Info.plist › LSSupportsOpeningDocumentsInPlace = NO). Dosya parça parça
/// sayfaya verilir, sayfada File olur ve window'a iptal edilebilir "readcrew-dosya" olayı gider
/// (detail: { dosya, cesit: "epub" | "pdf" | "metin" }). Sayfa preventDefault ile üstlenmezse dosya sitenin kendi gizli
/// girdisine (#kitap_dosya, #pdf_dosya, #metin_dosya) konup "change" verilir: bugünkü sitede de çalışır.
final class GelenDosya {
    static let parcaBoyu = 1_500_000  // bayt; base64'te ~2 MB
    static let enBuyuk = 200 * 1024 * 1024
    static let hazirDenemesi = 40  // 40 × 0,5 sn: sayfa (ve girdisi) hazır olana dek

    weak var sahip: AnaGorunumDenetleyici?
    private var kuyruk: [URL] = []
    private var gonderiyor = false
    private var sayfaHazir = false
    private let gunluk = Logger(subsystem: Ayarlar.kimlik, category: "dosya")

    /// Sayfanın betiklerinden önce (yalnız ana çerçevede): parçaları toplayıp File yapan küçük yardımcı.
    static let betik = """
(function () {
  if (window.__readcrewDosya) return;
  var parcalar = {};
  var cevir = function (b64) {
    var ikili = atob(b64), dizi = new Uint8Array(ikili.length);
    for (var i = 0; i < ikili.length; i++) dizi[i] = ikili.charCodeAt(i);
    return dizi;
  };
  Object.defineProperty(window, '__readcrewDosya', { value: Object.freeze({
    bas: function (id) { parcalar[id] = []; return true; },
    ekle: function (id, b64) { var l = parcalar[id]; if (!l) return false; l.push(cevir(b64)); return true; },
    birak: function (id) { delete parcalar[id]; return true; },
    // Dosya bitince: iptal edilebilir "readcrew-dosya" olayı; sayfa üstlenmezse sitenin kendi gizli dosya girdisi.
    // Dönüş: 'sayfa' | 'girdi' | 'hazir-degil' (parçalar saklanır, yeniden denenir) | 'yok' (parçalar gitti) | 'girdi-hata'
    bitir: function (id, ad, tur, cesit, girdiAdi) {
      var l = parcalar[id];
      if (!l) return 'yok';
      var girdi = document.getElementById(girdiAdi);
      if (document.readyState !== 'complete' || !girdi) return 'hazir-degil';
      delete parcalar[id];
      var dosya = new File(l, ad, { type: tur });
      var olay = new CustomEvent('readcrew-dosya', { detail: { dosya: dosya, cesit: cesit }, cancelable: true });
      if (!window.dispatchEvent(olay)) return 'sayfa';
      try {
        var dt = new DataTransfer();
        dt.items.add(dosya);
        girdi.files = dt.files;
      } catch (e) { return 'girdi-hata'; }
      girdi.dispatchEvent(new Event('change', { bubbles: true }));
      return 'girdi';
    }
  }) });
})();
"""

    static func turu(_ url: URL) -> (cesit: DosyaCesidi, mime: String)? {
        switch url.pathExtension.lowercased() {
        case "epub": return (.epub, "application/epub+zip")
        case "pdf": return (.pdf, "application/pdf")
        case "txt": return (.metin, "text/plain")
        case "md", "markdown": return (.metin, "text/markdown")
        case "html", "htm": return (.metin, "text/html")
        case "xhtml": return (.metin, "application/xhtml+xml")
        case "rtf": return (.metin, "application/rtf")
        case "docx": return (.metin, "application/vnd.openxmlformats-officedocument.wordprocessingml.document")
        case "odt": return (.metin, "application/vnd.oasis.opendocument.text")
        default: return nil
        }
    }

    static func parcalar(_ boyut: Int, parca: Int = parcaBoyu) -> [Range<Int>] {
        guard boyut > 0, parca > 0 else { return [] }
        return stride(from: 0, to: boyut, by: parca).map { $0 ..< min($0 + parca, boyut) }
    }

    func ac(_ url: URL) {
        kuyruk.append(url)
        siradaki()
    }

    func sayfaYuklendi() {
        sayfaHazir = true
        siradaki()
    }

    private func siradaki() {
        guard !gonderiyor, sayfaHazir, let url = kuyruk.first, let sahip = sahip, let web = sahip.webView else { return }
        // Kitap ekleme Kitaplık sayfasında (/oku): başka bir sayfadaysak önce oraya.
        if !Ayarlar.bizimMi(web.url) || web.url?.path != Ayarlar.baslangicYolu {
            sayfaHazir = false
            sahip.yukle(adres: Ayarlar.baslangicAdresi)
            return
        }
        gonderiyor = true
        DispatchQueue.global(qos: .userInitiated).async {
            let erisim = url.startAccessingSecurityScopedResource()
            let veri = try? Data(contentsOf: url, options: .mappedIfSafe)
            if erisim { url.stopAccessingSecurityScopedResource() }
            DispatchQueue.main.async { self.okundu(url, veri) }
        }
    }

    private func okundu(_ url: URL, _ veri: Data?) {
        let ad = url.lastPathComponent
        guard let tur = GelenDosya.turu(url) else {
            return bitti(url, hata: Metin.sec(tr: "Bu dosya türü Readcrew'da açılamıyor: \(ad)", en: "Readcrew can't open this type of file: \(ad)"))
        }
        guard let veri = veri, !veri.isEmpty else {
            return bitti(url, hata: Metin.sec(tr: "Dosya okunamadı: \(ad)", en: "Couldn't read the file: \(ad)"))
        }
        guard veri.count <= GelenDosya.enBuyuk else {
            return bitti(url, hata: Metin.sec(tr: "Dosya çok büyük (en çok 200 MB): \(ad)", en: "The file is too large (200 MB at most): \(ad)"))
        }
        gunluk.info("gelen dosya: \(ad, privacy: .public) \(veri.count) bayt")
        sahip?.denemeModu?.kaydet(olay: "gelenDosya", deger: "\(tur.cesit.rawValue) \(veri.count)")
        gonder(url, veri: veri, ad: ad, tur: tur, yenidenGonderim: 0)
    }

    private func calistir(_ govde: String, _ girdiler: [String: Any], _ bitti: @escaping (Any?) -> Void) {
        guard let web = sahip?.webView else { return bitti(nil) }
        web.callAsyncJavaScript(govde, arguments: girdiler, in: nil, in: .page) { sonuc in
            if case let .success(deger) = sonuc { bitti(deger) } else { bitti(nil) }
        }
    }

    private func gonder(_ url: URL, veri: Data, ad: String, tur: (cesit: DosyaCesidi, mime: String), yenidenGonderim: Int) {
        let id = UUID().uuidString
        let parcalar = GelenDosya.parcalar(veri.count)
        calistir("return window.__readcrewDosya ? __readcrewDosya.bas(id) : false;", ["id": id]) { [weak self] tamam in
            guard let self = self else { return }
            guard (tamam as? Bool) == true else {
                return self.bitti(url, hata: Metin.sec(tr: "Dosya sayfaya verilemedi: \(ad)", en: "Couldn't hand the file to the page: \(ad)"))
            }
            self.parcaGonder(id: id, veri: veri, parcalar: parcalar, sira: 0) { gitti in
                guard gitti else {
                    return self.bitti(url, hata: Metin.sec(tr: "Dosya sayfaya verilemedi: \(ad)", en: "Couldn't hand the file to the page: \(ad)"))
                }
                self.bitir(url, id: id, veri: veri, ad: ad, tur: tur, deneme: 0, yenidenGonderim: yenidenGonderim)
            }
        }
    }

    private func parcaGonder(id: String, veri: Data, parcalar: [Range<Int>], sira: Int, bitti: @escaping (Bool) -> Void) {
        guard sira < parcalar.count else { return bitti(true) }
        let b64 = veri.subdata(in: parcalar[sira]).base64EncodedString()
        calistir("return __readcrewDosya.ekle(id, b64);", ["id": id, "b64": b64]) { [weak self] tamam in
            guard (tamam as? Bool) == true else { return bitti(false) }
            self?.parcaGonder(id: id, veri: veri, parcalar: parcalar, sira: sira + 1, bitti: bitti)
        }
    }

    private func bitir(_ url: URL, id: String, veri: Data, ad: String, tur: (cesit: DosyaCesidi, mime: String), deneme: Int, yenidenGonderim: Int) {
        let girdiler: [String: Any] = ["id": id, "ad": ad, "tur": tur.mime, "cesit": tur.cesit.rawValue, "girdi": tur.cesit.girdi]
        calistir("return __readcrewDosya.bitir(id, ad, tur, cesit, girdi);", girdiler) { [weak self] sonuc in
            guard let self = self else { return }
            switch sonuc as? String {
            case "sayfa", "girdi":
                self.gunluk.info("dosya sayfaya verildi (\(sonuc as? String ?? "", privacy: .public))")
                self.sahip?.denemeModu?.kaydet(olay: "gelenDosyaVerildi", deger: sonuc as? String ?? "")
                self.bitti(url, hata: nil)
            case "hazir-degil" where deneme < GelenDosya.hazirDenemesi:
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self.bitir(url, id: id, veri: veri, ad: ad, tur: tur, deneme: deneme + 1, yenidenGonderim: yenidenGonderim)
                }
            case "yok" where yenidenGonderim < 2:  // sayfa bu arada yenilendi: baştan
                self.gonder(url, veri: veri, ad: ad, tur: tur, yenidenGonderim: yenidenGonderim + 1)
            default:
                self.calistir("return window.__readcrewDosya ? __readcrewDosya.birak(id) : true;", ["id": id]) { _ in }
                self.bitti(url, hata: Metin.sec(tr: "Dosya açılamadı: \(ad). Kitaplık › Kitap ekle'den yeniden dene.",
                                                en: "Couldn't open the file: \(ad). Try again from Library › Add book."))
            }
        }
    }

    private func bitti(_ url: URL, hata: String?) {
        if let hata = hata {
            gunluk.error("gelen dosya: \(hata, privacy: .public)")
            sahip?.uyari(hata)
        }
        // iOS'un Inbox'a koyduğu kopya: sayfaya verildikten (ya da verilemedikten) sonra silinir.
        if url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) }
        if !kuyruk.isEmpty { kuyruk.removeFirst() }
        gonderiyor = false
        siradaki()
    }
}
