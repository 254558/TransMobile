import Foundation

/// 模型偶尔会把 JSON 包在 ``` 围栏或说明文字里；这里剥出最外层的一对花括号。
enum JSONPayload {
    static func data(from content: String) -> Data? {
        var text = content.trimmingCharacters(in: .whitespacesAndNewlines)

        // ```json\n{...}\n``` 或 ```\n{...}\n```
        if text.hasPrefix("```") {
            if let firstNewline = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: firstNewline)...])
            }
            if let closing = text.range(of: "```", options: .backwards) {
                text = String(text[..<closing.lowerBound])
            }
        }

        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"),
              start <= end else { return nil }
        return String(text[start...end]).data(using: .utf8)
    }
}
