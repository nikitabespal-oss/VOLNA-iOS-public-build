import XCTest
#if canImport(VolnaCore)
@testable import VolnaCore
#else
@testable import Volna
#endif

final class LyricsTests: XCTestCase {
    func testFractionPrecisionAndBackwardSeek() {
        let lyrics = LyricsParser.parse("[00:01.5]Первая\n[00:03.025]Вторая\n[00:05]Третья")
        XCTAssertNil(lyrics.activeIndex(at: 0))
        XCTAssertEqual(lyrics.activeIndex(at: 3.025), 1)
        XCTAssertEqual(lyrics.activeIndex(at: 1.6), 0)
        XCTAssertEqual(lyrics.lines[1].start!, 3.025, accuracy: 0.0001)
    }
    func testMultipleStampsMetadataOffsetAndInstrumentalGap() {
        let lyrics = LyricsParser.parse("[ti:Test]\n[offset:-250]\n[00:10][00:20]Припев\n[00:15]\n[00:01]Начало")
        XCTAssertEqual(lyrics.lines.map(\.text), ["Начало", "Припев", "", "Припев"])
        XCTAssertEqual(lyrics.lines[1].start, 9.75)
        XCTAssertEqual(lyrics.activeIndex(at: 15), 2)
        XCTAssertEqual(lyrics.activeIndex(at: 9.5, adjustment: 0.3), 1)
    }
    func testEnhancedWordsAndSeekProgress() {
        let lyrics = LyricsParser.parse("[00:10]<00:10>Первое <00:11.5>слово\n[00:13]Дальше")
        XCTAssertTrue(lyrics.wordSynchronized)
        XCTAssertEqual(lyrics.lines[0].text, "Первое слово")
        XCTAssertEqual(lyrics.wordProgress(line: 0, word: 0, at: 10.75, duration: 30), 0.5, accuracy: 0.001)
        XCTAssertEqual(lyrics.wordProgress(line: 0, word: 1, at: 9, duration: 30), 0)
        XCTAssertEqual(lyrics.wordProgress(line: 0, word: 1, at: 14, duration: 30), 1)
    }
    func testPlainTextNeverPretendsToBeKaraoke() {
        let lyrics = LyricsParser.parse("Строка один\nСтрока два")
        XCTAssertFalse(lyrics.synchronized)
        XCTAssertFalse(lyrics.wordSynchronized)
        XCTAssertNil(lyrics.activeIndex(at: 100))
        XCTAssertEqual(lyrics.lines.count, 2)
    }
    func testOutOfOrderWordsFallBackToLineSync() {
        let lyrics = LyricsParser.parse("[00:01]<00:03>раз <00:02>два")
        XCTAssertTrue(lyrics.synchronized)
        XCTAssertFalse(lyrics.wordSynchronized)
    }
    func testEmptyAndNonFinitePositions() {
        XCTAssertTrue(LyricsParser.parse("").isEmpty)
        XCTAssertTrue(LyricsParser.parse("[ar:Artist]").isEmpty)
        XCTAssertNil(LyricsParser.parse("[00:01]Слова").activeIndex(at: .nan))
    }
}
