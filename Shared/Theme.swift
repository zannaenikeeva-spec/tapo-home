import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

/// Кольори однієї яскравої плитки: фон, текст і "чіп" (вологість).
struct TilePalette {
    let bg: Color
    let fg: Color
    let chipBg: Color
    let chipFg: Color

    static let warm  = TilePalette(bg: Color(hex: 0xFF7A59), fg: Color(hex: 0x2A1208), chipBg: Color(hex: 0xFFD0C2), chipFg: Color(hex: 0x7A2410))
    static let cold  = TilePalette(bg: Color(hex: 0x5CB8FF), fg: Color(hex: 0x06243F), chipBg: Color(hex: 0xC9E7FF), chipFg: Color(hex: 0x0B3B66))
    static let hot   = TilePalette(bg: Color(hex: 0xFF5A4D), fg: Color(hex: 0x3B0A06), chipBg: Color(hex: 0xFFC9C3), chipFg: Color(hex: 0x7A1C14))
    static let good  = TilePalette(bg: Color(hex: 0x5EEAA8), fg: Color(hex: 0x05382A), chipBg: Color(hex: 0xC4F8E0), chipFg: Color(hex: 0x05382A))
    static let bad   = TilePalette(bg: Color(hex: 0xFF8CA3), fg: Color(hex: 0x4A0A1B), chipBg: Color(hex: 0xFFD0DA), chipFg: Color(hex: 0x4A0A1B))
    static let calm  = TilePalette(bg: Color(hex: 0xB79CFF), fg: Color(hex: 0x2B1466), chipBg: Color(hex: 0xDDD0FF), chipFg: Color(hex: 0x2B1466))
    static let amber = TilePalette(bg: Color(hex: 0xFFC247), fg: Color(hex: 0x4A2C00), chipBg: Color(hex: 0xFFE3A3), chipFg: Color(hex: 0x4A2C00))
    static let off   = TilePalette(bg: Color(hex: 0x3A3677), fg: Color(hex: 0xD9D6FF), chipBg: Color(hex: 0x4A4688), chipFg: Color(hex: 0xD9D6FF))

    static func battery(_ b: Int?) -> TilePalette {
        guard let b else { return .off }
        return b < 20 ? .bad : .good
    }
}

/// Вибір кольору віджета: зберігається у спільних налаштуваннях (App Group).
enum BackgroundChoice {
    static let key = "bg_hex"
    static let autoValue = -1            // "Авто": малий віджет міняє колір за температурою
    static let defaultHex = 0x1E1B4B

    struct Preset: Identifiable {
        let name: String
        let hex: Int
        var id: Int { hex }
    }
    static let presets: [Preset] = [
        .init(name: "Авто", hex: autoValue),
        .init(name: "Індіго", hex: 0x1E1B4B),
        .init(name: "Ніч", hex: 0x14141F),
        .init(name: "Ягода", hex: 0x5B1A4A),
        .init(name: "Океан", hex: 0x0E3B5C),
        .init(name: "Ліс", hex: 0x0F4C3A),
        .init(name: "Захід", hex: 0xB5402A),
        .init(name: "Бузок", hex: 0x5B3FB0),
    ]

    static var hex: Int {
        let d = SharedDefaults.defaults
        return d.object(forKey: key) == nil ? defaultHex : d.integer(forKey: key)
    }
    static func set(_ hex: Int) { SharedDefaults.defaults.set(hex, forKey: key) }
    static var isAuto: Bool { hex == autoValue }
    static var color: Color { Color(hex: UInt32(isAuto ? defaultHex : hex)) }

    static func hex(from color: Color) -> Int {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Int(r * 255) << 16) | (Int(g * 255) << 8) | Int(b * 255)
    }
}

enum Theme {
    static var bg: Color { BackgroundChoice.color }
    static var background: Color { bg }
    static let dim = Color(hex: 0xB8B5E8)
    static let warn = Color(hex: 0xFFC247)
}

extension HomeSnapshot {
    var cameraText: String { cameraOnline == nil ? "—" : (cameraOnline! ? "онлайн" : "офлайн") }
    var cameraPalette: TilePalette { cameraOnline == nil ? .off : (cameraOnline! ? .good : .bad) }

    var motionText: String {
        guard let m = motionDetected else { return "—" }
        if m { return "є рух!" }
        guard let t = lastMotion else { return "спокійно" }
        return Self.ago(t)
    }
    var motionPalette: TilePalette { motionDetected == nil ? .off : (motionDetected! ? .amber : .calm) }

    var plugText: String {
        guard let online = plugOnline else { return "—" }
        if !online { return "офлайн" }
        return plugOn == true ? "увімк." : "вимк."
    }
    var plugPalette: TilePalette {
        guard let online = plugOnline else { return .off }
        if !online { return .bad }
        return plugOn == true ? .amber : .off
    }
    var plugIsOn: Bool { plugOnline == true && plugOn == true }

    var hubText: String { hubOnline == nil ? "—" : (hubOnline! ? "онлайн" : "офлайн") }
    var hubPalette: TilePalette { hubOnline == nil ? .off : (hubOnline! ? .good : .bad) }

    var tempPalette: TilePalette {
        guard let t = temperature else { return .off }
        if t < 19 { return .cold }
        if t > 26 { return .hot }
        return .warm
    }

    static func ago(_ date: Date) -> String {
        let m = Int(Date().timeIntervalSince(date) / 60)
        if m < 1 { return "щойно" }
        if m < 60 { return "\(m) хв тому" }
        let h = m / 60
        if h < 24 { return "\(h) год тому" }
        return "\(h / 24) дн тому"
    }
}
