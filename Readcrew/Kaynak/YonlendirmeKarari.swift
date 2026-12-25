import Foundation

enum Yonlendirme: Equatable {
    case icerde
    case disarida(URL)
    case engelle
}

/// Uygulama yalnız bizim adlarımızı (App-Bound Domains) içerde açar; öbür sitelere giden bağlantılar Safari'de açılır.
enum YonlendirmeKarari {
    static let disaridaAcilanSemalar: Set<String> = ["mailto", "tel", "sms", "facetime", "facetime-audio", "itms-apps", "maps"]
    static let icerdeKalanSemalar: Set<String> = ["about", "blob", "data", "javascript"]

    static func karar(url: URL?, anaCerceve: Bool, yeniPencere: Bool) -> Yonlendirme {
        guard let url = url, let sema = url.scheme?.lowercased() else { return .engelle }
        if sema == "http" || sema == "https" {
            if yeniPencere { return .disarida(url) }
            if Ayarlar.bizimMi(url) { return .icerde }
            return anaCerceve ? .disarida(url) : .icerde
        }
        if icerdeKalanSemalar.contains(sema) { return yeniPencere ? .engelle : .icerde }
        if disaridaAcilanSemalar.contains(sema) { return .disarida(url) }
        return .engelle
    }
}
