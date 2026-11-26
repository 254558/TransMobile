import Foundation

struct TranslationResult: Codable {
    let original: String
    let translation: String
    let sourceLanguage: String
    let targetLanguage: String
    let grammar: [GrammarMark]

    enum CodingKeys: String, CodingKey {
        case translation
        case sourceLanguage = "source_language"
        case targetLanguage = "target_language"
        case grammar
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.translation = try container.decode(String.self, forKey: .translation)
        self.sourceLanguage = (try? container.decode(String.self, forKey: .sourceLanguage)) ?? ""
        self.targetLanguage = (try? container.decode(String.self, forKey: .targetLanguage)) ?? ""
        self.grammar = (try? container.decode([GrammarMark].self, forKey: .grammar)) ?? []
        self.original = ""
    }

    init(original: String, translation: String, sourceLanguage: String = "",
         targetLanguage: String = "", grammar: [GrammarMark] = []) {
        self.original = original
        self.translation = translation
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.grammar = grammar
    }
}
