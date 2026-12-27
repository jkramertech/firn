import FirnCore
import SwiftUI

/// Numbers as people read them, in metric or imperial units.
enum Unit {
    static var imperial: Bool { UserDefaults.standard.bool(forKey: "imperial") }

    static func number(_ x: Double, _ digits: Int = 0) -> String {
        x.formatted(.number.precision(.fractionLength(digits)).grouping(.automatic))
    }

    static var speedUnit: String { imperial ? "mph" : "km/h" }
    static var heightUnit: String { imperial ? "ft" : "m" }
    static var distanceUnit: String { imperial ? "mi" : "km" }

    static func speedValue(_ v: Double) -> Double { max(0, v) * (imperial ? 2.236936 : 3.6) }
    static func heightValue(_ m: Double) -> Double { m * (imperial ? 3.28084 : 1) }
    static func distanceValue(_ m: Double) -> Double { m / (imperial ? 1609.344 : 1000) }

    static func speed(_ v: Double, _ digits: Int = 1) -> String { "\(number(speedValue(v), digits)) \(speedUnit)" }
    static func height(_ m: Double) -> String { "\(number(heightValue(m))) \(heightUnit)" }
    static func distance(_ m: Double) -> String { "\(number(distanceValue(m), distanceValue(m) < 100 ? 1 : 0)) \(distanceUnit)" }

    /// "1:52 h" from an hour on, "24 min" below, "45 s" below a minute.
    static func time(_ s: Double) -> String {
        if s < 60 { return "\(Int(s)) s" }
        let m = Int((s / 60).rounded())
        return m < 60 ? "\(m) min" : String(format: "%d:%02d h", m / 60, m % 60)
    }

    static func clock(_ t: Double, _ zone: TimeZone) -> String {
        var f = Date.FormatStyle(date: .omitted, time: .shortened); f.timeZone = zone
        return Date(timeIntervalSince1970: t).formatted(f)
    }
}

extension Day {
    var name: String { title ?? area ?? L("Ski day") }

    func dateText(_ long: Bool = true) -> String {
        var f = Date.FormatStyle().day().month(long ? .wide : .abbreviated); f.timeZone = timeZone
        if long { f = f.weekday(.wide).year() } else { f = f.weekday(.abbreviated) }
        return date.formatted(f)
    }

    var seed: Int { Int((start + Double(zone)) / 86400) }
}

func seasonName(_ y: Int) -> String { "\(y)/" + String(format: "%02d", (y + 1) % 100) }

extension Kind {
    var icon: String { stateIcon(rawValue) }
    var label: String {
        switch self {
        case .run: L("Run")
        case .lift: L("Lift")
        case .climb: L("Climb")
        case .pause: L("Break")
        }
    }
    var color: Color {
        switch self {
        case .run: Ink.red
        case .lift: Ink.blue
        case .climb: Ink.sun
        case .pause: Ink.quiet
        }
    }
}

/// European piste colours. Grades as in tools/build_pistes.py.
enum Grade {
    static func color(_ g: Int) -> Color { Color(uiColor: ui(g)) }

    static func ui(_ g: Int) -> UIColor {
        switch g {
        case 1: UIColor(Color(hex: 0x2E9E5B))
        case 2: UIColor(Color(hex: 0x2A7DE1))
        case 3: UIColor(Color(hex: 0xE0392B))
        case 4: UIColor(Color(light: 0x111111, dark: 0x8D95A5))
        case 5...7: UIColor(Color(hex: 0xF08A1D))
        default: UIColor(Color(hex: 0x7A88A3))
        }
    }

    static func name(_ g: Int) -> String {
        switch g {
        case 1: L("Beginner")
        case 2: L("Blue")
        case 3: L("Red")
        case 4: L("Black")
        case 5...7: L("Freeride")
        default: L("Off the map")
        }
    }
}

func liftName(_ type: Int) -> String {
    switch type {
    case 1: L("Cable car")
    case 2: L("Gondola")
    case 3, 4: L("Chairlift")
    case 5...8: L("Drag lift")
    case 9: L("Rope tow")
    case 10: L("Magic carpet")
    case 11: L("Funicular")
    case 12: L("Train")
    default: L("Lift")
    }
}

extension Segment {
    var title: String {
        if let name { return name }
        switch kind {
        case .run: return grade > 0 ? L("%@ run", Grade.name(grade)) : L("Off the map")
        case .lift: return down > up ? L("Ride down") : liftName(liftType)
        case .climb: return L("Climb")
        case .pause: return L("Break")
        }
    }
}
