import WidgetKit
import SwiftUI
import AppIntents

// MARK: - Керування розеткою з віджета (iOS 17+)

struct TogglePlugIntent: AppIntent {
    static var title: LocalizedStringResource = "Перемкнути розетку"

    func perform() async throws -> some IntentResult {
        guard let creds = Credentials.load() else { return .result() }
        let current = SnapshotStore.load()
        let target = !(current?.plugOn ?? false)
        try await TapoCloud(creds: creds).setPlug(on: target)
        if var s = current {
            s.plugOn = target
            s.updated = Date()
            SnapshotStore.save(s)
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

// MARK: - Timeline

struct HomeEntry: TimelineEntry {
    let date: Date
    let snapshot: HomeSnapshot?
    let stale: Bool
}

struct HomeProvider: TimelineProvider {
    func placeholder(in context: Context) -> HomeEntry {
        HomeEntry(date: .now, snapshot: .demo, stale: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (HomeEntry) -> Void) {
        completion(HomeEntry(date: .now, snapshot: SnapshotStore.load() ?? .demo, stale: false))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HomeEntry>) -> Void) {
        Task {
            let previous = SnapshotStore.load()
            var entry = HomeEntry(date: .now, snapshot: previous, stale: true)
            if let creds = Credentials.load() {
                do {
                    let fresh = try await TapoCloud(creds: creds).snapshot(previous: previous)
                    SnapshotStore.save(fresh)
                    entry = HomeEntry(date: .now, snapshot: fresh, stale: false)
                } catch {
                    // лишаємо останні відомі дані з позначкою "застаріло"
                }
            }
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(15 * 60))))
        }
    }
}

// MARK: - Views

struct HomeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: HomeEntry

    private var background: Color {
        if family == .systemSmall, BackgroundChoice.isAuto, let s = entry.snapshot { return s.tempPalette.bg }
        return Theme.bg
    }

    var body: some View {
        Group {
            if let s = entry.snapshot {
                switch family {
                case .systemSmall: SmallView(s: s, stale: entry.stale)
                case .systemLarge: LargeView(s: s, stale: entry.stale)
                case .accessoryRectangular: LockRectView(s: s)
                case .accessoryCircular: LockCircleView(s: s)
                default: MediumView(s: s, stale: entry.stale)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tapo недоступний")
                        .font(.system(.subheadline, design: .rounded).weight(.bold))
                        .foregroundStyle(TilePalette.bad.bg)
                    Text("Відкрий застосунок і увійди").font(.caption).foregroundStyle(Theme.dim)
                }
            }
        }
        .containerBackground(for: .widget) { background }
    }
}

private struct Header: View {
    let s: HomeSnapshot
    let stale: Bool
    var color: Color = Theme.dim
    var body: some View {
        HStack {
            Text(s.climateName?.isEmpty == false ? s.climateName! : "Вдома")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(color)
            Spacer()
            Text(stale ? "застаріло · \(s.updated.formatted(date: .omitted, time: .shortened))"
                       : s.updated.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 10, design: .rounded))
                .foregroundStyle(stale ? Theme.warn : color)
        }
        .padding(.horizontal, 4)
    }
}

