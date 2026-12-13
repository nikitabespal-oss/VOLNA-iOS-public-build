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
    func testLineLyricsProduceIndividualWordWindowsWithoutClaimingSourceTiming() {
        let lyrics = LyricsParser.parse("[00:10]Мы слушаем музыку\n[00:16]Дальше")
        let words = lyrics.wordSegments(line: 0, duration: 30)
        XCTAssertTrue(lyrics.estimatedWordTiming)
        XCTAssertFalse(lyrics.wordSynchronized)
        XCTAssertEqual(words.map(\.text).joined(), "Мы слушаем музыку")
        XCTAssertEqual(words.count, 3)
        XCTAssertEqual(words[0].start, 10)
        XCTAssertLessThanOrEqual(words.last!.end, 16)
        XCTAssertEqual(words[0].progress(at: words[1].start), 1)
        XCTAssertEqual(words[2].progress(at: words[0].start), 0)
        XCTAssertEqual(words[1].progress(at: (words[1].start + words[1].end) / 2), 0.5, accuracy: 0.001)
    }
    func testWordEndMarkerDoesNotStretchAcrossInstrumentalGap() {
        let lyrics = LyricsParser.parse("[00:10]<00:10>Пой <00:11>со <00:12>мной<00:13>\n[00:30]Дальше")
        XCTAssertEqual(lyrics.wordSegments(line: 0, duration: 60).last?.end, 13)
        XCTAssertEqual(lyrics.wordProgress(line: 0, word: 2, at: 14, duration: 60), 1)
        XCTAssertTrue(lyrics.estimatedWordTiming, "Mixed documents include a line-only row")
    }
    func testEstimatedWordsDoNotInventTimingForPlainTextOrStretchLongGaps() {
        XCTAssertTrue(LyricsParser.parse("Просто слова").wordSegments(line: 0, duration: 180).isEmpty)
        let lyrics = LyricsParser.parse("[00:10]Два слова\n[01:00]После проигрыша")
        XCTAssertLessThan(lyrics.wordSegments(line: 0, duration: 90).last!.end, 16)
        XCTAssertEqual(lyrics.wordSegments(line: 0, duration: 90).first!.progress(at: .nan), 0)
    }

}
