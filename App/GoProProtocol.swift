import CoreBluetooth

/// Protocolo público Open GoPro (Bluetooth LE).
enum GoPro {
    static let service = CBUUID(string: "FEA6")
    static let managementService = CBUUID(string: "B5F90090-AA8D-11E3-9046-0002A5D5C51B")
    static let managementWrite = CBUUID(string: "B5F90091-AA8D-11E3-9046-0002A5D5C51B")
    static let query = CBUUID(string: "B5F90076-AA8D-11E3-9046-0002A5D5C51B")
    static let queryResponse = CBUUID(string: "B5F90077-AA8D-11E3-9046-0002A5D5C51B")

    static let batteryStatusID: UInt8 = 70
    static let readBattery = Data([0x02, 0x13, batteryStatusID])
    static let subscribeBattery = Data([0x02, 0x53, batteryStatusID])

    // Grabación, calor y memoria van en consultas aparte: si fallaran, la batería sigue igual.
    static let overheatingID: UInt8 = 6
    static let recordingID: UInt8 = 10
    static let storageID: UInt8 = 33
    static let remainingVideoID: UInt8 = 35
    static let readRecording = Data([0x05, 0x13, overheatingID, recordingID, storageID, remainingVideoID])
    static let subscribeRecording = Data([0x04, 0x53, overheatingID, recordingID, storageID])

    /// Avisa a la cámara que el emparejamiento terminó, para que salga de esa pantalla.
    static let pairingFinished: Data = {
        let name = Array("GoPulse".utf8)
        let body: [UInt8] = [0x03, 0x01, 0x08, 0x01, 0x12, UInt8(name.count)] + name
        return Data([UInt8(body.count)] + body)
    }()

    /// Lee del anuncio si la cámara está despierta, SIN conectarse. nil = no se sabe.
    static func isAwake(_ advertisement: [String: Any]) -> Bool? {
        guard let data = advertisement[CBAdvertisementDataManufacturerDataKey] as? Data else { return nil }
        let bytes = [UInt8](data)
        guard bytes.count >= 4, bytes[0] == 0xF2, bytes[1] == 0x02, bytes[2] == 2 else { return nil }
        return bytes[3] & 0x01 == 1
    }

    /// Últimos cuatro dígitos de la serie incluidos en el anuncio.
    static func serialSuffix(_ advertisement: [String: Any]) -> String? {
        guard let services = advertisement[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data],
              let data = services[service], data.count >= 4 else { return nil }
        return String(bytes: data.suffix(4), encoding: .ascii)
    }

    /// Todos los valores numéricos de una respuesta, por identificador.
    static func statuses(in payload: [UInt8]) -> [UInt8: Int] {
        guard payload.count >= 2, [0x13, 0x53, 0x93].contains(payload[0]), payload[1] == 0 else { return [:] }
        var result: [UInt8: Int] = [:]
        var i = 2
        while i + 1 < payload.count {
            let id = payload[i], length = Int(payload[i + 1])
            guard i + 2 + length <= payload.count else { break }
            if (1...4).contains(length) {
                result[id] = payload[(i + 2)..<(i + 2 + length)].reduce(0) { ($0 << 8) | Int($1) }
            }
            i += 2 + length
        }
        return result
    }

    /// Respuesta: [consulta, estado, (id, longitud, valor)...]
    static func batteryLevel(in payload: [UInt8]) -> Int? {
        guard payload.count >= 2, [0x13, 0x53, 0x93].contains(payload[0]), payload[1] == 0 else { return nil }
        var i = 2
        while i + 1 < payload.count {
            let id = payload[i], length = Int(payload[i + 1])
            guard i + 2 + length <= payload.count else { return nil }
            if id == batteryStatusID, length >= 1 {
                let value = payload[(i + 2)..<(i + 2 + length)].reduce(0) { ($0 << 8) | Int($1) }
                return (0...100).contains(value) ? value : nil
            }
            i += 2 + length
        }
        return nil
    }
}

/// Une los paquetes Bluetooth en un mensaje completo.
struct PacketAssembler {
    private var buffer: [UInt8] = []
    private var expected = 0

    mutating func reset() { buffer = []; expected = 0 }

    mutating func add(_ data: Data) -> [UInt8]? {
        let bytes = [UInt8](data)
        guard let first = bytes.first else { return nil }
        if first & 0x80 != 0 {
            guard expected > 0 else { return nil }
            buffer += bytes.dropFirst()
        } else {
            let header: Int
            switch (first >> 5) & 0x03 {
            case 0:
                expected = Int(first & 0x1F); header = 1
            case 1:
                guard bytes.count >= 2 else { return nil }
                expected = (Int(first & 0x1F) << 8) | Int(bytes[1]); header = 2
            case 2:
                guard bytes.count >= 3 else { return nil }
                expected = (Int(bytes[1]) << 8) | Int(bytes[2]); header = 3
            default:
                return nil
            }
            buffer = Array(bytes.dropFirst(header))
        }
        guard expected > 0, buffer.count >= expected else { return nil }
        let message = Array(buffer.prefix(expected))
        reset()
        return message
    }
}

/// Decide cuándo avisar: una vez por nivel; se rearma si cambias la batería.
struct ThresholdTracker {
    private var fired: Set<Int> = []

    mutating func reset() { fired = [] }

    mutating func crossed(level: Int, thresholds: [Int], rearm: Int = 5) -> Int? {
        for t in thresholds where level >= t + rearm { fired.remove(t) }
        let new = thresholds.filter { level <= $0 && !fired.contains($0) }
        fired.formUnion(new)
        return new.min()
    }
}
