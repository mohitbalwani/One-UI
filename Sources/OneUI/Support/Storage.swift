import Foundation
import SQLite3

let home = FileManager.default.homeDirectoryForCurrentUser.path
let appSupport = home + "/Library/Application Support"

/// Read-only access to another app's SQLite database. Never writes.
enum SQLite {
    static func query(_ path: String, _ sql: String) -> [[String: Any]] {
        guard FileManager.default.fileExists(atPath: path) else { return [] }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "?#")
        let escaped = path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path
        var db: OpaquePointer?
        guard sqlite3_open_v2("file:\(escaped)?mode=ro", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            sqlite3_close(db)
            return []
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 250)

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }

        var rows: [[String: Any]] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            var row: [String: Any] = [:]
            for column in 0..<sqlite3_column_count(statement) {
                let name = String(cString: sqlite3_column_name(statement, column))
                switch sqlite3_column_type(statement, column) {
                case SQLITE_INTEGER: row[name] = sqlite3_column_int64(statement, column)
                case SQLITE_FLOAT: row[name] = sqlite3_column_double(statement, column)
                case SQLITE_NULL: break
                default:
                    if let text = sqlite3_column_text(statement, column) { row[name] = String(cString: text) }
                }
            }
            rows.append(row)
        }
        return rows
    }
}

enum JSON {
    static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func object(_ text: String) -> [String: Any]? { object(Data(text.utf8)) }

    static func file(_ path: String) -> [String: Any]? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return object(data)
    }
}

enum Files {
    static func modified(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    /// The given paths that exist on disk.
    static func existing(_ paths: [String?]) -> [String] {
        paths.compactMap { $0 }.filter { FileManager.default.fileExists(atPath: $0) }
    }

    static func children(_ path: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).map { path + "/" + $0 }
    }

    /// Lines from the first and last parts of a file. Transcripts can be many
    /// megabytes; the title and state we need sit at the two ends.
    static func edgeLines(_ path: String, head: Int = 96_000, tail: Int = 256_000) -> (head: [Substring], tail: [Substring]) {
        guard let handle = FileHandle(forReadingAtPath: path) else { return ([], []) }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: 0)
        let headData = (try? handle.read(upToCount: head)) ?? Data()
        var tailData = Data()
        if size > UInt64(head) {
            let start = max(UInt64(head), size > UInt64(tail) ? size - UInt64(tail) : 0)
            try? handle.seek(toOffset: start)
            tailData = (try? handle.readToEnd()) ?? Data()
        }
        func lines(_ data: Data) -> [Substring] {
            String(decoding: data, as: UTF8.self).split(separator: "\n")
        }
        return (lines(headData), lines(tailData))
    }
}

enum Dates {
    private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let plain = ISO8601DateFormatter()

    static func iso(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        return fractional.date(from: text) ?? plain.date(from: text)
    }

    static func millis(_ value: Any?) -> Date? {
        guard let number = value as? NSNumber, number.doubleValue > 0 else { return nil }
        return Date(timeIntervalSince1970: number.doubleValue / 1000)
    }
}

extension String {
    /// A one-line title: collapsed whitespace, trimmed to a readable length.
    var asTitle: String {
        let collapsed = split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return collapsed.count > 90 ? collapsed.prefix(90) + "…" : collapsed
    }
}

/// Remembers parsed results per file until the file changes.
final class FileCache<Value> {
    private var store: [String: (stamp: Date, value: Value)] = [:]

    func value(for path: String, parse: () -> Value) -> Value {
        let stamp = Files.modified(path) ?? .distantPast
        if let hit = store[path], hit.stamp == stamp { return hit.value }
        let value = parse()
        store[path] = (stamp, value)
        return value
    }
}
