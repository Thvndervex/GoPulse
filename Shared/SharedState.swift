import Foundation

enum Phase: String, Codable, Hashable {
    case stopped, bluetoothOff, searching, connecting, connected, verifying, cameraOff, lost

    var label: String {
        switch self {
        case .stopped: return "Detenido"
        case .bluetoothOff: return "Bluetooth no disponible"
        case .searching: return "Buscando la GoPro"
        case .connecting: return "Conectando"
        case .connected: return "Conectada"
        case .verifying: return "Verificando si se apagó"
        case .cameraOff: return "GoPro apagada"
        case .lost: return "Sin señal de la GoPro"
        }
    }
    var isActive: Bool { self != .stopped }
}

struct CameraSnapshot: Codable, Hashable {
    var phase: Phase = .stopped
    var level: Int?
    var updatedAt: Date?

    var levelText: String { level.map { "\($0)%" } ?? "--" }
}

/// Datos compartidos entre la app y el widget.
enum SharedStore {
    private static let key = "snapshot"
    private static let fallbackGroup = "group.com.gopulse.bateria"

    /// Las herramientas de instalación renombran el grupo al firmar, así que se busca el nombre real.
    static let groupID: String? = {
        var candidates: [String] = []
        if let alt = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            candidates += alt
        }
        candidates += groupsInProvisioningProfile()
        candidates.append(fallbackGroup)
        return candidates.first {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }
    }()

    static var isShared: Bool { groupID != nil }

    private static let defaults: UserDefaults = {
        if let groupID, let shared = UserDefaults(suiteName: groupID) { return shared }
        return .standard
    }()

    private static func groupsInProvisioningProfile() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                from: data.subdata(in: start.lowerBound..<end.upperBound), options: [], format: nil),
              let root = plist as? [String: Any],
              let entitlements = root["Entitlements"] as? [String: Any]
        else { return [] }
        return entitlements["com.apple.security.application-groups"] as? [String] ?? []
    }

    static func load() -> CameraSnapshot {
        guard let data = defaults.data(forKey: key),
              let value = try? JSONDecoder().decode(CameraSnapshot.self, from: data)
        else { return CameraSnapshot() }
        return value
    }

    static func save(_ snapshot: CameraSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) { defaults.set(data, forKey: key) }
    }
}
