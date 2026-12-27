// Colours, type and the live activity's data, for the app and its widget extension.
import ActivityKit
import CoreText
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
    }
}

/// The inks of the posters, and the paper behind everything else.
enum Ink {
    static let navy = Color(hex: 0x132A52)
    static let blue = Color(hex: 0x2F6DB5)
    static let red = Color(hex: 0xE8472B)
    static let sun = Color(hex: 0xF6C445)
    static let snow = Color.white

    static let page = Color(light: 0xF1F5FA, dark: 0x0A1428)
    static let card = Color(light: 0xFFFFFF, dark: 0x14223F)
    static let text = Color(light: 0x132A52, dark: 0xF4F7FC)
    static let quiet = Color(light: 0x566684, dark: 0xA3B1CC)
    static let line = Color(light: 0xD9E1EC, dark: 0x263757)
    static let accent = Color(light: 0xC93A20, dark: 0xFF7A5E)
}

extension Font {
    /// Archivo, with its width axis: posters are set narrow and heavy.
    static func archivo(_ size: CGFloat, _ weight: Int = 600, width: Int = 100, relativeTo style: UIFont.TextStyle = .body, scales: Bool = true) -> Font {
        let d = UIFontDescriptor(fontAttributes: [
            .name: "Archivo-SemiBold",
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [0x77676874: weight, 0x77647468: width],
        ])
        let f = UIFont(descriptor: d, size: size)
        return Font((scales ? UIFontMetrics(forTextStyle: style).scaledFont(for: f, maximumPointSize: size * 1.5) : f) as CTFont)
    }

    static func poster(_ size: CGFloat) -> Font { archivo(size, 900, width: 76, scales: false) }
}

func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }
func L(_ key: String, _ args: CVarArg...) -> String { String(format: NSLocalizedString(key, comment: ""), locale: .current, arguments: args) }

struct SkiActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// run, lift, climb or pause.
        var state: String
        var place: String
        var speed: String
        var unit: String
        var top: String
        var descent: String
        var runs: Int
    }

    var started: Date
}

func stateName(_ s: String) -> String {
    switch s {
    case "run": L("Skiing")
    case "lift": L("On the lift")
    case "climb": L("Climbing")
    default: L("Break")
    }
}

/// The sign for what was done. Apple has no gondola or chairlift: its "cablecar" is a tram.
struct StateIcon: View {
    let state: String
    var lift = 0
    var size: CGFloat = 18

    var body: some View {
        Group {
            if state == "lift" { Image([3, 4].contains(lift) ? "chairlift" : (5...10).contains(lift) ? "draglift" : "gondola").resizable().scaledToFit().frame(width: size * 1.2, height: size * 1.2) }
            else { Image(systemName: state == "run" ? "figure.skiing.downhill" : state == "climb" ? "figure.hiking" : "cup.and.saucer.fill").font(.system(size: size, weight: .semibold)) }
        }
        .accessibilityHidden(true)
    }
}
