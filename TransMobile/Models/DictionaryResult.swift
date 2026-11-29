import Foundation

/// 查词结果：模型返回可能缺字段，解码时全部宽容处理
struct DictionaryResult: Codable, Equatable {
    var word: String
    var phonetic: String
    var pos: String
    var meaning: String
    var example: String
    var exampleTranslation: String

    enum CodingKeys: String, CodingKey {
        case word, phonetic, pos, meaning, example
        case exampleTranslation = "example_translation"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.word = (try? container.decode(String.self, forKey: .word)) ?? ""
        self.phonetic = (try? container.decode(String.self, forKey: .phonetic)) ?? ""
        self.pos = (try? container.decode(String.self, forKey: .pos)) ?? ""
        self.meaning = (try? container.decode(String.self, forKey: .meaning)) ?? ""
        self.example = (try? container.decode(String.self, forKey: .example)) ?? ""
        self.exampleTranslation = (try? container.decode(String.self, forKey: .exampleTranslation)) ?? ""
    }

    /// 离线词典兜底用：程序内构造结果
    init(word: String, phonetic: String, pos: String,
         meaning: String, example: String, exampleTranslation: String) {
        self.word = word
        self.phonetic = phonetic
        self.pos = pos
        self.meaning = meaning
        self.example = example
        self.exampleTranslation = exampleTranslation
    }
}
