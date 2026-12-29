import SwiftUI

/// Власна іконка лампи: коли розетка ввімкнена, світиться помаранчевим із променями.
struct LampIcon: View {
    var on: Bool
    var size: CGFloat = 26

    var body: some View {
        let u = size / 40
        let bulb = on ? Color(hex: 0xFF6A1F) : Color(hex: 0x6B67A8)
        let shine = on ? Color(hex: 0xFFD9BF) : Color(hex: 0x8F8BC7)
        let base = on ? Color(hex: 0x4A2C00) : Color(hex: 0xD9D6FF)

        ZStack {
            if on {
                Path { p in
                    p.move(to: CGPoint(x: 20 * u, y: 1 * u)); p.addLine(to: CGPoint(x: 20 * u, y: 4 * u))
                    p.move(to: CGPoint(x: 6 * u, y: 7 * u)); p.addLine(to: CGPoint(x: 8.5 * u, y: 9.5 * u))
                    p.move(to: CGPoint(x: 34 * u, y: 7 * u)); p.addLine(to: CGPoint(x: 31.5 * u, y: 9.5 * u))
                }
                .stroke(Color.white, style: StrokeStyle(lineWidth: 2 * u, lineCap: .round))
            }
            Circle().fill(bulb).frame(width: 14 * u, height: 14 * u).position(x: 20 * u, y: 14 * u)
            Circle().fill(bulb).frame(width: 19 * u, height: 19 * u).position(x: 20 * u, y: 26 * u)
            Ellipse().fill(shine).frame(width: 4 * u, height: 6 * u).position(x: 17 * u, y: 12 * u)
            Ellipse().fill(shine).frame(width: 4.4 * u, height: 7 * u).position(x: 16 * u, y: 24 * u)
            RoundedRectangle(cornerRadius: 1.75 * u).fill(base)
                .frame(width: 12 * u, height: 3.5 * u).position(x: 20 * u, y: 36.75 * u)
        }
        .frame(width: size, height: size)
    }
}

/// Велика плитка з температурою і вологістю.
struct TempTile: View {
    let s: HomeSnapshot
    var scale: CGFloat = 1

    var body: some View {
        let p = s.tempPalette
        VStack(alignment: .leading, spacing: 0) {
            Text(s.climateName?.isEmpty == false ? s.climateName! : "Температура")
                .font(.system(size: 11 * scale, weight: .medium, design: .rounded))
                .lineLimit(1)
            Spacer(minLength: 2)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(s.temperature.map { String(format: "%.1f", $0) } ?? "–")
                    .font(.system(size: 40 * scale, weight: .bold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text("°C").font(.system(size: 15 * scale, design: .rounded))
            }
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                Image(systemName: "drop.fill").font(.system(size: 11 * scale))
                Text(s.humidity.map { "\($0)%" } ?? "–")
                    .font(.system(size: 12 * scale, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(p.chipFg)
            .padding(.horizontal, 8 * scale).padding(.vertical, 3 * scale)
            .background(p.chipBg, in: RoundedRectangle(cornerRadius: 10 * scale, style: .continuous))
        }
        .foregroundStyle(p.fg)
        .padding(.horizontal, 12 * scale).padding(.vertical, 10 * scale)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(p.bg, in: RoundedRectangle(cornerRadius: 18 * scale, style: .continuous))
    }
}

/// Кольорова пілюля статусу: іконка, назва, значення.
struct Pill<Icon: View>: View {
    let p: TilePalette
    let label: String
    let value: String
    var scale: CGFloat = 1
    let icon: () -> Icon

    init(p: TilePalette, label: String, value: String, scale: CGFloat = 1,
         @ViewBuilder icon: @escaping () -> Icon) {
        self.p = p; self.label = label; self.value = value; self.scale = scale; self.icon = icon
    }

    var body: some View {
        HStack(spacing: 8 * scale) {
            icon()
            Text(label).font(.system(size: 12 * scale, design: .rounded)).lineLimit(1)
            Spacer(minLength: 2)
            Text(value).font(.system(size: 12 * scale, weight: .bold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(p.fg)
        .padding(.horizontal, 10 * scale)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(p.bg, in: RoundedRectangle(cornerRadius: 14 * scale, style: .continuous))
    }
}

struct SymbolIcon: View {
    let name: String
    var scale: CGFloat = 1
    var body: some View {
        Image(systemName: name)
            .font(.system(size: 15 * scale, weight: .semibold))
            .frame(width: 22 * scale)
    }
}
