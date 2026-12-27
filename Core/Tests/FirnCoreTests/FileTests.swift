import XCTest
@testable import FirnCore

final class FileTests: XCTestCase {
    func testPointsSurviveACutOffFile() {
        var a = Trail(); a.go(100, climb: 20, speed: 5)
        let d = PointFile.encode(a.points)
        XCTAssertEqual(PointFile.decode(d), a.points)
        XCTAssertEqual(PointFile.decode(d.dropLast(7)).count, a.points.count - 1)
    }

    func testGPXRoundTrip() throws {
        var a = Trail(); a.go(300, climb: 60, speed: 5); a.go(400, climb: -60, speed: 10)
        let day = Day(start: a.points[0].t, end: a.points.last!.t, zone: 3600)
        let s = Importer.exportGPX(day, a.points, title: "A & <B>")
        XCTAssertTrue(s.contains("A &amp; &lt;B&gt;"))
        let back = try Importer.read(Data(s.utf8), name: "x.gpx")
        XCTAssertEqual(back.first?.points.count, a.points.count)
        XCTAssertEqual(back[0].points[10].lat, a.points[10].lat, accuracy: 1e-6)
        XCTAssertEqual(back[0].points[10].speed, a.points[10].speed, accuracy: 0.01)
    }

    /// A deflated archive in an archive, as Ski Tracks writes its backups. Made by tools/make_fixture.py.
    func testSkiTracksBackup() throws {
        let days = try Importer.read(try XCTUnwrap(Data(base64Encoded: fixture)), name: "Backup.zip")
        XCTAssertEqual(days.count, 1)
        XCTAssertEqual(days[0].points.count, 40)
        XCTAssertEqual(days[0].day.zone, 3600)
        XCTAssertEqual(days[0].day.title, "Powder & sun")
        XCTAssertEqual(days[0].day.original?.maxSpeed, 15.5)
        XCTAssertEqual(days[0].day.original?.runs, 3)
    }

    func testDamagedArchives() {
        let good = [UInt8](Data(base64Encoded: fixture)!)
        for cut in stride(from: 0, to: good.count, by: 7) {
            _ = try? Importer.read(Data(good[0..<cut]), name: "x.zip")
            var bad = good; bad[cut] ^= 0xff
            _ = try? Importer.read(Data(bad), name: "x.zip")
        }
    }

    func testSeasonTurnsInJuly() {
        XCTAssertEqual(Day(start: 1_767_000_000, end: 0, zone: 3600).season, 2025)
        XCTAssertEqual(Day(start: 1_780_000_000, end: 0, zone: 3600).season, 2025)
        XCTAssertEqual(Day(start: 1_785_000_000, end: 0, zone: 3600).season, 2026)
    }

    func testPisteMap() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../ios/App/Resources/pistes.bin")
        let map = try XCTUnwrap(PisteMap(Data(contentsOf: url)))
        XCTAssertGreaterThan(map.features.count, 50_000)
        XCTAssertNotNil(map.area(lat: 45.98, lon: 7.72))
        let lift = try XCTUnwrap(map.features.indices.first { map.features[$0].kind == .lift && map.features[$0].grade == 2 && map.length($0) > 1500 })
        let ends = map.coordinates(lift), a = ends.first!, b = ends.last!
        var line: [Point] = []
        for i in 0...200 {
            let f = Double(i) / 200, lat = a.lat + (b.lat - a.lat) * f, lon = a.lon + (b.lon - a.lon) * f
            line.append(Point(t: Double(i) * 2, lat: lat, lon: lon, alt: 1500 + Float(i) * 2, speed: 5, acc: 5, vacc: 5))
        }
        if ends.count == 2 { XCTAssertTrue(map.followsLift(line)); XCTAssertEqual(map.matchLift(line).pieces.first?.name, map.features[lift].name) }
        XCTAssertNil(PisteMap(Data([1, 2, 3])))
    }
}
