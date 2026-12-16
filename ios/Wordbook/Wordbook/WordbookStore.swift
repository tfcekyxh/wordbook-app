import Foundation
import Combine

enum StoreError: LocalizedError {
    case dataDirectory
    case notReady

    var errorDescription: String? {
        switch self {
        case .dataDirectory: return "无法访问应用数据目录"
        case .notReady: return "数据库不可用"
        }
    }
}

@MainActor
final class WordbookStore: ObservableObject {
    struct Status: Identifiable {
        enum Kind {
            case info, success, error
        }

        let id = UUID()
        let text: String
        let kind: Kind
    }

    @Published private(set) var words: [WordRecord] = []
    @Published var tags: [TagRecord] = []
    @Published var searchQuery = ""
    @Published var status: Status?
    @Published private(set) var loadError: String?
    @Published private(set) var translatingIDs: Set<Int64> = []

    func setTranslating(_ value: Bool, id: Int64) {
        if value { translatingIDs.insert(id) } else { translatingIDs.remove(id) }
    }

    private let db: SQLiteDatabase?
    private var statusTask: Task<Void, Never>?

    init(dbPath: String? = nil) {
        var database: SQLiteDatabase?
        var errorText: String?

        do {
            let path = try dbPath ?? Self.defaultDatabasePath()
            let opened = try SQLiteDatabase(path: path)
            try Self.setupSchema(on: opened)
            database = opened
        } catch {
            errorText = error.localizedDescription
        }

        db = database
        loadError = errorText
        reload()

        // Screenshot-only seed data. Never enabled in a sideloaded release.
        let processInfo = ProcessInfo.processInfo
        if processInfo.environment["WORDBOOK_SCREENSHOT_SEED"] == "1"
            || processInfo.arguments.contains("-WordbookScreenshotSeed") {
            seedScreenshotData()
        }
    }

    private func seedScreenshotData() {
        guard let db, words.isEmpty else { return }
        do {
            try db.run("INSERT INTO tags (name, is_default) VALUES ('考研', 1)")
            try db.run("INSERT INTO tags (name, is_default) VALUES ('日常', 0)")
            let samples: [(String, String, [String])] = [
                ("apple", "苹果", ["苹果", "苹果果", "Apple fruit"]),
                ("book", "书", ["书"]),
                ("hello", "你好", ["你好"]),
                ("world", "世界", ["世界"]),
                ("computer", "计算机", ["计算机", "电脑"]),
            ]
            for (word, meaning, candidates) in samples {
                try db.run("INSERT INTO words (word, meaning, candidates) VALUES (?, ?, ?)", [
                    .text(word), .text(meaning), .text(Self.encodeCandidates(candidates)),
                ])
                let id = db.lastInsertRowID()
                try db.run("INSERT INTO word_tags (word_id, tag_id) VALUES (?, 1)", [.integer(id)])
            }
            reload()
        } catch {
            print("screenshot seed failed: \(error)")
        }
    }

