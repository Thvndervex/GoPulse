import SwiftUI

/// Cada aviso que se puede decir en voz alta. El texto admite {bateria} y {lugar}.
enum AlertKind: Hashable, Identifiable {
    case level(Int), off, depleted, lost, arrived, connected

    static let all: [AlertKind] =
        AppSettings.availableThresholds.map { AlertKind.level($0) } + [.off, .depleted, .lost, .arrived, .connected]

    var id: String {
        switch self {
        case .level(let value): return "level\(value)"
        case .off: return "off"
        case .depleted: return "depleted"
        case .lost: return "lost"
        case .arrived: return "arrived"
        case .connected: return "connected"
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
        }
    }

    var sampleLevel: Int {
        switch self {
        case .level(let value): return value
        case .depleted: return 1
        default: return 64
        }
    }

    func text(level: Int?, place: String = "") -> String {
        let custom = AppSettings.shared.phrases[id] ?? ""
        let template = custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? defaultPhrase : custom
        let battery = level.map { "\($0)%" } ?? "un nivel desconocido"
        // Se aceptan mayúsculas y tilde: {Batería} también funciona.
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return template
            .replacingOccurrences(of: "{bateria}", with: battery, options: options)
            .replacingOccurrences(of: "{lugar}", with: place, options: options)
    }
}

struct PhrasesView: View {
    @ObservedObject private var settings = AppSettings.shared
    @FocusState private var focused: String?

    var body: some View {
        Form {
            Section {
                Text("Escribe {bateria} donde quieras oír el porcentaje y {lugar} donde quieras oír el nombre del sitio.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(AlertKind.all) { kind in
                Section(kind.name) {
                    TextField(kind.defaultPhrase, text: binding(kind), axis: .vertical)
                        .focused($focused, equals: kind.id)
                    HStack {
                        Button("Escuchar", systemImage: "speaker.wave.2.fill") {
                            focused = nil
                            Announcer.shared.say(kind.text(level: kind.sampleLevel, place: "Casa"))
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
                Button("{bateria}") { insert("{bateria}") }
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
