import CoreLocation

/// Solo funciona durante la vigilancia: mantiene viva la app en segundo plano y detecta la llegada a tus lugares.
final class RideLocation: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = RideLocation()
    private let manager = CLLocationManager()
    private var inside: [UUID: Bool] = [:]
    private var active = false
    @Published private(set) var authorization: CLAuthorizationStatus = .notDetermined

    private override init() {
        super.init()
        authorization = manager.authorizationStatus
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        manager.activityType = .automotiveNavigation
    }

    func requestPermission() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else {
            manager.requestAlwaysAuthorization()
        }
    }

    func start() {
        guard !active else { return }
        active = true
        inside = [:]
        guard [.authorizedAlways, .authorizedWhenInUse].contains(manager.authorizationStatus) else { return }
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
    }

    func stop() {
        active = false
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorization = manager.authorizationStatus
        if active {
            active = false
            start()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard active, let here = locations.last, here.horizontalAccuracy >= 0, here.horizontalAccuracy <= 200 else { return }
        for place in AppSettings.shared.places where place.enabled {
            let distance = here.distance(from: place.location)
            switch inside[place.id] {
            case nil:
                // Si inicias la vigilancia estando ahí, no avisa hasta que salgas y vuelvas.
                inside[place.id] = distance <= place.radius
            case false?:
                if distance <= place.radius {
                    inside[place.id] = true
                    GoProMonitor.shared.arrived(at: place)
                }
            case true?:
                if distance > place.radius + 150 { inside[place.id] = false }
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    static func currentLocation(timeout: TimeInterval = 15) async -> CLLocation? {
        let deadline = Date().addingTimeInterval(timeout)
        var best: CLLocation?
        do {
            for try await update in CLLocationUpdate.liveUpdates() {
                if update.authorizationDenied { break }
                if let location = update.location {
                    best = location
                    if location.horizontalAccuracy <= 60 { break }
                }
                if Date() > deadline { break }
            }
        } catch {}
        return best
    }
}