    var filteredWords: [WordRecord] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return words }
        return words.filter { record in
            let fields = [record.word, record.meaning] + record.tags.map(\.name)
            return fields.contains { $0.lowercased().contains(query) }
        }
    }

    // MARK: - Words

    @discardableResult
    func addWord(_ rawValue: String) -> WordRecord? {
        let word = Self.normalize(rawValue)
        guard !word.isEmpty else {
            showStatus("空", kind: .info)
            return nil
        }
        guard let db else {
            showStatus(StoreError.notReady.localizedDescription, kind: .error)
            return nil
        }
        if words.contains(where: { $0.word.caseInsensitiveCompare(word) == .orderedSame }) {
            showStatus("单词已存在：\(word)", kind: .error)
            return nil
        }

        do {
            try db.run("INSERT INTO words (word, meaning) VALUES (?, '')", [.text(word)])
            let id = db.lastInsertRowID()
            try db.run(
                "INSERT OR IGNORE INTO word_tags (word_id, tag_id) SELECT ?, id FROM tags WHERE is_default = 1",
                [.integer(id)]
            )
            guard let created = try fetchWord(id: id) else { return nil }
            words.append(created)
            searchQuery = ""
            showStatus("已添加", kind: .success)
            return created
        } catch {
            showStatus(error.localizedDescription, kind: .error)
            return nil
        }
    }

    func updateMeaning(id: Int64, meaning: String, candidates: [String]? = nil, silent: Bool = false) {
        guard let db else {
            if !silent { showStatus(StoreError.notReady.localizedDescription, kind: .error) }
            return
        }
        let value = meaning.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            let current = try db.rows("SELECT candidates FROM words WHERE id = ?", [.integer(id)]).first
            let stored = current.map { Self.decodeCandidates($0.string("candidates")) } ?? []
            let nextCandidates = candidates.map { Array($0.prefix(6)) } ?? stored

            try db.run(
                "UPDATE words SET meaning = ?, candidates = ? WHERE id = ?",
                [.text(value), .text(Self.encodeCandidates(nextCandidates)), .integer(id)]
            )
            guard let updated = try fetchWord(id: id) else { return }
            replace(updated)
            if !silent {
                showStatus(value.isEmpty ? "已清空" : "已保存", kind: .success)
            }
        } catch {
            if !silent { showStatus(error.localizedDescription, kind: .error) }
        }
    }

    func deleteWord(id: Int64) {
        guard let db else {
            showStatus(StoreError.notReady.localizedDescription, kind: .error)
            return
        }
        do {
            try db.run("DELETE FROM words WHERE id = ?", [.integer(id)])
            words.removeAll { $0.id == id }
            showStatus("已删除", kind: .success)
        } catch {
            showStatus(error.localizedDescription, kind: .error)
        }
    }

    func updateWordTags(id: Int64, tagIds: Set<Int64>) {
        guard let db else {
            showStatus(StoreError.notReady.localizedDescription, kind: .error)
            return
        }
        let validIds = Set(tags.map(\.id))
        guard tagIds.isSubset(of: validIds) else {
            showStatus("包含不存在的标签", kind: .error)
            return
        }

        do {
            try db.run("BEGIN")
            do {
                try db.run("DELETE FROM word_tags WHERE word_id = ?", [.integer(id)])
                for tagId in tagIds {
                    try db.run(
                        "INSERT INTO word_tags (word_id, tag_id) VALUES (?, ?)",
                        [.integer(id), .integer(tagId)]
                    )
                }
                try db.run("COMMIT")
            } catch {
                try? db.run("ROLLBACK")
                throw error
            }
            guard let updated = try fetchWord(id: id) else { return }
            replace(updated)
            showStatus("已更新", kind: .success)
        } catch {
            showStatus(error.localizedDescription, kind: .error)
        }
    }

    // MARK: - Tags

    func createTag(_ rawName: String) {
        guard let db else {
            showStatus(StoreError.notReady.localizedDescription, kind: .error)
            return
        }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if tags.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            showStatus("标签已存在：\(name)", kind: .error)
            return
        }

        do {
            try db.run("INSERT INTO tags (name, is_default) VALUES (?, 0)", [.text(name)])
            try reloadTags()
            showStatus("已创建", kind: .success)
        } catch {
            showStatus(error.localizedDescription, kind: .error)
        }
    }

    func setTagDefault(id: Int64, isDefault: Bool) {
        guard let db else {
            showStatus(StoreError.notReady.localizedDescription, kind: .error)
            return
        }
        do {
            try db.run(
                "UPDATE tags SET is_default = ? WHERE id = ?",
                [.integer(isDefault ? 1 : 0), .integer(id)]
            )
            try reloadTags()
            showStatus(isDefault ? "已设为默认" : "已取消默认", kind: .success)
        } catch {
            showStatus(error.localizedDescription, kind: .error)
        }
    }

    // MARK: - Backup

    /// Writes a consistent snapshot to Documents so it can be shared via the iOS share sheet.
    func makeBackupURL() -> URL? {
        guard let db else { return nil }
        let fileManager = FileManager.default
        guard let directory = try? fileManager.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else { return nil }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let url = directory.appendingPathComponent("wordbook-\(formatter.string(from: Date())).db")

        do {
            try db.vacuum(into: url.path)
            return url
        } catch {
            showStatus(error.localizedDescription, kind: .error)
            return nil
        }
    }

    // MARK: - Internals

    private static func defaultDatabasePath() throws -> String {
        let fileManager = FileManager.default
        guard let directory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw StoreError.dataDirectory
        }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        // E2E only: isolated database per test run. Production never sets this.
        if let testName = ProcessInfo.processInfo.environment["WORDBOOK_TEST_DB"], !testName.isEmpty {
            return directory.appendingPathComponent(testName).path
        }
        return directory.appendingPathComponent("wordbook.db").path
    }

    private static func setupSchema(on db: SQLiteDatabase) throws {
        try db.exec("""
        CREATE TABLE IF NOT EXISTS words (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          word TEXT NOT NULL COLLATE NOCASE UNIQUE,
          meaning TEXT NOT NULL DEFAULT '',
          created_at TEXT NOT NULL DEFAULT (datetime('now', 'localtime'))
        );

        CREATE TABLE IF NOT EXISTS tags (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL COLLATE NOCASE UNIQUE,
          is_default INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL DEFAULT (datetime('now', 'localtime'))
        );

        CREATE TABLE IF NOT EXISTS word_tags (
          word_id INTEGER NOT NULL,
          tag_id INTEGER NOT NULL,
          PRIMARY KEY (word_id, tag_id),
          FOREIGN KEY (word_id) REFERENCES words(id) ON DELETE CASCADE,
          FOREIGN KEY (tag_id) REFERENCES tags(id) ON DELETE CASCADE
        );
        """)

        let columns = try db.rows("PRAGMA table_info(words)")
        if !columns.contains(where: { $0.string("name") == "candidates" }) {
            try db.exec("ALTER TABLE words ADD COLUMN candidates TEXT NOT NULL DEFAULT '[]'")
        }
    }

    private static func normalize(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    private static func decodeCandidates(_ raw: String) -> [String] {
        guard let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return Array(decoded.prefix(6))
    }

    private static func encodeCandidates(_ values: [String]) -> String {
        guard let data = try? JSONEncoder().encode(Array(values.prefix(6))),
              let text = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return text
    }

    private func reload() {
        guard let db else { return }
        do {
            try reloadTags()
            var result: [WordRecord] = []
            let rows = try db.rows(
                "SELECT id, word, meaning, created_at, candidates FROM words ORDER BY id ASC"
            )
            for row in rows {
                let id = row.int("id")
                result.append(WordRecord(
                    id: id,
                    word: row.string("word"),
                    meaning: row.string("meaning"),
                    createdAt: row.string("created_at"),
                    tags: try tags(for: id),
                    candidates: Self.decodeCandidates(row.string("candidates"))
                ))
            }
            words = result
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func reloadTags() throws {
        guard let db else { throw StoreError.notReady }
        let rows = try db.rows("SELECT id, name, is_default FROM tags ORDER BY id ASC")
        tags = rows.map {
            TagRecord(
                id: $0.int("id"),
                name: $0.string("name"),
                isDefault: $0.int("is_default") == 1
            )
        }
    }

    private func tags(for wordId: Int64) throws -> [TagRecord] {
        guard let db else { throw StoreError.notReady }
        let rows = try db.rows("""
            SELECT t.id, t.name, t.is_default
            FROM tags t
            JOIN word_tags wt ON wt.tag_id = t.id
            WHERE wt.word_id = ?
            ORDER BY t.id ASC
        """, [.integer(wordId)])
        return rows.map {
            TagRecord(
                id: $0.int("id"),
                name: $0.string("name"),
                isDefault: $0.int("is_default") == 1
            )
        }
    }

    private func fetchWord(id: Int64) throws -> WordRecord? {
        guard let db else { throw StoreError.notReady }
        guard let row = try db.rows(
            "SELECT id, word, meaning, created_at, candidates FROM words WHERE id = ?",
            [.integer(id)]
        ).first else { return nil }

        return WordRecord(
            id: row.int("id"),
            word: row.string("word"),
            meaning: row.string("meaning"),
            createdAt: row.string("created_at"),
            tags: try tags(for: id),
            candidates: Self.decodeCandidates(row.string("candidates"))
        )
    }

    private func replace(_ record: WordRecord) {
        guard let index = words.firstIndex(where: { $0.id == record.id }) else { return }
        words[index] = record
    }

    private func showStatus(_ text: String, kind: Status.Kind) {
        statusTask?.cancel()
        status = Status(text: text, kind: kind)
        statusTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            status = nil
        }
    }
}
