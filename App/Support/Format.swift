import Foundation

enum Format {
    /// Arabic words with 0-9 digits, so times and dates read the same everywhere.
    static let locale = Locale(identifier: "ar@numbers=latn")

    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds)
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    static func minutes(_ n: Int) -> String { count(n, one: "دقيقة", two: "دقيقتان", few: "دقائق", many: "دقيقة") }
    static func hours(_ n: Int) -> String { count(n, one: "ساعة", two: "ساعتان", few: "ساعات", many: "ساعة") }
    static func files(_ n: Int) -> String { count(n, one: "ملف", two: "ملفان", few: "ملفات", many: "ملفًا") }
    static func episodes(_ n: Int) -> String { count(n, one: "حلقة", two: "حلقتان", few: "حلقات", many: "حلقة") }

    static func count(_ n: Int, one: String, two: String, few: String, many: String) -> String {
        switch n {
        case 1: return "\(one) واحدة".replacingOccurrences(of: "ملف واحدة", with: "ملف واحد")
        case 2: return two
        default: return (3...10).contains(n % 100) ? "\(n) \(few)" : "\(n) \(many)"
        }
    }

    static func length(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "" }
        let total = max(1, Int((seconds / 60).rounded()))
        let (h, m) = (total / 60, total % 60)
        if h == 0 { return minutes(m) }
        return m == 0 ? hours(h) : "\(hours(h)) و\(minutes(m))"
    }

    static func speed(_ value: Double) -> String {
        let text = String(format: "%.2f", value)
        let short = text.hasSuffix("00") ? String(text.dropLast(3)) : text.hasSuffix("0") ? String(text.dropLast()) : text
        return short + "×"
    }

    static func day(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "اليوم" }
        if Calendar.current.isDateInYesterday(date) { return "أمس" }
        let sameYear = Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
        let style = Date.FormatStyle(locale: locale).day().month(.wide)
        return date.formatted(sameYear ? style : style.year())
    }

    static func bytes(_ count: Int64) -> String {
        count.formatted(.byteCount(style: .file).locale(locale))
    }
}

/// Old Arabic MP3 files often hold their tags in Windows-1256, which every reader
/// shows as "ãÍÇÖÑÉ". This turns such text back into Arabic and leaves the rest alone.
enum ArabicText {
    static func repair(_ text: String) -> String {
        let suspicious = text.unicodeScalars.filter { (0xC0...0xFF).contains($0.value) }.count
        guard suspicious >= 2, text.unicodeScalars.allSatisfy({ $0.value < 0x100 }),
              let raw = text.data(using: .isoLatin1) else { return text }
        let windowsArabic = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsArabic.rawValue)))
        guard let fixed = String(data: raw, encoding: windowsArabic) else { return text }
        let letters = text.filter(\.isLetter).count
        let arabic = fixed.unicodeScalars.filter { (0x0600...0x06FF).contains($0.value) }.count
        // French or German names have a few accented letters among many plain ones.
        return arabic * 2 > letters ? fixed : text
    }
}
