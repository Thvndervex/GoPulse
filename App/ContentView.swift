import SwiftUI
import CoreBluetooth
import CoreLocation

func batteryColor(_ level: Int?) -> Color {
    guard let level else { return .gray }
    return level > 50 ? .green : level > 20 ? .yellow : .red
}

struct ContentView: View {
    @ObservedObject private var monitor = GoProMonitor.shared
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var location = RideLocation.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    gauge
                    startButton
                    travelMode
                    if let hint = monitor.hint {
                        Label(hint, systemImage: "info.circle.fill")
                            .font(.callout).foregroundStyle(.orange)
                    }
                    if location.authorization != .authorizedAlways { permission }
                    links
                }
                .padding(20)
            }
            .navigationTitle("GoPulse")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 8) {
                        Image("Logo").resizable().scaledToFit().frame(width: 30, height: 30)
                        Text("GoPulse").font(.title3.bold())
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var gauge: some View {
        let s = monitor.snapshot
        return ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: 18)
            Circle().trim(from: 0, to: Double(s.level ?? 0) / 100)
                .stroke(batteryColor(s.level), style: StrokeStyle(lineWidth: 18, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 6) {
                Text(s.levelText).font(.system(size: 72, weight: .bold, design: .rounded)).monospacedDigit()
                Text(s.phase.label).font(.headline).foregroundStyle(.secondary)
                if let date = s.updatedAt {
                    Text("Leída a las \(date.formatted(date: .omitted, time: .shortened))")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 270, height: 270)
        .padding(.top, 12)
        .accessibilityElement(children: .combine)
    }

    private var startButton: some View {
        Button {
            if monitor.isRunning { monitor.stop() } else { monitor.start() }
        } label: {
            Label(monitor.isRunning ? "Finalizar" : "Iniciar",
                  systemImage: monitor.isRunning ? "stop.fill" : "play.fill")
                .font(.title2.bold())
                .frame(maxWidth: .infinity, minHeight: 60)
        }
        .buttonStyle(.borderedProminent)
        .tint(monitor.isRunning ? .red : .blue)
    }

    private var travelMode: some View {
        Toggle(isOn: $settings.travelMode) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Modo viaje").font(.headline)
                Text(settings.travelMode
                     ? "Si la cámara se apaga, la espera 30 minutos."
                     : "Si la cámara se apaga, la espera 10 minutos.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(.white.opacity(0.08), in: .rect(cornerRadius: 16))
    }

    private var permission: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Permite la ubicación «Siempre»").font(.headline)
            Text("Sin eso, iOS puede pausar la lectura con la pantalla bloqueada y Siri no podrá iniciarla.")
                .font(.subheadline).foregroundStyle(.secondary)
            HStack {
                Button("Permitir") { location.requestPermission() }.buttonStyle(.bordered)
                Button("Abrir Ajustes") { openSettings() }.buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.white.opacity(0.08), in: .rect(cornerRadius: 16))
    }

    private var links: some View {
        VStack(spacing: 0) {
            NavigationLink { PlacesView() } label: { row("Lugares para apagar", "mappin.and.ellipse", "\(settings.places.count)") }
            Divider()
            NavigationLink { AlertsView() } label: { row("Avisos y cámara", "bell.fill", "") }
            Divider()
            NavigationLink { PhrasesView() } label: { row("Frases de los avisos", "text.bubble.fill", "") }
            Divider()
            NavigationLink { EventsView() } label: { row("Registro", "list.bullet", "") }
        }
        .background(.white.opacity(0.08), in: .rect(cornerRadius: 16))
        .buttonStyle(.plain)
    }

    private func row(_ title: String, _ icon: String, _ detail: String) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Text(detail).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .padding()
        .contentShape(.rect)
    }
}

func openSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
}

struct AlertsView: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Form {
            Section("Avisarme cuando baje a") {
                ForEach(AppSettings.availableThresholds, id: \.self) { value in
                    Toggle("\(value)%", isOn: Binding(
                        get: { settings.thresholds.contains(value) },
                        set: { on in
                            settings.thresholds.removeAll { $0 == value }
                            if on { settings.thresholds.append(value) }
                        }))
                }
            }
            Section {
                Toggle("Decir los avisos en voz alta", isOn: $settings.speak)
                Toggle("Decir el nivel al conectar", isOn: $settings.announceConnection)
                Button("Permitir notificaciones") { Announcer.shared.requestPermission {} }
                Button("Probar aviso") {
                    Announcer.shared.alert(.level(50), title: "Prueba de aviso", level: 50)
                }
            } header: { Text("Avisos") }
            Section {
                Toggle("Avisar siempre que deje de grabar", isOn: $settings.announceAnyStop)
            } header: { Text("Grabación") } footer: {
                Text("Apagado: avisa solo si se detiene por calor o por la memoria. Encendido: avisa también cuando la detienes tú.")
            }
            Section {
                TextField("Nombre Bluetooth", text: $settings.cameraName).autocorrectionDisabled()
                Toggle("Encender la cámara al iniciar", isOn: $settings.wakeOnStart)
            } header: { Text("Cámara") } footer: {
                Text("Apagado: GoPulse espera a que tú prendas la cámara. Encendido: al tocar Iniciar se conecta aunque esté en reposo, y eso la prende.")
            }
            Section("Estado del widget") {
                Text(SharedStore.isShared
                     ? "El widget puede leer los datos."
                     : "Esta instalación no comparte datos con el widget. La actividad en vivo sí funciona.")
            }
        }
        .navigationTitle("Avisos y cámara")
    }
}

struct EventsView: View {
    @ObservedObject private var monitor = GoProMonitor.shared

    var body: some View {
        List(Array(monitor.events.enumerated()), id: \.offset) { item in
            Text(item.element).font(.footnote.monospaced())
        }
        .overlay { if monitor.events.isEmpty { ContentUnavailableView("Sin eventos", systemImage: "list.bullet") } }
        .navigationTitle("Registro")
        .toolbar { ShareLink(item: monitor.events.joined(separator: "\n")) }
    }
}
