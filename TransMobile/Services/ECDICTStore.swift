import Foundation
import SQLite3

/// Swift 里 SQLite 的 SQLITE_TRANSIENT 没有自动导入，手动声明
private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// 内置 ECDICT 精简离线词库（~3.7 万常用词，~3.2MB，随 App 打包）。
/// DeepSeek 查词失败时的离线兜底，iPhone / Mac 都可用。
final class ECDICTStore {
    static let shared = ECDICTStore()

    private var db: OpaquePointer?
    private var stmt: OpaquePointer?
    private var opened = false
    private let markers = ["①", "②", "③", "④", "⑤", "⑥", "⑦", "⑧", "⑨"]

    private init() {}

    private func open() -> Bool {
        if opened { return db != nil }
        opened = true
        guard let url = Bundle.main.url(forResource: "ecdict-mini", withExtension: "sqlite"),
              sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            NSLog("ECDICT: 打开内置词库失败")
            return false
        }
        return true
    }

    func lookup(_ word: String) -> DictionaryResult? {
        guard open() else { return nil }
        if stmt == nil {
            let sql = "SELECT phonetic, pos, translation FROM ecdict WHERE word = ?1 COLLATE NOCASE LIMIT 1"
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        }
        defer {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
        }
        sqlite3_bind_text(stmt, 1, word, -1, SQLITE_TRANSIENT)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }

        let phonetic = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
        let pos = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
        let translation = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""

        // 多义项换行转 ①②③，复用词卡的列表渲染
        let lines = translation
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let meaning: String
        if lines.count > 1 {
            meaning = lines.enumerated()
                .map { i, line -> String in
                    let mark = i < markers.count ? markers[i] : "\(i + 1)."
                    return "\(mark) \(line)"
                }
                .joined(separator: "\n")
        } else {
            meaning = lines.first ?? translation
        }

        return DictionaryResult(
            word: word,
            phonetic: phonetic.isEmpty ? "" : "/\(phonetic)/",
            pos: pos,
            meaning: meaning,
            example: "",
            exampleTranslation: "")
    }
}
