import FirnCore
import Foundation
import Observation
import os

let log = Logger(subsystem: "firn", category: "app")

/// The piste map takes a moment to read, so it is loaded once, away from the main thread.
enum Pistes {
    static let task = Task.detached(priority: .userInitiated) { () -> PisteMap? in
        Bundle.main.url(forResource: "pistes", withExtension: "bin").flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }.flatMap(PisteMap.init)
    }
}

/// All ski days. Each is two files in Documents/Days: what is known about it as JSON, and its points.
@MainActor @Observable
final class Store {
    private(set) var days: [Day] = []
    private(set) var working: String?
    private(set) var backupProblem: String?
    var pistes: PisteMap?

    @ObservationIgnored private var cache: [UUID: [Point]] = [:]
    @ObservationIgnored let folder: URL

    init(folder: URL = URL.documentsDirectory.appending(path: "Days")) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        days = Store.read(folder)
    }

    func start() async {
        pistes = await Pistes.task.value
        // A newer version may detect better; every day is worked out again from its points.
        for d in days where d.analysis < Day.currentAnalysis { await reanalyse(d) }
    }

    nonisolated static func read(_ folder: URL) -> [Day] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { u in
            guard let data = try? Data(contentsOf: u), let d = try? JSONDecoder().decode(Day.self, from: data) else {
                log.error("Unreadable day \(u.lastPathComponent)"); return nil
            }
            return d
        }.sorted { $0.start > $1.start }
    }

    func points(_ day: Day) async -> [Point] {
        if let p = cache[day.id] { return p }
        let u = folder.appending(path: "\(day.id).points")
        let p = await Task.detached { (try? Data(contentsOf: u)).map(PointFile.decode) ?? [] }.value
        if cache.count > 6 { cache.removeAll() }
        cache[day.id] = p
        return p
    }

    /// Points within the trimmed day.
    func usedPoints(_ day: Day) async -> [Point] {
        await points(day).filter { $0.t >= day.start - 0.5 && $0.t <= day.end + 0.5 }
    }

    func add(_ day: Day, _ points: [Point]) throws {
        try PointFile.encode(points).write(to: folder.appending(path: "\(day.id).points"), options: .atomic)
        cache[day.id] = points
        try save(day)
    }

    func save(_ day: Day) throws {
        try JSONEncoder().encode(day).write(to: folder.appending(path: "\(day.id).json"), options: .atomic)
        days.removeAll { $0.id == day.id }
        days.insert(day, at: days.firstIndex { $0.start < day.start } ?? days.endIndex)
        backup([day.id])
    }

    func edit(_ day: Day, analyse: Bool = false, _ change: (inout Day) -> Void) {
        var d = day
        change(&d)
        if analyse { Task { await reanalyse(d) } } else { attempt { try save(d) } }
    }

    private func reanalyse(_ day: Day) async {
        let p = await points(day), map = await Pistes.task.value
        let d = await Task.detached { var d = day; d.analyse(p, pistes: map); return d }.value
        attempt { try save(d) }
    }

    func delete(_ day: Day) {
        days.removeAll { $0.id == day.id }
        cache[day.id] = nil
        for e in ["json", "points"] { try? FileManager.default.removeItem(at: folder.appending(path: "\(day.id).\(e)")) }
        Backup.retire(day.id)
    }

    private func attempt(_ f: () throws -> Void) {
        do { try f() } catch { log.error("Saving failed: \(error)"); backupProblem = error.localizedDescription }
    }

    // MARK: Import

    /// Whether a day is already here, perhaps recorded by another app at the same time.
    private func has(_ d: Day) -> Bool {
        days.contains { $0.id == d.id || min($0.end, d.end) - max($0.start, d.start) > 0.5 * min($0.end - $0.start, d.end - d.start) }
    }

    struct ImportResult: Identifiable { let id = UUID(); var added = 0, known = 0, failed = 0 }

    func importFiles(_ urls: [URL]) async -> ImportResult {
        var r = ImportResult()
        working = L("Importing")
        defer { working = nil }
        let map = await Pistes.task.value
        for u in urls {
            let found = await Task.detached { () -> [Imported]? in
                let open = u.startAccessingSecurityScopedResource()
                defer { if open { u.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: u) else { return nil }
                return try? Importer.read(data, name: u.lastPathComponent)
            }.value
            guard let found, !found.isEmpty else { r.failed += 1; continue }
            for (n, i) in found.enumerated() {
                working = L("Importing %d of %d", n + 1, found.count)
                // The same day twice, or a day this app recorded alongside, is not imported again.
                if has(i.day) { r.known += 1; continue }
                let d = await Task.detached { var d = i.day; d.analyse(i.points, pistes: map); return d }.value
                do { try add(d, i.points); r.added += 1 } catch { r.failed += 1 }
            }
        }
        return r
    }

    // MARK: Backup

    func backup(_ ids: [UUID]) {
        guard Backup.isOn else { return }
        let folder = folder
        Task {
            let problem = await Task.detached { Backup.copy(ids, from: folder) }.value
            backupProblem = problem
        }
    }

    func backupAll() { backup(days.map(\.id)) }

    func restore(from url: URL) async -> ImportResult {
        var r = ImportResult()
        working = L("Restoring")
        defer { working = nil }
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        // Accept the chosen folder, the backup inside it, or its list of days.
        let places = [url, url.appending(path: "Days"), url.appending(path: Backup.name).appending(path: "Days")]
        for place in places {
            for d in await Task.detached(operation: { Store.read(place) }).value {
                if has(d) { r.known += 1; continue }
                guard let p = try? Data(contentsOf: place.appending(path: "\(d.id).points")) else { r.failed += 1; continue }
                do { try add(d, PointFile.decode(p)); r.added += 1 } catch { r.failed += 1 }
            }
        }
        return r
    }
}

