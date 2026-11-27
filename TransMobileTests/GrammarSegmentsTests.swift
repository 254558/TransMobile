import XCTest

final class GrammarSegmentsTests: XCTestCase {

    private func resolved(_ text: String, _ marks: [(kind: String, text: String)]) -> [(kind: String, text: String)] {
        let marks = marks.map { GrammarMark(text: $0.text, kind: $0.kind) }
        let ns = text as NSString
        return GrammarSegments.resolve(text: text, marks: marks).map {
            (kind: $0.kind, text: ns.substring(with: $0.range))
        }
    }

    // MARK: 定位

    func testRepeatedPhraseMarksBothOccurrences() {
        let text = "I put the book on the table and the pen on the table."
        let out = resolved(text, [("preposition", "on the table"), ("preposition", "on the table")])
        XCTAssertEqual(out.count, 2)
        XCTAssertEqual(out.map(\.text), ["on the table", "on the table"])

        // 两处不能是同一个位置
        let marks = [GrammarMark(text: "on the table", kind: "preposition"),
                     GrammarMark(text: "on the table", kind: "preposition")]
        let ranges = GrammarSegments.resolve(text: text, marks: marks).map(\.range)
        XCTAssertEqual(ranges.count, 2)
        XCTAssertNotEqual(ranges[0], ranges[1])
        XCTAssertGreaterThan(ranges[1].location, ranges[0].location)
    }

    func testDuplicateMarkWithSingleOccurrenceDrawnOnce() {
        let out = resolved("I sat in the cafe.", [("preposition", "in the cafe"), ("preposition", "in the cafe")])
        XCTAssertEqual(out.count, 1)
    }

    func testCaseInsensitiveFallback() {
        let out = resolved("Because it rained, we stayed home.", [("connector", "because")])
        XCTAssertEqual(out.map(\.text), ["Because"])
    }

    func testCurlyQuoteNormalization() {
        let out = resolved("I’m sitting here.", [("verb", "I'm sitting")])
        XCTAssertEqual(out.map(\.text), ["I’m sitting"])
    }

    func testUnknownTextIgnored() {
        let out = resolved("I am sitting here.", [("verb", "dancing")])
        XCTAssertTrue(out.isEmpty)
    }

    // MARK: 校验

    func testNestedPrepositionKeepsOuterOnly() {
        let out = resolved("I am on my way to work now.",
                           [("preposition", "on my way to work"), ("preposition", "to work")])
        XCTAssertEqual(out.map(\.text), ["on my way to work"])
    }

    func testNestedNonfiniteKeepsOuterOnly() {
        let out = resolved("I want to stay and watch.",
                           [("nonfinite", "to stay and watch"), ("nonfinite", "to stay")])
        XCTAssertEqual(out.map(\.text), ["to stay and watch"])
    }

    func testConnectorInsidePrepositionDropped() {
        let out = resolved("We talked after dinner.", [("preposition", "after dinner"), ("connector", "after")])
        XCTAssertEqual(out.map(\.kind), ["preposition"])
    }

    func testConnectorClauseTrimmedToWord() {
        let out = resolved("I know the man who you met.", [("connector", "who you met")])
        XCTAssertEqual(out.map(\.text), ["who"])
    }

    func testInvalidPrepositionRejected() {
        XCTAssertTrue(resolved("I saw him last year.", [("preposition", "last year")]).isEmpty)
        XCTAssertTrue(resolved("Come with me.", [("preposition", "me")]).isEmpty)
    }

    func testSubjectPronounStripped() {
        let out = resolved("I am sitting here.", [("verb", "I am sitting")])
        XCTAssertEqual(out.map(\.text), ["am sitting"])
    }

    func testContractionPronounKept() {
        let out = resolved("I'm sitting here.", [("verb", "I'm sitting")])
        XCTAssertEqual(out.map(\.text), ["I'm sitting"])
    }

    func testContractionSuffixExpandedToPreviousWord() {
        let out = resolved("Please close the window; it's a bit windy.", [("verb", "'s")])
        XCTAssertEqual(out.map(\.text), ["it's"])
    }

    func testToInfinitiveIsNotPreposition() {
        XCTAssertTrue(resolved("I want to work from home.", [("preposition", "to work")]).isEmpty)
        XCTAssertTrue(resolved("She has to go now.", [("preposition", "to go")]).isEmpty)
    }

    func testToPlaceIsStillPreposition() {
        let out = resolved("I walk to work every day.", [("preposition", "to work")])
        XCTAssertEqual(out.map(\.text), ["to work"])
    }

    func testPrepositionWithNestedNonfiniteKept() {
        // 非谓语里独立的动名词要保留（after finishing work 的外层介词 + 里面动名词）
        let out = resolved("I left after finishing work.",
                           [("preposition", "after finishing work"), ("nonfinite", "finishing work")])
        XCTAssertEqual(out.map(\.kind), ["preposition", "nonfinite"])
    }

    func testPrepositionInsideNonfiniteDropped() {
        let out = resolved("He gets up early to go to work.",
                           [("nonfinite", "to go to work"), ("preposition", "to work")])
        XCTAssertEqual(out.map(\.kind), ["nonfinite"])
    }

    // MARK: 排版

    func testWrappedMarkProducesOneSegmentPerLine() {
        let text = "I am sitting in the cafe near the office waiting for a friend."
        let marks = [GrammarMark(text: "waiting for a friend", kind: "nonfinite")]
        let segments = GrammarSegments.build(text: text, marks: marks, width: 90,
                                             fontSize: 16, lineSpacing: 4,
                                             fontName: "NonexistentFont")
        XCTAssertGreaterThanOrEqual(segments.count, 2)
        XCTAssertTrue(segments.allSatisfy { $0.kind == "nonfinite" })
        // 每段都记着自己是一共几段里的第几段，画框时首尾才能开口
        XCTAssertEqual(segments.map(\.fragmentIndex), Array(0..<segments.count))
        XCTAssertTrue(segments.allSatisfy { $0.fragmentCount == segments.count })
    }
}
