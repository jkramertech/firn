import ActivityKit
import CoreLocation
import CoreMotion
import FirnCore
import Observation
import UIKit

/// Records a ski day: GPS once a second, altitude from the barometer steadied by GPS.
///
/// Every fix goes to a file at once. If iOS or a flat battery ends the app, the day so far is still there and the
/// recording goes on at the next launch.
@MainActor @Observable
final class Recorder: NSObject, CLLocationManagerDelegate {
    private(set) var day: Day?
    private(set) var state = Kind.pause
    private(set) var speed = 0.0
    private(set) var altitude = 0.0
    private(set) var last: Point?
    private(set) var points: [Point] = []
    private(set) var denied = false
    private(set) var imprecise = false
    /// Since when no usable fix has come in, for the "searching" note.
    private(set) var lastFix: Date?

    /// Counts up whenever runs and lifts were worked out again.
    private(set) var revision = 0

    var isRecording: Bool { day != nil }

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let altimeter = CMAltimeter()
    @ObservationIgnored private var session: CLBackgroundActivitySession?
    @ObservationIgnored private var file: FileHandle?
    @ObservationIgnored private var relative: Double?
    @ObservationIgnored private var offset = 0.0
    @ObservationIgnored private var offsets = 0
    @ObservationIgnored private var analysed = Date.distantPast
    @ObservationIgnored private var analysing = false
    @ObservationIgnored private var activity: Activity<SkiActivity>?
    @ObservationIgnored private var shown = Date.distantPast

