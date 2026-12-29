import Foundation
import Testing
@testable import MyPod

struct TextTests {
    @Test func times() {
        #expect(Format.clock(0) == "0:00")
        #expect(Format.clock(65.9) == "1:05")
        #expect(Format.clock(3723) == "1:02:03")
        #expect(Format.clock(.nan) == "0:00")
        #expect(Format.speed(1) == "1×")
        #expect(Format.speed(1.5) == "1.5×")
        #expect(Format.speed(1.25) == "1.25×")
    }

    @Test func arabicCounting() {
        #expect(Format.minutes(1) == "دقيقة واحدة")
        #expect(Format.minutes(2) == "دقيقتان")
        #expect(Format.minutes(5) == "5 دقائق")
        #expect(Format.minutes(30) == "30 دقيقة")
        #expect(Format.files(1) == "ملف واحد")
        #expect(Format.length(5400) == "ساعة واحدة و30 دقيقة")
    }

    @Test func repairsOldArabicTags() {
        #expect(ArabicText.repair("ãÍÇÖÑÉ") == "محاضرة")
        #expect(ArabicText.repair("محاضرة") == "محاضرة")
        #expect(ArabicText.repair("Beyoncé - Déjà Vu") == "Beyoncé - Déjà Vu")
    }
}