private struct PlugPill: View {
    let s: HomeSnapshot
    var body: some View {
        Button(intent: TogglePlugIntent()) {
            Pill(p: s.plugPalette, label: "Розетка", value: s.plugText) {
                LampIcon(on: s.plugIsOn, size: 26)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct StatusColumn: View {
    let s: HomeSnapshot
    var body: some View {
        VStack(spacing: 6) {
            Pill(p: s.cameraPalette, label: "Камера", value: s.cameraText) {
                SymbolIcon(name: s.cameraOnline == false ? "video.slash.fill" : "video.fill")
            }
            Pill(p: s.motionPalette, label: "Рух", value: s.motionText) {
                SymbolIcon(name: "figure.walk.motion")
            }
            PlugPill(s: s)
        }
    }
}

struct SmallView: View {
    let s: HomeSnapshot, stale: Bool
    var body: some View {
        let p = s.tempPalette
        VStack(alignment: .leading, spacing: 0) {
            Text(stale ? "застаріло" : (s.climateName?.isEmpty == false ? s.climateName! : "Вдома"))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(p.fg.opacity(0.75))
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(s.temperature.map { String(format: "%.1f", $0) } ?? "–")
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text("°C").font(.system(size: 14, design: .rounded))
            }
            .foregroundStyle(p.fg)
            HStack(spacing: 3) {
                Image(systemName: "drop.fill").font(.system(size: 10))
                Text(s.humidity.map { "\($0)%" } ?? "–").font(.system(size: 12, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(p.chipFg)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(p.chipBg, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .padding(.top, 4)
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                circle(s.cameraPalette) { Image(systemName: s.cameraOnline == false ? "video.slash.fill" : "video.fill").font(.system(size: 14, weight: .semibold)) }
                circle(s.motionPalette) { Image(systemName: "figure.walk.motion").font(.system(size: 14, weight: .semibold)) }
                Button(intent: TogglePlugIntent()) {
                    circle(s.plugPalette) { LampIcon(on: s.plugIsOn, size: 20) }
                }.buttonStyle(.plain)
            }
        }
    }

    private func circle<C: View>(_ p: TilePalette, @ViewBuilder _ content: () -> C) -> some View {
        ZStack {
            Circle().fill(p.bg)
            content().foregroundStyle(p.fg)
        }
        .frame(width: 32, height: 32)
    }
}

struct MediumView: View {
    let s: HomeSnapshot, stale: Bool
    var body: some View {
        VStack(spacing: 6) {
            Header(s: s, stale: stale)
            HStack(spacing: 8) {
                TempTile(s: s).frame(width: 118)
                StatusColumn(s: s)
            }
        }
    }
}

struct LargeView: View {
    let s: HomeSnapshot, stale: Bool
    var body: some View {
        VStack(spacing: 6) {
            Header(s: s, stale: stale)
            HStack(spacing: 8) {
                TempTile(s: s, scale: 1.1).frame(width: 130)
                StatusColumn(s: s)
            }
            .frame(height: 150)
            Pill(p: s.hubPalette, label: "Хаб", value: s.hubText) { SymbolIcon(name: "dot.radiowaves.left.and.right") }
            Pill(p: .battery(s.motionBattery), label: "Датчик руху", value: s.motionBattery.map { "\($0)%" } ?? "—") {
                SymbolIcon(name: "battery.75percent")
            }
            Pill(p: .battery(s.climateBattery), label: "Датчик клімату", value: s.climateBattery.map { "\($0)%" } ?? "—") {
                SymbolIcon(name: "battery.75percent")
            }
        }
    }
}

struct LockRectView: View {
    let s: HomeSnapshot
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(s.temperature.map { String(format: "%.1f°", $0) } ?? "–")  \(s.humidity.map { "\($0)%" } ?? "–")")
                .font(.system(.headline, design: .rounded))
            Text("Камера \(s.cameraText) · Рух \(s.motionText)").font(.caption2)
        }
    }
}

struct LockCircleView: View {
    let s: HomeSnapshot
    var body: some View {
        VStack(spacing: 0) {
            Text(s.temperature.map { String(format: "%.0f°", $0) } ?? "–")
                .font(.system(.title3, design: .rounded).weight(.bold))
            Text(s.humidity.map { "\($0)%" } ?? "–").font(.caption2)
        }
    }
}

// MARK: - Widget

struct TapoHomeWidget: Widget {
    let kind = "TapoHomeWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: HomeProvider()) { entry in
            HomeWidgetView(entry: entry)
        }
        .configurationDisplayName("Tapo Home")
        .description("Температура, вологість, камера, рух і розетка.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular])
    }
}

@main
struct TapoWidgetBundle: WidgetBundle {
    var body: some Widget { TapoHomeWidget() }
}
