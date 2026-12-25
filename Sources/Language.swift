import Foundation

/// Türkçe Mac'te Türkçe, diğerlerinde İngilizce. Sistem Ayarları > Genel > Dil ve Bölge >
/// Uygulamalar'dan yalnızca bu uygulama için de değiştirilebilir.
let isTurkish = Locale.preferredLanguages.first?.lowercased().hasPrefix("tr") ?? false

func L(_ turkish: String, _ english: String) -> String { isTurkish ? turkish : english }

private let numbers = Locale(identifier: isTurkish ? "tr_TR" : "en_US")

func bytes(_ n: Int64) -> String {
    n.formatted(ByteCountFormatStyle(style: .file, spellsOutZero: false, locale: numbers))
}

/// 0.21 → "%21" / "21%"
func percent(_ v: Double, digits: Int = 0) -> String {
    let n = String(format: "%.\(digits)f", locale: numbers, v * 100)
    return isTurkish ? "%" + n : n + "%"
}
