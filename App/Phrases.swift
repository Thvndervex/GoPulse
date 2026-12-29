import SwiftUI

/// Cada aviso que se puede decir en voz alta. El texto admite {bateria}, {memoria} y {lugar}.
enum AlertKind: Hashable, Identifiable {
    case level(Int), off, depleted, lost, arrived, connected
    case memory(Int), stoppedHeat, stoppedMemory, stopped

    static let all: [AlertKind] = {
        var kinds: [AlertKind] = []
        for value in AppSettings.availableThresholds { kinds.append(.level(value)) }
        kinds.append(contentsOf: [.off, .depleted, .lost, .arrived, .connected])
        for minutes in AppSettings.memoryThresholds { kinds.append(.memory(minutes)) }
        kinds.append(contentsOf: [.stoppedHeat, .stoppedMemory, .stopped])
        return kinds
    }()

    var id: String {
        switch self {
        case .level(let value): return "level\(value)"
        case .off: return "off"
        case .depleted: return "depleted"
        case .lost: return "lost"
        case .arrived: return "arrived"
        case .connected: return "connected"
        case .memory(let minutes): return "memory\(minutes)"
        case .stoppedHeat: return "stoppedHeat"
        case .stoppedMemory: return "stoppedMemory"
        case .stopped: return "stopped"
        }
    }

    var name: String {
        switch self {
        case .level(let value): return "Al llegar a \(value)%"
        case .off: return "Se apagó con batería"
        case .depleted: return "Se descargó"
        case .lost: return "Dejó de responder"
        case .arrived: return "Llegada a un lugar"
        case .connected: return "Cámara conectada"
        case .memory(let minutes): return "Memoria: \(Self.spoken(minutes: minutes))"
        case .stoppedHeat: return "Dejó de grabar por calor"
        case .stoppedMemory: return "Dejó de grabar por memoria llena"
        case .stopped: return "Dejó de grabar por otra causa"
        }
    }

    var defaultPhrase: String {
        switch self {
        case .level(1): return "La GoPro va en {bateria}. Está a punto de apagarse."
        case .level: return "La batería de la GoPro va en {bateria}."
        case .off: return "La GoPro se apagó. Le quedaba {bateria} de batería."
        case .depleted: return "La GoPro se descargó. Último nivel: {bateria}."
        case .lost: return "La GoPro dejó de responder. Última batería: {bateria}. Revisa si sigue encendida."
        case .arrived: return "Llegaste a {lugar}. Apaga la GoPro. Le queda {bateria}."
        case .connected: return "GoPro conectada. Batería: {bateria}."
        case .memory(120): return "Te quedan {memoria} de memoria."
        case .memory: return "Te queda {memoria} de memoria."
        case .stoppedHeat: return "La GoPro dejó de grabar por calor."
        case .stoppedMemory: return "La GoPro dejó de grabar. La memoria está llena."
        case .stopped: return "La GoPro dejó de grabar."
        }
    }

    /// Token propio de este aviso, para el botón del teclado.
    var token: String {
        if case .memory = self { return "{memoria}" }
        return "{bateria}"
    }

    var sampleMinutes: Int? {
        if case .memory(let minutes) = self { return minutes }
        return nil
    }

    /// 120 -> "dos horas", 60 -> "una hora", 30 -> "media hora", 100 -> "una hora y 40 minutos".
    static func spoken(minutes: Int) -> String {
        if minutes < 1 { return "menos de un minuto" }
        if minutes == 1 { return "un minuto" }
        let m = minutes >= 10 ? Int((Double(minutes) / 5).rounded()) * 5 : minutes
        let hours = m / 60, rest = m % 60
        if hours == 0 { return rest == 30 ? "media hora" : "\(rest) minutos" }
        let h = hours == 1 ? "una hora" : hours == 2 ? "dos horas" : "\(hours) horas"
        if rest == 0 { return h }
        return rest == 30 ? "\(h) y media" : "\(h) y \(rest) minutos"
    }

    var sampleLevel: Int {
        switch self {
        case .level(let value): return value
        case .depleted: return 1
        default: return 64
        }
    }

    func text(level: Int?, place: String = "", memoryMinutes: Int? = nil) -> String {
        let custom = AppSettings.shared.phrases[id] ?? ""
        let template = custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? defaultPhrase : custom
        let battery = level.map { "\($0)%" } ?? "un nivel desconocido"
        let memory = memoryMinutes.map { Self.spoken(minutes: $0) } ?? "un tiempo desconocido"
        // Concordancia: "te queda una hora", "te quedan 45 minutos".
        let singular = ["una hora", "media hora", "un minuto", "menos de", "un tiempo"].contains { memory.hasPrefix($0) }
        let verb = singular ? "queda" : "quedan"
        // Se aceptan mayúsculas y tilde: {Batería} también funciona.
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return template
            .replacingOccurrences(of: "{bateria}", with: battery, options: options)
            .replacingOccurrences(of: "quedan {memoria}", with: "\(verb) \(memory)", options: options)
            .replacingOccurrences(of: "queda {memoria}", with: "\(verb) \(memory)", options: options)
            .replacingOccurrences(of: "{memoria}", with: memory, options: options)
            .replacingOccurrences(of: "{lugar}", with: place, options: options)
    }
}

struct PhrasesView: View {
    @ObservedObject private var settings = AppSettings.shared
    @FocusState private var focused: String?

    var body: some View {
        Form {
            Section {
                Text("Escribe {bateria} donde quieras oír el porcentaje, {memoria} para el tiempo de video que cabe (solo en los avisos de memoria) y {lugar} para el nombre del sitio.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(AlertKind.all) { kind in
                Section(kind.name) {
                    TextField(kind.defaultPhrase, text: binding(kind), axis: .vertical)
                        .focused($focused, equals: kind.id)
                    HStack {
                        Button("Escuchar", systemImage: "speaker.wave.2.fill") {
                            focused = nil
                            Announcer.shared.say(kind.text(level: kind.sampleLevel, place: "Casa",
                                                         memoryMinutes: kind.sampleMinutes))
                        }
                        Spacer()
                        if settings.phrases[kind.id] != nil {
                            Button("Restaurar") {
                                focused = nil
                                settings.phrases[kind.id] = nil
                            }
                        }
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .navigationTitle("Frases")
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                let token = AlertKind.all.first { $0.id == focused }?.token ?? "{bateria}"
                Button(token) { insert(token) }
                if focused == AlertKind.arrived.id { Button("{lugar}") { insert("{lugar}") } }
                Spacer()
                Button("Listo") { focused = nil }
            }
        }
    }

    private func binding(_ kind: AlertKind) -> Binding<String> {
        Binding(
            get: { settings.phrases[kind.id] ?? kind.defaultPhrase },
            set: { settings.phrases[kind.id] = $0 == kind.defaultPhrase ? nil : $0 })
    }

    private func insert(_ token: String) {
        guard let kind = AlertKind.all.first(where: { $0.id == focused }) else { return }
        let field = binding(kind)
        let current = field.wrappedValue
        field.wrappedValue = current.isEmpty || current.hasSuffix(" ") ? current + token : current + " " + token
    }
}
