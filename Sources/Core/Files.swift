import Foundation
import SQLite3

/// Read-only file access. Nothing in this app opens another tool's file for writing.
enum Files {
    static func json(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return object(data)
    }

    static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func list(_ folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// `id` changes when a file is replaced by another of the same name.
    static func stamp(_ url: URL) -> (size: UInt64, modified: Date, id: UInt64)? {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        let modified = Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9
        return (UInt64(info.st_size), Date(timeIntervalSince1970: modified), UInt64(info.st_ino))
    }

    /// The last complete lines of a log, at most `bytes` long.
    static func tail(_ url: URL, bytes: UInt64) -> [Data] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return [] }
        let start = size > bytes ? size - bytes : 0
        try? handle.seek(toOffset: start)
        guard let data = try? handle.readToEnd() else { return [] }
        var lines = data.split(separator: 0x0A, omittingEmptySubsequences: true)
        if start > 0 && !lines.isEmpty { lines.removeFirst() }
        if data.last != 0x0A && !lines.isEmpty { lines.removeLast() }
        return lines
    }

    /// Newest file named like `state_5.sqlite`: the number goes up when a tool changes its format.
    static func newestVersion(in folder: URL, prefix: String) -> URL? {
        func number(_ u: URL) -> Int? {
            let n = u.lastPathComponent
            guard n.hasPrefix(prefix), n.hasSuffix(".sqlite") else { return nil }
            return Int(n.dropFirst(prefix.count).dropLast(7))
        }
        return list(folder).filter { number($0) != nil }.max { number($0)! < number($1)! }
    }
}

/// Runs one query on a database opened read-only.
enum Database {
    typealias Row = [String: Any]

    static func query(_ url: URL, _ sql: String, _ values: [String] = []) throws -> [Row] {
        guard Files.exists(url) else { throw ReadError(message: "\(url.lastPathComponent) is missing") }
        do {
            do { return try run(url, "mode=ro", sql, values) } catch let failure as Failure {
                // An app that has closed and tidied up leaves a database that will not open this way: it cannot be
                // opened at all, and has no -wal or -shm file beside it. Only then is it read as an unchanging file,
                // and with no -wal there is nothing newer to miss. Every other failure is reported: read as
                // unchanging, a busy database or one whose tables an update has changed would quietly give what
                // it held before.
                let tidy = !["-wal", "-shm"].contains { Files.exists(URL(fileURLWithPath: url.path + $0)) }
                guard failure.code == SQLITE_CANTOPEN, tidy else { throw failure }
                return try run(url, "immutable=1", sql, values)
            }
        } catch let failure as Failure {
            throw ReadError(message: failure.message)
        }
    }

    private struct Failure: Error { let code: Int32; let message: String }

    private static func run(_ url: URL, _ mode: String, _ sql: String, _ values: [String]) throws -> [Row] {
        var db: OpaquePointer?
        let path = url.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? url.path
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2("file:\(path)?\(mode)", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK
        else { throw failure(url, db) }
        sqlite3_busy_timeout(db, 200)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw failure(url, db) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, v) in values.enumerated() { sqlite3_bind_text(statement, Int32(i + 1), v, -1, transient) }
        var rows: [Row] = []
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE { return rows }
            guard step == SQLITE_ROW else { throw failure(url, db) }
            var row: Row = [:]
            for c in 0..<sqlite3_column_count(statement) {
                let name = String(cString: sqlite3_column_name(statement, c))
                switch sqlite3_column_type(statement, c) {
                case SQLITE_INTEGER: row[name] = NSNumber(value: sqlite3_column_int64(statement, c))
                case SQLITE_FLOAT: row[name] = NSNumber(value: sqlite3_column_double(statement, c))
                case SQLITE_TEXT: row[name] = String(cString: sqlite3_column_text(statement, c))
                default: break
                }
            }
            rows.append(row)
        }
    }

    private static func failure(_ url: URL, _ db: OpaquePointer?) -> Failure {
        Failure(code: sqlite3_errcode(db), message: "\(url.lastPathComponent): \(String(cString: sqlite3_errmsg(db)))")
    }
}

/// Running programs, asked from macOS once per refresh.
func runningProcesses() -> [Int32: String] {
    var ids = [Int32](repeating: 0, count: 8192)
    let count = Int(proc_listallpids(&ids, Int32(ids.count * MemoryLayout<Int32>.size)))
    var result: [Int32: String] = [:]
    var buffer = [CChar](repeating: 0, count: 4096)
    for id in ids.prefix(max(0, count)) where id > 0 {
        if proc_pidpath(id, &buffer, 4096) > 0 { result[id] = String(cString: buffer) }
    }
    return result
}

/// When a running program started. A process id is handed out again after its program ends; the start time is not.
func processStart(_ id: Int32) -> Date? {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidinfo(id, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
    return Date(timeIntervalSince1970: Double(info.pbi_start_tvsec))
}
