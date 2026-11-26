import Foundation

/// 例句里的语法标注：引导词用荧光笔块，谓语动词用圈，介词短语用下划线，非谓语用方框
struct GrammarMark: Codable, Equatable, Identifiable {
    var text: String
    var kind: String   // "verb" | "preposition" | "connector" | "nonfinite"

    var id: String { text + "|" + kind }

    enum CodingKeys: String, CodingKey { case text, kind }

    init(text: String, kind: String) {
        self.text = text
        self.kind = kind
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.text = (try? c.decode(String.self, forKey: .text)) ?? ""
        self.kind = (try? c.decode(String.self, forKey: .kind)) ?? ""
    }
}

/// 查词结果：模型返回可能缺字段，解码时全部宽容处理
struct DictionaryResult: Codable, Equatable {
    var word: String
    var phonetic: String
    var pos: String
    var meaning: String
    var example: String
    var exampleTranslation: String
    var exampleGrammar: [GrammarMark]

    enum CodingKeys: String, CodingKey {
        case word, phonetic, pos, meaning, example
        case exampleTranslation = "example_translation"
        case exampleGrammar = "example_grammar"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.word = (try? container.decode(String.self, forKey: .word)) ?? ""
        self.phonetic = (try? container.decode(String.self, forKey: .phonetic)) ?? ""
        self.pos = (try? container.decode(String.self, forKey: .pos)) ?? ""
        self.meaning = (try? container.decode(String.self, forKey: .meaning)) ?? ""
        self.example = (try? container.decode(String.self, forKey: .example)) ?? ""
        self.exampleTranslation = (try? container.decode(String.self, forKey: .exampleTranslation)) ?? ""
        self.exampleGrammar = (try? container.decode([GrammarMark].self, forKey: .exampleGrammar)) ?? []
    }
}
