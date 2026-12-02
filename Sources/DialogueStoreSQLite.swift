import Foundation
import SQLite3

struct DialogueDatabaseError: LocalizedError {
    let details: String
    init(_ details: String) { self.details = details }
    var errorDescription: String? { details }
}

enum DialogueSQLValue {
    case text(String), integer(Int64), real(Double), null
    static func optional(_ value: String?) -> Self { value.map(Self.text) ?? .null }
}

private let dialogueSQLTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Each operation owns its connection. SQLite transactions serialize writers, also across store instances.
final class DialogueDatabase {
    let db: OpaquePointer

    init(_ path: String, readOnly: Bool = false, uri: Bool = false) throws {
        var handle: OpaquePointer?
        var flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        if uri { flags |= SQLITE_OPEN_URI }
        let status = sqlite3_open_v2(path, &handle, flags | SQLITE_OPEN_FULLMUTEX, nil)
        guard status == SQLITE_OK, let handle else {
            let error = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "SQLite error \(status)"
            sqlite3_close(handle)
            throw DialogueDatabaseError(path + ": " + error)
        }
        db = handle
        sqlite3_busy_timeout(db, 15000)
        try execute("PRAGMA trusted_schema = OFF; PRAGMA foreign_keys = ON")
    }

    deinit { sqlite3_close_v2(db) }

    func error() -> DialogueDatabaseError {
        let path = sqlite3_db_filename(db, "main").map { String(cString: $0) } ?? ""
        return DialogueDatabaseError(path + ": " + String(cString: sqlite3_errmsg(db)))
    }

    func execute(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw error() }
    }

    func prepare(_ sql: String) throws -> DialogueStatement { try DialogueStatement(self, sql: sql) }

    func run(_ sql: String, _ values: [DialogueSQLValue] = []) throws {
        let statement = try prepare(sql)
        try statement.run(values)
    }

    func query<T>(_ sql: String, _ values: [DialogueSQLValue] = [],
                  _ read: (DialogueStatement) throws -> T) throws -> [T] {
        let statement = try prepare(sql)
        try statement.bind(values)
        var rows: [T] = []
        while try statement.next() { rows.append(try read(statement)) }
        return rows
    }

    func transaction<T>(write: Bool = true, _ body: () throws -> T) throws -> T {
        try execute(write ? "BEGIN IMMEDIATE" : "BEGIN")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }
}

final class DialogueStatement {
    private let connection: DialogueDatabase
    private let statement: OpaquePointer

    init(_ connection: DialogueDatabase, sql: String) throws {
        self.connection = connection
        var handle: OpaquePointer?
        guard sqlite3_prepare_v2(connection.db, sql, -1, &handle, nil) == SQLITE_OK,
              let handle else { throw connection.error() }
        statement = handle
    }

    deinit { sqlite3_finalize(statement) }

    func bind(_ values: [DialogueSQLValue]) throws {
        sqlite3_reset(statement)
        guard sqlite3_bind_parameter_count(statement) == values.count else {
            throw DialogueDatabaseError("Unexpected SQLite parameter count")
        }
        for (index, value) in values.enumerated() {
            let slot = Int32(index + 1)
            let status: Int32
            switch value {
            case .text(let string):
                status = sqlite3_bind_text(statement, slot, string, Int32(string.utf8.count), dialogueSQLTransient)
            case .integer(let number): status = sqlite3_bind_int64(statement, slot, number)
            case .real(let number): status = sqlite3_bind_double(statement, slot, number)
            case .null: status = sqlite3_bind_null(statement, slot)
            }
            guard status == SQLITE_OK else { throw connection.error() }
        }
    }

    func next() throws -> Bool {
        switch sqlite3_step(statement) {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        default: throw connection.error()
        }
    }

    func run(_ values: [DialogueSQLValue]) throws {
        try bind(values)
        _ = try next()
    }

    func integer(_ index: Int32) -> Int64 { sqlite3_column_int64(statement, index) }
    func double(_ index: Int32) -> Double { sqlite3_column_double(statement, index) }
    func string(_ index: Int32) -> String {
        guard let bytes = sqlite3_column_text(statement, index) else { return "" }
        return String(decoding: UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(statement, index))), as: UTF8.self)
    }
    func optional(_ index: Int32) -> String? {
        sqlite3_column_type(statement, index) == SQLITE_NULL ? nil : string(index)
    }
}
