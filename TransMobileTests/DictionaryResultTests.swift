import XCTest

final class DictionaryResultTests: XCTestCase {
    func testDecodesFullPayload() throws {
        let json = #"{"word":"grab","phonetic":"/ɡræb/","pos":"v.","meaning":"抓住","example":"Grab a seat.","example_translation":"找个位子坐。"}"#
        let r = try JSONDecoder().decode(DictionaryResult.self, from: Data(json.utf8))
        XCTAssertEqual(r.word, "grab")
        XCTAssertEqual(r.phonetic, "/ɡræb/")
        XCTAssertEqual(r.meaning, "抓住")
        XCTAssertEqual(r.exampleTranslation, "找个位子坐。")
    }

    func testToleratesMissingFields() throws {
        let r = try JSONDecoder().decode(DictionaryResult.self, from: Data(#"{"word":"ok"}"#.utf8))
        XCTAssertEqual(r.word, "ok")
        XCTAssertEqual(r.phonetic, "")
        XCTAssertEqual(r.meaning, "")
    }

    func testOfflineEntryConstruction() {
        let r = DictionaryResult(word: "x", phonetic: "", pos: "",
                                 meaning: "本地词库未收录", example: "", exampleTranslation: "")
        XCTAssertEqual(r.meaning, "本地词库未收录")
    }
}
