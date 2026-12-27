// Compares the detection with what Ski Tracks found: firn-eval pistes.bin FILE... [-v]
import FirnCore
import Foundation

let args = CommandLine.arguments.dropFirst().filter { $0 != "-v" }
let verbose = CommandLine.arguments.contains("-v")
guard let map = args.first, let data = FileManager.default.contents(atPath: map) else { fatalError("usage: firn-eval pistes.bin FILE... [-v]") }
let t0 = Date()
let pistes = PisteMap(data)
print("map", pistes?.features.count ?? -1, String(format: "%.2fs", Date().timeIntervalSince(t0)))
func f(_ x: Double, _ n: Int = 0) -> String { String(format: "%.\(n)f", x) }
let clock = DateFormatter()
clock.dateFormat = "HH:mm:ss"
for path in args.dropFirst() {
    guard let d = FileManager.default.contents(atPath: path) else { continue }
    for var i in try Importer.read(d, name: path) {
        let t = Date()
        i.day.analyse(i.points, pistes: pistes)
        let x = i.day.totals, o = i.day.original
        clock.timeZone = i.day.timeZone
        let day = ISO8601DateFormatter().string(from: i.day.date).prefix(10)
        print(day, "runs \(x.runs)/\(o?.runs ?? 0) lifts \(x.lifts) climbs \(x.climbs) down \(f(x.descent))/\(f(o?.descent ?? 0)) dist \(f(x.distance))/\(f(o?.distance ?? 0)) vmax \(f(x.maxSpeed, 2))/\(f(o?.maxSpeed ?? 0, 2)) ski \(f(x.skiTime / 60)) lift \(f(x.liftTime / 60)) wait \(f(x.waitTime / 60)) pause \(f(x.pauseTime / 60)) slope \(f(x.maxSlope)) [\(i.day.area ?? "-")] \(f(Date().timeIntervalSince(t) * 1000))ms")
        if verbose { for s in i.day.segments { print("   ", clock.string(from: Date(timeIntervalSince1970: s.start)), clock.string(from: Date(timeIntervalSince1970: s.end)), s.kind.rawValue, "+\(f(s.up)) -\(f(s.down)) \(f(s.distance))m \(f(s.maxSpeed * 3.6))km/h g\(s.grade)", s.name ?? "-") } }
    }
}
