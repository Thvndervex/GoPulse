import AppIntents
import CoreBluetooth
import Foundation

struct GoPulseError: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

@MainActor
enum MonitorCommands {
    static func start() async throws -> String {
        guard CBManager.authorization == .allowedAlways else {
            throw GoPulseError(message: "Abre GoPulse y permite el Bluetooth antes de usar Siri.")
        }
        let monitor = GoProMonitor.shared
        if monitor.isRunning { return "La vigilancia ya está activa. \(describe(monitor.snapshot))" }
        monitor.quietConnection = true
        defer { monitor.quietConnection = false }
        monitor.start()
        for _ in 0..<28 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            switch monitor.snapshot.phase {
            case .connected, .cameraOff, .bluetoothOff, .stopped: return describe(monitor.snapshot)
            default: continue
            }
        }
        return "Vigilancia iniciada. Sigo buscando la GoPro."
    }

    static func stop() -> String {
        guard GoProMonitor.shared.isRunning else { return "La vigilancia ya estaba detenida." }
        GoProMonitor.shared.stop()
        return "Vigilancia finalizada."
    }

    static func describe(_ s: CameraSnapshot) -> String {
        switch s.phase {
        case .connected: return "La GoPro tiene \(s.levelText) de batería."
        case .cameraOff where s.level == nil:
            return "La GoPro está apagada. No la voy a encender; empiezo a leer cuando la prendas."
        case .cameraOff: return "La GoPro está apagada. Último nivel: \(s.levelText)."
        case .stopped, .lost, .verifying:
            guard let level = s.level, let date = s.updatedAt else { return "\(s.phase.label)." }
            let minutes = Int(Date().timeIntervalSince(date) / 60)
            return "\(s.phase.label). La última lectura fue \(level)%, hace \(minutes) minutos."
        default: return "\(s.phase.label)."
        }
    }
}

/// Entrega el número a Atajos. Solo lee el dato guardado; nunca toca el Bluetooth.
struct GetBatteryIntent: AppIntent {
    static var title: LocalizedStringResource = "Obtener batería de la GoPro"
    static var description = IntentDescription("Devuelve el último porcentaje leído, sin conectarse a la cámara.")

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let (snapshot, text) = await MainActor.run {
            (GoProMonitor.shared.snapshot, MonitorCommands.describe(GoProMonitor.shared.snapshot))
        }
        guard let level = snapshot.level else {
            throw GoPulseError(message: "Todavía no hay ninguna lectura. Inicia GoPulse primero.")
        }
        return .result(value: level, dialog: IntentDialog(stringLiteral: text))
    }
}

struct AddPlaceHereIntent: AppIntent {
    static var title: LocalizedStringResource = "Recordar apagar aquí"
    static var description = IntentDescription("Guarda tu ubicación actual para recordarte apagar la GoPro al llegar.")

    @Parameter(title: "Nombre del lugar", requestValueDialog: "¿Cómo se llama este lugar?")
    var name: String

    @Parameter(title: "Radio en metros", default: 200)
    var radius: Int

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let here = await RideLocation.currentLocation() else {
            throw GoPulseError(message: "No pude obtener tu ubicación. Revisa el permiso en Ajustes.")
        }
        let place = Place(name: name, latitude: here.coordinate.latitude, longitude: here.coordinate.longitude,
                          radius: Double(min(max(radius, 100), 2000)))
        await MainActor.run { AppSettings.shared.places.append(place) }
        return .result(dialog: IntentDialog(stringLiteral: "Listo. Te recordaré apagar la GoPro al llegar a \(place.name)."))
    }
}

struct GoPulseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartMonitoringIntent(),
                    phrases: ["Inicia \(.applicationName)", "Iniciar \(.applicationName)", "Activa \(.applicationName)"],
                    shortTitle: "Iniciar", systemImageName: "play.fill")
        AppShortcut(intent: StopMonitoringIntent(),
                    phrases: ["Finaliza \(.applicationName)", "Finalizar \(.applicationName)", "Detén \(.applicationName)"],
                    shortTitle: "Finalizar", systemImageName: "stop.fill")
        AppShortcut(intent: GetBatteryIntent(),
                    phrases: ["Batería de \(.applicationName)", "Cómo va \(.applicationName)"],
                    shortTitle: "Batería", systemImageName: "battery.50")
        AppShortcut(intent: AddPlaceHereIntent(),
                    phrases: ["Recordar apagar \(.applicationName) aquí", "Guarda este lugar en \(.applicationName)"],
                    shortTitle: "Recordar aquí", systemImageName: "mappin.and.ellipse")
    }
}