    private static let folder = URL.applicationSupportDirectory
    private static let pointsFile = folder.appending(path: "recording.points")
    private static let dayFile = folder.appending(path: "recording.json")

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .other
        manager.pausesLocationUpdatesAutomatically = false
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
    }

    /// Picks up a recording that was cut off.
    func resume() {
        guard day == nil, let data = try? Data(contentsOf: Self.dayFile), let d = try? JSONDecoder().decode(Day.self, from: data) else { return }
        points = (try? Data(contentsOf: Self.pointsFile)).map(PointFile.decode) ?? []
        last = points.last
        day = d
        listen()
        analyse()
    }

    func start() {
        guard day == nil else { return }
        let now = Date(), d = Day(start: now.timeIntervalSince1970, end: now.timeIntervalSince1970, zone: TimeZone.current.secondsFromGMT())
        points = []; last = nil; speed = 0; state = .pause; lastFix = nil
        do {
            try Data().write(to: Self.pointsFile, options: .completeFileProtectionUntilFirstUserAuthentication)
            try JSONEncoder().encode(d).write(to: Self.dayFile, options: .completeFileProtectionUntilFirstUserAuthentication)
        } catch { log.error("Cannot write the recording: \(error)") }
        day = d
        listen()
    }

    private func listen() {
        // Asked once; "While Using" is enough to record with the screen locked. "Always" lets iOS restart the app.
        if manager.authorizationStatus == .notDetermined { manager.requestAlwaysAuthorization() }
        permission()
        file = try? FileHandle(forWritingTo: Self.pointsFile)
        // A record cut in half by a crash would shift everything after it.
        if let end = try? file?.seekToEnd() { try? file?.truncate(atOffset: end - end % UInt64(PointFile.size)); _ = try? file?.seekToEnd() }
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        session = CLBackgroundActivitySession()
        manager.startUpdatingLocation()
        if CLLocationManager.significantLocationChangeMonitoringAvailable() { manager.startMonitoringSignificantLocationChanges() }
        relative = nil; offsets = 0
        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                guard let data else { return }
                let v = data.relativeAltitude.doubleValue
                MainActor.assumeIsolated { self?.relative = v }
            }
        }
        startActivity()
    }

    /// Ends the recording and hands over the day with its points.
    func stop() async -> (Day, [Point])? {
        guard var d = day else { return nil }
        silence()
        let p = points, map = await Pistes.task.value
        d.end = p.last?.t ?? Date().timeIntervalSince1970
        let done = await Task.detached { [d] in var d = d; d.analyse(p, pistes: map); return d }.value
        await endActivity()
        return (done, p)
    }

    /// Only after the day is safely stored, or thrown away on purpose.
    func clear() {
        for u in [Self.pointsFile, Self.dayFile] { try? FileManager.default.removeItem(at: u) }
        day = nil; points = []; last = nil; speed = 0; state = .pause
    }

    private func silence() {
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()
        manager.allowsBackgroundLocationUpdates = false
        altimeter.stopRelativeAltitudeUpdates()
        session?.invalidate(); session = nil
        try? file?.close(); file = nil
    }

    private func permission() {
        denied = [.denied, .restricted].contains(manager.authorizationStatus)
        imprecise = manager.accuracyAuthorization == .reducedAccuracy && !denied
    }

    // MARK: Location

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { permission(); if isRecording && !denied { self.manager.startUpdatingLocation() } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        log.error("Location: \(error)")
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { for l in locations { take(l) } }
    }

    private func take(_ l: CLLocation) {
        guard let d = day, l.horizontalAccuracy >= 0, l.horizontalAccuracy < 100, l.timestamp.timeIntervalSince1970 >= d.start - 2,
              l.timestamp.timeIntervalSince1970 > last?.t ?? 0 else { return }
        var alt = l.altitude
        if let relative {
            // The barometer is exact from second to second but drifts with the weather; GPS is the other way round.
            if l.verticalAccuracy > 0 && l.verticalAccuracy < 20 {
                offsets += 1
                offset += (l.altitude - relative - offset) * max(0.003, 1 / Double(offsets))
            }
            if offsets > 0 { alt = relative + offset } else if let last { alt = Double(last.alt) }
        } else if l.verticalAccuracy <= 0, let last { alt = Double(last.alt) }
        // Below zero means iOS has no speed. A missing accuracy alone does not make it wrong.
        let good = l.speed >= 0
        let p = Point(t: l.timestamp.timeIntervalSince1970, lat: l.coordinate.latitude, lon: l.coordinate.longitude, alt: Float(alt),
                      speed: good ? Float(l.speed) : -1, acc: Float(l.horizontalAccuracy), vacc: Float(l.verticalAccuracy))
        points.append(p)
        do { try file?.write(contentsOf: PointFile.encode([p])) } catch { log.error("Cannot append: \(error)") }
        last = p
        lastFix = Date()
        speed = good ? l.speed : 0
        altitude = alt
        let next = Detector.now(points.suffix(200), before: state), changed = next != state
        state = next
        if Date().timeIntervalSince(analysed) > 8 { analyse() }
        if changed || Date().timeIntervalSince(shown) > 10 { updateActivity() }
    }

    /// The whole day is worked out again every few seconds. It takes milliseconds and cannot drift from the final result.
    private func analyse() {
        guard !analysing, let d = day else { return }
        analysing = true; analysed = Date()
        let p = points
        Task {
            let map = await Pistes.task.value
            let r = await Task.detached { [d] in var x = d; x.analyse(p, pistes: map); x.end = Date().timeIntervalSince1970; return x }.value
            if var now = day, now.id == r.id {
                now.segments = r.segments; now.totals = r.totals; now.ridge = r.ridge; now.area = r.area
                day = now; revision += 1
            }
            analysing = false
        }
    }

    var place: String {
        guard let s = day?.segments.last(where: { $0.kind != .pause }), s.kind == state, let l = last, l.t - s.end < 60 else { return "" }
        return s.pieces.last { !$0.name.isEmpty }?.name ?? ""
    }

    var liftType: Int { state == .lift ? day?.segments.last { $0.kind == .lift }?.liftType ?? 0 : 0 }

    /// The number of the run being skied, or of the last one.
    var runNumber: Int { day?.totals.runs ?? 0 }

    // MARK: Lock screen

    private var content: SkiActivity.ContentState {
        let t = day?.totals ?? Totals()
        return .init(state: state.rawValue, place: place, speed: Unit.number(Unit.speedValue(speed)), unit: Unit.speedUnit,
                     top: Unit.speed(t.maxSpeed, 0), descent: Unit.height(t.descent), runs: t.runs)
    }

    private func startActivity() {
        guard let d = day, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if let running = Activity<SkiActivity>.activities.first { activity = running; return }
        activity = try? Activity.request(attributes: SkiActivity(started: d.date), content: .init(state: content, staleDate: nil))
    }

    private func updateActivity() {
        shown = Date()
        guard let activity else { return }
        let c = content
        Task { await activity.update(.init(state: c, staleDate: Date().addingTimeInterval(300))) }
    }

    private func endActivity() async {
        for a in Activity<SkiActivity>.activities { await a.end(nil, dismissalPolicy: .immediate) }
        activity = nil
    }

    #if DEBUG
    /// Fills a recording from a finished track, for screenshots.
    func pretend(_ p: [Point]) {
        guard let f = p.first, let l = p.last else { return }
        points = p; last = l; day = Day(start: f.t, end: l.t, zone: Importer.zone(f)); lastFix = Date()
        speed = Double(l.speed); altitude = Double(l.alt); state = Detector.now(p.suffix(200), before: .run)
        analyse()
    }
    #endif
}
