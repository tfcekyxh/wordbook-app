import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

enum SQLiteError: Error, LocalizedError {
    case open(String)
    case prepare(String)
    case exec(String)
    case bind

    var errorDescription: String? {
        switch self {
        case .open(let message): return "无法打开数据库：\(message)"
        case .prepare(let message): return "数据库语句失败：\(message)"
        case .exec(let message): return "数据库执行失败：\(message)"
        case .bind: return "数据库参数无效"
        }
    }
}

enum SQLiteValue {
    case text(String)
    case integer(Int64)
}

struct SQLiteRow {
    private let values: [String: String]

    init(statement: OpaquePointer) {
        let count = Int(sqlite3_column_count(statement))
        var columns: [String: String] = [:]
        for index in 0..<count {
            let position = Int32(index)
            guard let namePointer = sqlite3_column_name(statement, position) else { continue }
            let name = String(cString: namePointer)
            if let textPointer = sqlite3_column_text(statement, position) {
                columns[name] = String(cString: textPointer)
            } else {
                columns[name] = ""
            }
        }
        values = columns
    }

    func string(_ column: String) -> String {
        values[column] ?? ""
    }

    func int(_ column: String) -> Int64 {
        Int64(values[column] ?? "") ?? 0
    }
}

final class SQLiteDatabase {
    private var handle: OpaquePointer?

    init(path: String) throws {
        let status = sqlite3_open(path, &handle)
        guard status == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            throw SQLiteError.open(message)
        }
        sqlite3_busy_timeout(handle, 5000)
        try exec("PRAGMA journal_mode = WAL;")
        try exec("PRAGMA foreign_keys = ON;")
    }

    deinit {
        if let handle {
            sqlite3_close(handle)
        }
    }

    func lastInsertRowID() -> Int64 {
        guard let handle else { return 0 }
        return sqlite3_last_insert_rowid(handle)
    }

    /// Consistent snapshot, equivalent to the web app's `VACUUM INTO` backup.
    func vacuum(into path: String) throws {
        let escaped = path.replacingOccurrences(of: "'", with: "''")
        try exec("VACUUM INTO '\(escaped)'")
    }

    func exec(_ sql: String) throws {
        guard let handle else { throw SQLiteError.open("数据库未打开") }
        var message: UnsafeMutablePointer<Int8>?
        let status = sqlite3_exec(handle, sql, nil, nil, &message)
        if status != SQLITE_OK {
            let text = message.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(message)
            throw SQLiteError.exec(text)
        }
    }

    func run(_ sql: String, _ bindings: [SQLiteValue] = []) throws {
        guard let handle else { throw SQLiteError.open("数据库未打开") }
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        try bind(bindings, to: statement)
        let status = sqlite3_step(statement)
        guard status == SQLITE_DONE else {
            throw SQLiteError.exec(String(cString: sqlite3_errmsg(handle)))
        }
    }

    func rows(_ sql: String, _ bindings: [SQLiteValue] = []) throws -> [SQLiteRow] {
        guard let handle else { throw SQLiteError.open("数据库未打开") }
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        try bind(bindings, to: statement)

        var result: [SQLiteRow] = []
        while true {
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW else {
                throw SQLiteError.exec(String(cString: sqlite3_errmsg(handle)))
            }
            result.append(SQLiteRow(statement: statement))
        }
        return result
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        guard let handle else { throw SQLiteError.open("数据库未打开") }
        var statement: OpaquePointer?
        let status = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard status == SQLITE_OK, let statement else {
            throw SQLiteError.prepare(String(cString: sqlite3_errmsg(handle)))
        }
        return statement
    }

    private func bind(_ bindings: [SQLiteValue], to statement: OpaquePointer) throws {
        for (offset, value) in bindings.enumerated() {
            let position = Int32(offset + 1)
            let status: Int32
            switch value {
            case .text(let text):
                status = sqlite3_bind_text(statement, position, text, -1, SQLITE_TRANSIENT)
            case .integer(let number):
                status = sqlite3_bind_int64(statement, position, number)
            }
            guard status == SQLITE_OK else { throw SQLiteError.bind }
        }
    }
}
