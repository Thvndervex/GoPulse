import Foundation
import CoreLocation

struct Place: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var latitude: Double
    var longitude: Double
    var radius: Double
    var enabled = true

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    var location: CLLocation { .init(latitude: latitude, longitude: longitude) }
}

final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    static let availableThresholds = [50, 30, 20, 10, 5, 1]
    /// Minutos de video restantes en la tarjeta.
    static let memoryThresholds = [120, 60, 30]
    private let d = UserDefaults.standard

    @Published var thresholds: [Int] { didSet { d.set(thresholds, forKey: "thresholds") } }
    @Published var speak: Bool { didSet { d.set(speak, forKey: "speak") } }
    @Published var announceConnection: Bool { didSet { d.set(announceConnection, forKey: "announceConnection") } }
    @Published var wakeOnStart: Bool { didSet { d.set(wakeOnStart, forKey: "wakeOnStart") } }
    /// Espera 30 minutos en vez de 10 cuando la cámara se apaga o se descarga.
    @Published var travelMode: Bool { didSet { d.set(travelMode, forKey: "travelMode") } }
    /// Avisar también cuando la grabación se detiene sin calor ni problema de memoria (por ejemplo, con el botón).
    @Published var announceAnyStop: Bool { didSet { d.set(announceAnyStop, forKey: "announceAnyStop") } }
    @Published var cameraName: String {
        didSet {
            d.set(cameraName, forKey: "cameraName")
            if cameraName != oldValue { peripheralID = nil }
        }
    }
    /// Solo guarda las frases que cambiaste; el resto usa el texto original.
    @Published var phrases: [String: String] { didSet { d.set(phrases, forKey: "phrases") } }
    @Published var places: [Place] {
        didSet { if let data = try? JSONEncoder().encode(places) { d.set(data, forKey: "places") } }
    }
    var peripheralID: UUID? {
        get { d.string(forKey: "peripheralID").flatMap { UUID(uuidString: $0) } }
        set { d.set(newValue?.uuidString, forKey: "peripheralID") }
    }

    private init() {
        thresholds = d.array(forKey: "thresholds") as? [Int] ?? [50, 1]
        speak = d.object(forKey: "speak") as? Bool ?? true
        announceConnection = d.object(forKey: "announceConnection") as? Bool ?? true
        wakeOnStart = d.bool(forKey: "wakeOnStart")
        travelMode = d.bool(forKey: "travelMode")
        announceAnyStop = d.bool(forKey: "announceAnyStop")
        cameraName = d.string(forKey: "cameraName") ?? "GoPro 7879"
        phrases = d.dictionary(forKey: "phrases") as? [String: String] ?? [:]
        places = d.data(forKey: "places").flatMap { try? JSONDecoder().decode([Place].self, from: $0) } ?? []
    }
}
