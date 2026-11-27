import XCTest

final class JSONPayloadTests: XCTestCase {
    private struct Payload: Decodable {
        let translation: String
    }

    private func decode(_ content: String) -> String? {
        guard let data = JSONPayload.data(from: content) else { return nil }
        return try? JSONDecoder().decode(Payload.self, from: data).translation
    }

    func testPlainJSON() {
        XCTAssertEqual(decode(#"{"translation":"你好"}"#), "你好")
    }

    func testFencedJSON() {
        let content = """
        ```json
        {"translation":"你好"}
        ```
        """
        XCTAssertEqual(decode(content), "你好")
    }

    func testProseWrappedJSON() {
        let content = "好的，结果如下：\n{\"translation\":\"你好\"}\n希望有帮助。"
        XCTAssertEqual(decode(content), "你好")
    }

    func testNestedBracesAndTrailingText() {
        let content = #"{"translation":"a {b} c"} 多余的话"#
        XCTAssertEqual(decode(content), "a {b} c")
    }

    func testNoJSON() {
        XCTAssertNil(JSONPayload.data(from: "模型直接回了一句话"))
    }
}
