import Foundation

public struct Imported: Sendable { public var day: Day; public var points: [Point] }

/// Reads Ski Tracks files (.skiz), backups holding many of them (.zip), and GPX.
public enum Importer {
    public static func read(_ data: Data, name: String) throws -> [Imported] {
        if data.starts(with: [0x50, 0x4b]) { return try archive([UInt8](data), name: name, depth: 0) }
        return gpx(String(decoding: data, as: UTF8.self), name: name).map { [$0] } ?? []
    }

    private static func archive(_ d: [UInt8], name: String, depth: Int) throws -> [Imported] {
        let entries = try Zip.entries(d)
        if let nodes = entries.first(where: { $0.name == "Nodes.csv" }) {
            let track = entries.first { $0.name == "Track.xml" }
            return skiz(nodes: try Zip.read(nodes, d), track: String(decoding: try track.map { try Zip.read($0, d) } ?? [], as: UTF8.self)).map { [$0] } ?? []
        }
        guard depth < 2 else { return [] }
        var out: [Imported] = []
        for e in entries where !e.name.contains("__MACOSX") {
            let n = e.name.lowercased()
            // One damaged day must not cost all the others.
            if n.hasSuffix(".skiz") || n.hasSuffix(".zip") { out += (try? archive(Zip.read(e, d), name: e.name, depth: depth + 1)) ?? [] }
            else if n.hasSuffix(".gpx"), let g = (try? Zip.read(e, d)).flatMap({ gpx(String(decoding: $0, as: UTF8.self), name: e.name) }) { out.append(g) }
        }
        return out.sorted { $0.day.start < $1.day.start }
    }

    static func skiz(nodes: [UInt8], track: String) -> Imported? {
        var points: [Point] = []
        for line in nodes.split(separator: 10) {
            let f = line.split(separator: 44, omittingEmptySubsequences: false).map { Double(String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespaces)) }
            guard f.count >= 7, let t = f[0], let lat = f[1], let lon = f[2], let alt = f[3] else { continue }
            points.append(Point(t: t, lat: lat, lon: lon, alt: Float(alt), speed: Float(f[5] ?? -1), acc: Float(f[6] ?? 10), vacc: Float(f.count > 7 ? f[7] ?? 10 : 10)))
        }
        guard points.count > 5 else { return nil }
        points.sort { $0.t < $1.t }
        func attribute(_ k: String) -> String? { between(track, "\(k)=\"", "\"").map(plain) }
        func metric(_ k: String) -> Double { between(track, "<\(k)>", "</").flatMap(Double.init) ?? 0 }
        var day = Day(start: points[0].t, end: points.last!.t, zone: offset(attribute("tz") ?? "") ?? zone(points[0]))
        // "Day 3 - 2025/2026" is what the app called every day; only a name typed by hand is worth keeping.
        if let n = attribute("name"), !n.isEmpty, n.range(of: #"^\S+ \d+ - \d{4}/\d{4}$"#, options: .regularExpression) == nil { day.title = n }
        day.original = Original(source: "Ski Tracks", maxSpeed: metric("maxspeed"), descent: metric("totaldescent"), distance: metric("distance"), runs: Int(metric("descents")))
        return Imported(day: day, points: points)
    }

    static func gpx(_ s: String, name: String) -> Imported? {
        let iso = ISO8601DateFormatter(), fine = ISO8601DateFormatter()
        fine.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var points: [Point] = []
        for part in s.components(separatedBy: "<trkpt").dropFirst() {
            guard let lat = between(part, "lat=\"", "\"").flatMap(Double.init), let lon = between(part, "lon=\"", "\"").flatMap(Double.init),
                  let time = between(part, "<time>", "</time>"), let t = iso.date(from: time) ?? fine.date(from: time) else { continue }
            let speed = (between(part, "<speed>", "</speed>") ?? between(part, "<gpxtpx:speed>", "</gpxtpx:speed>")).flatMap(Double.init)
            points.append(Point(t: t.timeIntervalSince1970, lat: lat, lon: lon, alt: Float(between(part, "<ele>", "</ele>").flatMap(Double.init) ?? 0),
                                speed: Float(speed ?? -1), acc: 8, vacc: 8))
        }
        points.sort { $0.t < $1.t }
        guard points.count > 5 else { return nil }
        // Without recorded speeds they come from the distance over a few seconds.
        if points.allSatisfy({ $0.speed < 0 }) {
            var a = 0
            for i in points.indices {
                while points[i].t - points[a].t > 4 { a += 1 }
                let dt = points[i].t - points[a].t
                if dt > 0 { points[i].speed = Float(points[i].distance(to: points[a]) / dt) }
            }
        }
        return Imported(day: Day(start: points[0].t, end: points.last!.t, zone: zone(points[0])), points: points)
    }

    public static func exportGPX(_ day: Day, _ points: [Point], title: String) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<gpx version=\"1.1\" creator=\"Firn\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n<trk><name>\(escape(title))</name><trkseg>\n"
        for p in points {
            s += String(format: "<trkpt lat=\"%.7f\" lon=\"%.7f\"><ele>%.1f</ele><time>", p.lat, p.lon, Double(p.alt)) + iso.string(from: Date(timeIntervalSince1970: p.t)) + "</time>"
            if p.speed >= 0 { s += String(format: "<extensions><speed>%.2f</speed></extensions>", Double(p.speed)) }
            s += "</trkpt>\n"
        }
        return s + "</trkseg></trk>\n</gpx>\n"
    }

    /// Clock time where the track was made: the phone's own zone if it fits the place, else by longitude.
    public static func zone(_ p: Point) -> Int {
        let here = TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: p.t)), sun = Int((p.lon / 15).rounded()) * 3600
        return abs(here - sun) <= 7200 ? here : sun
    }

    static func offset(_ s: String) -> Int? {
        guard s.count == 6, let h = Int(s.dropFirst().prefix(2)), let m = Int(s.suffix(2)) else { return nil }
        return (s.hasPrefix("-") ? -1 : 1) * (h * 3600 + m * 60)
    }

    private static func between(_ s: String, _ a: String, _ b: String) -> String? {
        guard let x = s.range(of: a), let y = s.range(of: b, range: x.upperBound..<s.endIndex) else { return nil }
        return String(s[x.upperBound..<y.lowerBound])
    }

    private static func plain(_ s: String) -> String {
        [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&amp;", "&")].reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    private static func escape(_ s: String) -> String {
        [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;")].reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }
}