/// Copies days into a folder the user picked, for example in iCloud Drive.
enum Backup {
    static let name = "Firn Backup"
    static var isOn: Bool { UserDefaults.standard.data(forKey: "backupFolder") != nil }
    static var last: Date? { UserDefaults.standard.object(forKey: "backupDate") as? Date }
    static var folderName: String? { UserDefaults.standard.string(forKey: "backupName") }

    static func choose(_ url: URL) throws {
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        UserDefaults.standard.set(try url.bookmarkData(), forKey: "backupFolder")
        UserDefaults.standard.set(url.lastPathComponent, forKey: "backupName")
    }

    static func turnOff() { for k in ["backupFolder", "backupName", "backupDate"] { UserDefaults.standard.removeObject(forKey: k) } }

    private static func with(_ f: (URL) throws -> Void) throws {
        guard let mark = UserDefaults.standard.data(forKey: "backupFolder") else { return }
        var stale = false
        let url = try URL(resolvingBookmarkData: mark, bookmarkDataIsStale: &stale)
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        if stale, let fresh = try? url.bookmarkData() { UserDefaults.standard.set(fresh, forKey: "backupFolder") }
        try f(url.appending(path: name).appending(path: "Days"))
    }

    /// Returns what went wrong, if anything.
    static func copy(_ ids: [UUID], from folder: URL) -> String? {
        do {
            try with { target in
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                for id in ids {
                    for e in ["points", "json"] {
                        let data = try Data(contentsOf: folder.appending(path: "\(id).\(e)")), to = target.appending(path: "\(id).\(e)")
                        var failure: NSError?, inner: Error?
                        NSFileCoordinator().coordinate(writingItemAt: to, options: .forReplacing, error: &failure) { u in
                            do { try data.write(to: u, options: .atomic) } catch { inner = error }
                        }
                        if let f = failure ?? inner { throw f }
                    }
                }
            }
            UserDefaults.standard.set(Date(), forKey: "backupDate")
            return nil
        } catch {
            log.error("Backup failed: \(error)")
            return error.localizedDescription
        }
    }

    /// A deleted day moves aside in the backup, so a restore does not bring it back but nothing is lost.
    static func retire(_ id: UUID) {
        Task.detached {
            try? with { target in
                let aside = target.deletingLastPathComponent().appending(path: "Deleted")
                try FileManager.default.createDirectory(at: aside, withIntermediateDirectories: true)
                for e in ["points", "json"] { try? FileManager.default.moveItem(at: target.appending(path: "\(id).\(e)"), to: aside.appending(path: "\(id).\(e)")) }
            }
        }
    }
}
