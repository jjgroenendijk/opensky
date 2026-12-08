// A small Swift interface over the system SQLite library, for frame profile recordings.

import Foundation
import SQLite3

nonisolated public struct SQLiteError: Error, Equatable, CustomStringConvertible {
    public let description: String

    init(_ description: String) {
        self.description = description
    }
}

nonisolated enum SQLiteValue: Equatable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)
}

/// One open database file. Not shared between threads.
@safe nonisolated final class SQLiteDatabase {
    private let handle: OpaquePointer

    init(url: URL, readOnly: Bool) throws(SQLiteError) {
        var opened: OpaquePointer?
        let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        let path = url.path(percentEncoded: false)
        let status = unsafe sqlite3_open_v2(path, &opened, flags, nil)
        guard status == SQLITE_OK, let opened = unsafe opened else {
            if let opened = unsafe opened {
                unsafe sqlite3_close_v2(opened)
            }
            throw SQLiteError("cannot open \(path): SQLite status \(status)")
        }
        unsafe handle = opened
    }

    deinit {
        unsafe sqlite3_close_v2(handle)
    }

    func execute(_ sql: String) throws(SQLiteError) {
        let status = unsafe sqlite3_exec(handle, sql, nil, nil, nil)
        guard status == SQLITE_OK else { throw error(sql) }
    }

    func prepare(_ sql: String) throws(SQLiteError) -> SQLiteStatement {
        var statement: OpaquePointer?
        let status = unsafe sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard status == SQLITE_OK, let statement = unsafe statement else { throw error(sql) }
        return unsafe SQLiteStatement(handle: statement, database: self)
    }

    /// Every row of `sql`, each read by `row`.
    func rows<T>(
        _ sql: String,
        _ values: [SQLiteValue] = [],
        _ row: (SQLiteStatement) -> T
    ) throws(SQLiteError) -> [T] {
        let statement = try prepare(sql)
        try statement.bind(values)
        var result: [T] = []
        while try statement.step() {
            result.append(row(statement))
        }
        return result
    }

    func error(_ context: String) -> SQLiteError {
        let message = unsafe String(cString: sqlite3_errmsg(handle))
        return SQLiteError("\(message) (\(context.prefix(80)))")
    }
}

@safe nonisolated final class SQLiteStatement {
    private let handle: OpaquePointer
    private let database: SQLiteDatabase

    @unsafe init(handle: OpaquePointer, database: SQLiteDatabase) {
        unsafe self.handle = handle
        self.database = database
    }

    deinit {
        unsafe sqlite3_finalize(handle)
    }

    /// Resets the statement and binds `values` to its parameters, in order.
    func bind(_ values: [SQLiteValue]) throws(SQLiteError) {
        unsafe sqlite3_reset(handle)
        unsafe sqlite3_clear_bindings(handle)
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            let status = switch value {
            case .null: unsafe sqlite3_bind_null(handle, index)
            case let .integer(number): unsafe sqlite3_bind_int64(handle, index, number)
            case let .real(number): unsafe sqlite3_bind_double(handle, index, number)
            case let .text(text):
                unsafe sqlite3_bind_text(handle, index, text, -1, Self.transient)
            }
            guard status == SQLITE_OK else { throw database.error("bind \(index)") }
        }
    }

    /// True while a row is ready to read; false once the statement is done.
    func step() throws(SQLiteError) -> Bool {
        switch unsafe sqlite3_step(handle) {
        case SQLITE_ROW: true
        case SQLITE_DONE: false
        default: throw database.error("step")
        }
    }

    /// Binds `values` and runs the statement to its end.
    func run(_ values: [SQLiteValue]) throws(SQLiteError) {
        try bind(values)
        while try step() {}
    }

    func isNull(_ column: Int32) -> Bool {
        unsafe sqlite3_column_type(handle, column) == SQLITE_NULL
    }

    func integer(_ column: Int32) -> Int64? {
        isNull(column) ? nil : unsafe sqlite3_column_int64(handle, column)
    }

    func real(_ column: Int32) -> Double? {
        isNull(column) ? nil : unsafe sqlite3_column_double(handle, column)
    }

    func text(_ column: Int32) -> String? {
        guard let bytes = unsafe sqlite3_column_text(handle, column) else { return nil }
        return unsafe String(cString: bytes)
    }

    /// SQLite copies the text before the bind returns.
    private static let transient = unsafe unsafeBitCast(-1, to: sqlite3_destructor_type.self)
}
