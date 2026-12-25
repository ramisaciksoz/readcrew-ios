import UIKit
import WebKit

/// Sayfanın indirdiği dosyalar (kitabın EPUB'u, sohbetteki fotoğraf; `<a download>` ve blob: adresleri):
/// geçici klasöre iner, sonra paylaşma penceresi açılır (Dosyalar'a kaydet, Kitaplar, Fotoğraflar'a kaydet…).
final class Indirici: NSObject, WKDownloadDelegate {
    weak var sahip: AnaGorunumDenetleyici?
    private var hedefler: [ObjectIdentifier: URL] = [:]

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        do {
            let yol = try GeciciDosya.yeniYol(ad: suggestedFilename)
            hedefler[ObjectIdentifier(download)] = yol
            completionHandler(yol)
        } catch {
            completionHandler(nil)
        }
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let yol = hedefler.removeValue(forKey: ObjectIdentifier(download)) else { return }
        sahip?.paylas(yol) { _ in }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        hedefler.removeValue(forKey: ObjectIdentifier(download))
        sahip?.uyari(Metin.sec(tr: "Dosya indirilemedi.", en: "The file could not be downloaded."))
    }
}
