import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct GoPulseWidgetBundle: WidgetBundle {
    var body: some Widget {
        BatteryWidget()
        BatteryLiveActivity()
    }
}

private func levelColor(_ level: Int?) -> Color {
    guard let level else { return .gray }
    return level > 50 ? .green : level > 20 ? .yellow : .red
}

struct BatteryEntry: TimelineEntry {
    let date: Date
    let snapshot: CameraSnapshot
    var stale = false
}

struct BatteryProvider: TimelineProvider {
    func placeholder(in context: Context) -> BatteryEntry {
        BatteryEntry(date: Date(), snapshot: CameraSnapshot(phase: .connected, level: 80, updatedAt: Date()))
    }

    func getSnapshot(in context: Context, completion: @escaping (BatteryEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : BatteryEntry(date: Date(), snapshot: SharedStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BatteryEntry>) -> Void) {
        let snapshot = SharedStore.load()
        var entries = [BatteryEntry(date: Date(), snapshot: snapshot)]
        if snapshot.phase.isActive {
            entries.append(BatteryEntry(date: Date().addingTimeInterval(600), snapshot: snapshot, stale: true))
        }
        completion(Timeline(entries: entries, policy: .never))
    }
}

/// systemSmall es el tamaño que CarPlay muestra desde iOS 26.
struct BatteryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BatteryWidget", provider: BatteryProvider()) { entry in
            BatteryWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color.black }
        }
        .configurationDisplayName("Batería GoPro")
        .description("Nivel de la GoPro y botón para iniciar o finalizar.")
        .supportedFamilies([.systemSmall])
    }
}

struct BatteryWidgetView: View {
    let entry: BatteryEntry

    var body: some View {
        let s = entry.snapshot
        VStack(alignment: .leading, spacing: 4) {
            Text(s.levelText)
                .font(.system(size: 46, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.6)
                .foregroundStyle(s.phase.isActive && !entry.stale ? levelColor(s.level) : .gray)
            Text(entry.stale ? "Sin datos recientes" : s.phase.label)
                .font(.caption.bold()).foregroundStyle(.white).lineLimit(2)
            if let date = s.updatedAt {
                Text(date, style: .time).font(.caption2).foregroundStyle(.gray)
            }
            Spacer(minLength: 0)
            if s.phase.isActive {
                Button(intent: StopMonitoringIntent()) {
                    Label("Finalizar", systemImage: "stop.fill").font(.caption.bold()).frame(maxWidth: .infinity)
                }
                .tint(.red)
            } else {
                Button(intent: StartMonitoringIntent()) {
                    Label("Iniciar", systemImage: "play.fill").font(.caption.bold()).frame(maxWidth: .infinity)
                }
                .tint(.blue)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// Aparece en pantalla bloqueada, Dynamic Island y CarPlay mientras la vigilancia está activa.
struct BatteryLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CameraActivityAttributes.self) { context in
            ActivityCard(snapshot: context.state, stale: context.isStale)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "video.fill").foregroundStyle(levelColor(context.state.level))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.levelText).font(.title.bold()).foregroundStyle(levelColor(context.state.level))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.isStale ? "Sin datos recientes" : context.state.phase.label)
                        Spacer()
                        Button(intent: StopMonitoringIntent()) { Label("Finalizar", systemImage: "stop.fill") }
                            .tint(.red)
                    }
                }
            } compactLeading: {
                Image(systemName: "video.fill").foregroundStyle(levelColor(context.state.level))
            } compactTrailing: {
                Text(context.state.levelText).foregroundStyle(levelColor(context.state.level))
            } minimal: {
                Text(context.state.levelText).font(.caption2).foregroundStyle(levelColor(context.state.level))
            }
        }
        .supplementalActivityFamilies([.small])
    }
}

struct ActivityCard: View {
    @Environment(\.activityFamily) private var family
    let snapshot: CameraSnapshot
    let stale: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("GoPro").font(.headline)
                Text(stale ? "Sin datos recientes" : snapshot.phase.label)
                    .font(.caption).foregroundStyle(.gray).lineLimit(2)
            }
            Spacer()
            Text(snapshot.levelText)
                .font(.system(size: family == .small ? 34 : 44, weight: .bold, design: .rounded))
                .foregroundStyle(stale ? .gray : levelColor(snapshot.level))
        }
        .foregroundStyle(.white)
        .padding(family == .small ? 8 : 16)
    }
}
