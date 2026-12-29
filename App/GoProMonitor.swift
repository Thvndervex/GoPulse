import CoreBluetooth
import Foundation
import WidgetKit

/// Toda la clase trabaja en el hilo principal.
///
/// Regla de seguridad: conectarse a una GoPro en reposo la enciende. Por eso primero solo se ESCUCHA su
/// anuncio, y la conexión ocurre únicamente si el anuncio dice que ya está despierta.
final class GoProMonitor: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = GoProMonitor()

    static let interval: TimeInterval = 60
    private let scanWindow: TimeInterval = 8
    private let verificationDelay: TimeInterval = 20
    private let verificationAttempts = 3
    private let idleLimit: TimeInterval = 60 * 60
    /// Espera por si cambias la batería, después de que la cámara se apagó o se descargó.
    private var waitLimit: TimeInterval { settings.travelMode ? 30 * 60 : 10 * 60 }

    @Published private(set) var snapshot = CameraSnapshot()
    @Published private(set) var hint: String?
    @Published private(set) var events: [String] = []

    /// Siri ya responde al iniciar; evita decir lo mismo dos veces.
    var quietConnection = false
    var isRunning: Bool { snapshot.phase.isActive }

    private let settings = AppSettings.shared
    private let liveActivity = LiveActivityController()
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var queryCharacteristic: CBCharacteristic?
    private var assembler = PacketAssembler()
    private var tracker = ThresholdTracker()
    private var timer: Timer?
    private var step = 0
    private var attempt = 0
    private var sawSleeping = false
    private var unanswered = 0
    private var hasConnected = false
    private var lastContact = Date()
    private var lastWidgetReload = Date.distantPast

    private var memoryTracker = ThresholdTracker()
    private var recording: Bool?
    private var pendingStop = false
    private var storage: Int?
    private var remainingSeconds: Int?
    private var lastOverheat = Date.distantPast
    private var overheating = false

    private override init() {
        super.init()
        // Proceso nuevo = no hay vigilancia en curso. Conserva solo la última lectura.
        snapshot = SharedStore.load()
        snapshot.phase = .stopped
        SharedStore.save(snapshot)
        liveActivity.endAll()
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Inicio y fin

    func start() {
        guard !isRunning else { return }
        log("Vigilancia iniciada")
        tracker.reset()
        memoryTracker.reset()
        recording = nil
        pendingStop = false
        storage = nil
        remainingSeconds = nil
        overheating = false
        lastOverheat = .distantPast
        hasConnected = false
        lastContact = Date()
        hint = nil
        snapshot = CameraSnapshot(phase: .searching)
        liveActivity.start(snapshot, cameraName: settings.cameraName)
        RideLocation.shared.start()
        publish()

        let t = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        if let central {
            handleState(central)
        } else {
            central = CBCentralManager(delegate: self, queue: .main)
        }
    }

    func stop() {
        guard isRunning else { return }
        log("Vigilancia finalizada")
        pendingStop = false
        step += 1
        timer?.invalidate()
        timer = nil
        dropConnection()
        if central?.state == .poweredOn { central?.stopScan() }
        central = nil
        RideLocation.shared.stop()
        hint = nil
        setPhase(.stopped)
        liveActivity.endAll()
    }

    private func tick() {
        let waitingAfterUse = hasConnected && snapshot.phase != .bluetoothOff
        let limit = waitingAfterUse ? waitLimit : idleLimit
        if Date().timeIntervalSince(lastContact) > limit {
            log("\(Int(limit / 60)) minutos sin contacto con la cámara")
            stop()
            return
        }
        switch snapshot.phase {
        case .connected:
            requestBattery()
            requestRecording()
        case .searching, .cameraOff, .lost: listen()
        default: break
        }
        if isRunning { liveActivity.update(snapshot) }
    }

    /// Ejecuta algo después, salvo que el estado haya cambiado mientras tanto.
    private func after(_ seconds: TimeInterval, _ action: @escaping () -> Void) {
        let current = step
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.isRunning, self.step == current else { return }
            action()
        }
    }

    // MARK: Escuchar sin conectarse

    private func listen() {
        guard let central, central.state == .poweredOn else { return }
        step += 1
        sawSleeping = false

        // Si otra app (Quik) ya está conectada, la cámara está encendida y no se anuncia.
        let linked = central.retrieveConnectedPeripherals(withServices: [GoPro.service])
        if let p = linked.first(where: { matches($0, advertisement: [:]) }) {
            connect(p)
            return
        }
        central.scanForPeripherals(withServices: [GoPro.service],
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        after(scanWindow) { [weak self] in self?.listenEnded() }
    }

    private func matches(_ p: CBPeripheral, advertisement: [String: Any]) -> Bool {
        if p.identifier == settings.peripheralID { return true }
        let wanted = settings.cameraName.trimmingCharacters(in: .whitespaces)
        let name = advertisement[CBAdvertisementDataLocalNameKey] as? String ?? p.name
        if let name, name.caseInsensitiveCompare(wanted) == .orderedSame { return true }
        if let suffix = GoPro.serialSuffix(advertisement), wanted.hasSuffix(suffix) { return true }
        return false
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard isRunning, c === central, peripheral == nil, matches(p, advertisement: advertisementData) else { return }
        let awake = GoPro.isAwake(advertisementData)
        // "Encender al iniciar" solo vale antes de la primera conexión; nunca la vuelve a encender después.
        if awake == true || (settings.wakeOnStart && !hasConnected) {
            connect(p)
        } else {
            sawSleeping = true
            if awake == false {
                step += 1
                c.stopScan()
                cameraIsOff()
            }
        }
    }

    private func listenEnded() {
        step += 1
        central?.stopScan()
        if sawSleeping {
            cameraIsOff()
        } else if snapshot.phase == .verifying {
            attempt += 1
            log("Intento \(attempt) de \(verificationAttempts): sin señal")
            if attempt >= verificationAttempts {
                cameraIsGone()
            } else {
                after(4) { [weak self] in self?.listen() }
            }
        } else if snapshot.phase == .cameraOff {
            setPhase(.lost)
        }
    }

    // MARK: Conclusiones

    private func cameraIsOff() {
        let previous = snapshot.phase
        guard previous != .cameraOff else { return }
        setPhase(.cameraOff)
        recording = nil
        log("La cámara se anuncia en reposo")
        guard previous == .verifying else { return }
        if let level = snapshot.level, level <= 5 {
            Announcer.shared.alert(.depleted, title: "GoPro descargada", level: level)
        } else {
            Announcer.shared.alert(.off, title: "GoPro apagada", level: snapshot.level)
        }
    }

    private func cameraIsGone() {
        setPhase(.lost)
        recording = nil
        if let level = snapshot.level, level <= 5 {
            Announcer.shared.alert(.depleted, title: "GoPro descargada", level: level)
        } else {
            Announcer.shared.alert(.lost, title: "GoPro sin señal", level: snapshot.level)
        }
    }

    private func beginVerification() {
        guard isRunning else { return }
        step += 1
        guard snapshot.level != nil else {
            setPhase(.searching)
            return
        }
        log("Conexión perdida; verifico en 20 segundos")
        attempt = 0
        setPhase(.verifying)
        after(verificationDelay) { [weak self] in self?.listen() }
    }

    // MARK: Conexión

    private func connect(_ p: CBPeripheral) {
        step += 1
        central?.stopScan()
        peripheral = p
        p.delegate = self
        if snapshot.phase != .verifying { setPhase(.connecting) }
        central?.connect(p)
        after(30) { [weak self] in
            guard let self else { return }
            self.log("La cámara no respondió a tiempo")
            self.hint = "Si es la primera vez, pon la cámara en modo de emparejamiento y acepta el aviso del iPhone."
            self.connectionFailed()
        }
    }

    private func connectionFailed() {
        let wasVerifying = snapshot.phase == .verifying
        dropConnection()
        step += 1
        if wasVerifying { listenEnded() } else { setPhase(.searching) }
    }

    /// Cancela también conexiones pendientes, para que la cámara no se encienda sola más tarde.
    private func dropConnection() {
        // Si se apagó justo después de dejar de grabar, no se pierde el aviso.
        if pendingStop { evaluateStop() }
        if let peripheral, central?.state == .poweredOn { central?.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        queryCharacteristic = nil
        assembler.reset()
        unanswered = 0
    }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        guard c === central else { return }
        handleState(c)
    }

    private func handleState(_ c: CBCentralManager) {
        guard isRunning else { return }
        switch c.state {
        case .poweredOn:
            hint = nil
            setPhase(.searching)
            listen()
        case .unknown, .resetting:
            break
        default:
            step += 1
            peripheral = nil
            queryCharacteristic = nil
            hint = c.state == .unauthorized
                ? "Permite Bluetooth para GoPulse en Ajustes."
                : "Enciende el Bluetooth del iPhone."
            setPhase(.bluetoothOff)
        }
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        guard p === peripheral else {
            c.cancelPeripheralConnection(p)
            return
        }
        p.discoverServices([GoPro.service, GoPro.managementService])
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        guard p === peripheral else { return }
        log("No se pudo conectar: \(error?.localizedDescription ?? "sin detalle")")
        if (error as? CBError)?.code == .peerRemovedPairingInformation {
            hint = "La cámara olvidó este iPhone. En Ajustes, Bluetooth, omite el dispositivo GoPro y empareja de nuevo."
        }
        connectionFailed()
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard p === peripheral else { return }
        dropConnection()
        beginVerification()
    }

    // MARK: Lectura de batería

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard p === peripheral else { return }
        for service in p.services ?? [] {
            let wanted = service.uuid == GoPro.service ? [GoPro.query, GoPro.queryResponse] : [GoPro.managementWrite]
            p.discoverCharacteristics(wanted, for: service)
        }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard p === peripheral else { return }
        for characteristic in service.characteristics ?? [] {
            switch characteristic.uuid {
            case GoPro.query:
                queryCharacteristic = characteristic
            case GoPro.queryResponse:
                p.setNotifyValue(true, for: characteristic)
            case GoPro.managementWrite where settings.peripheralID != p.identifier:
                p.writeValue(GoPro.pairingFinished, for: characteristic, type: .withResponse)
            default:
                break
            }
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard p === peripheral, characteristic.uuid == GoPro.queryResponse else { return }
        if let error {
            log("Suscripción rechazada: \(error.localizedDescription)")
            hint = "Pon la GoPro en modo de emparejamiento y acepta el aviso del iPhone."
            return
        }
        requestBattery()
        if let queryCharacteristic {
            // La cámara avisa además cada cambio, aunque iOS retrase el temporizador.
            p.writeValue(GoPro.subscribeBattery, for: queryCharacteristic, type: .withResponse)
            requestRecording()
            p.writeValue(GoPro.subscribeRecording, for: queryCharacteristic, type: .withResponse)
        }
    }

    private func requestBattery() {
        guard let peripheral, let queryCharacteristic else { return }
        if unanswered >= 2 {
            log("La cámara dejó de contestar")
            dropConnection()
            beginVerification()
            return
        }
        unanswered += 1
        peripheral.writeValue(GoPro.readBattery, for: queryCharacteristic, type: .withResponse)
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard p === peripheral, characteristic.uuid == GoPro.queryResponse, let data = characteristic.value,
              let message = assembler.add(data) else { return }
        if let level = GoPro.batteryLevel(in: message) { received(level, from: p) }
        receivedRecording(GoPro.statuses(in: message))
    }

    private func received(_ level: Int, from p: CBPeripheral) {
        guard isRunning else { return }
        unanswered = 0
        lastContact = Date()
        hint = nil
        let firstReading = snapshot.phase != .connected
        if level != snapshot.level || firstReading { log("Batería: \(level)%") }
        snapshot.level = level
        snapshot.updatedAt = Date()
        if firstReading {
            step += 1
            hasConnected = true
            settings.peripheralID = p.identifier
            setPhase(.connected)
        } else {
            publish()
        }

        if let threshold = tracker.crossed(level: level, thresholds: settings.thresholds) {
            Announcer.shared.alert(.level(threshold), title: "Batería de la GoPro: \(level)%", level: level)
        } else if firstReading, settings.announceConnection, settings.speak, !quietConnection {
            Announcer.shared.say(AlertKind.connected.text(level: level))
        }
    }

    // MARK: Grabación, calor y memoria

    private func requestRecording() {
        guard let peripheral, let queryCharacteristic else { return }
        peripheral.writeValue(GoPro.readRecording, for: queryCharacteristic, type: .withResponse)
    }

    private func receivedRecording(_ values: [UInt8: Int]) {
        guard isRunning else { return }
        if let value = values[GoPro.overheatingID] {
            let hot = value != 0
            if hot != overheating { log(hot ? "La cámara reporta calor" : "La cámara ya no reporta calor") }
            overheating = hot
            if hot { lastOverheat = Date() }
        }
        if let value = values[GoPro.storageID] {
            if value != storage { log("Estado de la tarjeta: \(value)") }
            storage = value
        }
        if let seconds = values[GoPro.remainingVideoID] {
            if remainingSeconds == nil { log("Memoria: \(seconds / 60) min de video") }
            remainingSeconds = seconds
            checkMemory(seconds)
        }
        if let value = values[GoPro.recordingID] {
            let now = value != 0
            if recording == true, !now {
                log("La grabación se detuvo")
                pendingStop = true
                // El motivo puede llegar un instante después: vuelve a preguntar y decide en 4 segundos.
                requestRecording()
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                    guard let self, self.pendingStop, self.isRunning else { return }
                    self.evaluateStop()
                }
            } else if now {
                pendingStop = false
                if recording != true { log("Grabando") }
            }
            recording = now
        }
    }

    private func checkMemory(_ seconds: Int) {
        guard seconds > 0, storage == nil || storage == 0 else { return }
        let minutes = (seconds + 59) / 60
        guard let threshold = memoryTracker.crossed(level: minutes, thresholds: AppSettings.memoryThresholds,
                                                    rearm: 20) else { return }
        log("Aviso de memoria: \(minutes) min")
        Announcer.shared.alert(.memory(threshold), title: "Memoria de la GoPro", level: snapshot.level,
                               memoryMinutes: minutes)
    }

    private func evaluateStop() {
        pendingStop = false
        let full = storage == 1 || (remainingSeconds ?? .max) <= 10
        let hot = overheating || Date().timeIntervalSince(lastOverheat) < 60
        let cardError = storage == 2 || storage == 3
        let kind: AlertKind
        if full {
            kind = .stoppedMemory
        } else if hot {
            kind = .stoppedHeat
        } else if cardError || settings.announceAnyStop {
            kind = .stopped
        } else {
            log("Sin calor ni problema de memoria: no se avisa")
            return
        }
        Announcer.shared.alert(kind, title: "La GoPro dejó de grabar", level: snapshot.level)
    }

    // MARK: Lugares

    func arrived(at place: Place) {
        guard isRunning else { return }
        log("Llegada a \(place.name)")
        guard ![Phase.cameraOff, .lost].contains(snapshot.phase) else { return }
        Announcer.shared.alert(.arrived, title: "Llegaste a \(place.name)", level: snapshot.level, place: place.name)
    }

    // MARK: Publicar estado

    private func setPhase(_ phase: Phase) {
        snapshot.phase = phase
        publish()
    }

    private func publish() {
        let previous = SharedStore.load()
        SharedStore.save(snapshot)
        if isRunning { liveActivity.update(snapshot) }
        let changed = previous.phase != snapshot.phase || previous.level != snapshot.level
        if changed || Date().timeIntervalSince(lastWidgetReload) > 240 {
            lastWidgetReload = Date()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func log(_ text: String) {
        let time = Date().formatted(date: .omitted, time: .standard)
        events.insert("\(time)  \(text)", at: 0)
        if events.count > 200 { events.removeLast() }
    }
}
