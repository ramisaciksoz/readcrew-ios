import Foundation

enum DosyaAdi {
    static func temizle(_ ad: String) -> String {
        let yasak = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.controlCharacters).union(.newlines)
        var temiz = ad.components(separatedBy: yasak).joined(separator: "-")
        temiz = temiz.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        if temiz.count > 120 {
            let uzanti = (temiz as NSString).pathExtension
            let govde = String((temiz as NSString).deletingPathExtension.prefix(110))
            temiz = uzanti.isEmpty ? govde : "\(govde).\(uzanti)"
        }
        return temiz.isEmpty ? "dosya" : temiz
    }
}

enum GeciciDosya {
    static func yeniYol(ad: String) throws -> URL {
        let klasor = FileManager.default.temporaryDirectory
            .appendingPathComponent("indirilen", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: klasor, withIntermediateDirectories: true)
        return klasor.appendingPathComponent(DosyaAdi.temizle(ad), isDirectory: false)
    }

    static func eskileriSil() {
        let kok = FileManager.default.temporaryDirectory.appendingPathComponent("indirilen", isDirectory: true)
        try? FileManager.default.removeItem(at: kok)
    }
}
