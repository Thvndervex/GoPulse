import AppIntents

// LiveActivityIntent hace que iOS los ejecute dentro de la app, incluso con la pantalla bloqueada.
struct StartMonitoringIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Iniciar vigilancia"
    static var description = IntentDescription("Empieza a leer la batería de la GoPro cada 60 segundos.")

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        #if GOPULSE_APP
        let text = try await MonitorCommands.start()
        return .result(dialog: IntentDialog(stringLiteral: text))
        #else
        return .result(dialog: IntentDialog(stringLiteral: "Iniciando"))
        #endif
    }
}

struct StopMonitoringIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Finalizar vigilancia"
    static var description = IntentDescription("Deja de leer la batería y suelta el Bluetooth de la GoPro.")

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        #if GOPULSE_APP
        let text = await MonitorCommands.stop()
        return .result(dialog: IntentDialog(stringLiteral: text))
        #else
        return .result(dialog: IntentDialog(stringLiteral: "Finalizando"))
        #endif
    }
}
