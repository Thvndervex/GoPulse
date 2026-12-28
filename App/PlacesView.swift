import SwiftUI
import MapKit

struct PlacesView: View {
    @ObservedObject private var settings = AppSettings.shared
    @State private var editing: Place?

    var body: some View {
        List {
            Section {
                ForEach($settings.places) { $place in
                    HStack {
                        Button { editing = place } label: {
                            VStack(alignment: .leading) {
                                Text(place.name)
                                Text("A \(Int(place.radius)) m").font(.footnote).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        Toggle("Activo", isOn: $place.enabled).labelsHidden()
                    }
                }
                .onDelete { settings.places.remove(atOffsets: $0) }
            } footer: {
                Text("Al entrar al radio, con la vigilancia iniciada, oirás «Llegaste a…, apaga la GoPro». Si la inicias estando ahí, avisa cuando salgas y vuelvas.")
            }
        }
        .navigationTitle("Lugares")
        .toolbar {
            Button("Añadir", systemImage: "plus") {
                editing = Place(name: "", latitude: 0, longitude: 0, radius: 200)
            }
        }
        .sheet(item: $editing) { PlaceEditor(place: $0) }
    }
}

struct PlaceEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var place: Place
    @State private var position: MapCameraPosition
    @State private var center: CLLocationCoordinate2D
    @State private var query = ""
    private let isNew: Bool

    init(place: Place) {
        let new = place.latitude == 0 && place.longitude == 0
        isNew = new
        _place = State(initialValue: place)
        // Bogotá mientras llega la ubicación real.
        let start = new ? CLLocationCoordinate2D(latitude: 4.65, longitude: -74.08) : place.coordinate
        _center = State(initialValue: start)
        let region = MKCoordinateRegion(center: start, latitudinalMeters: 1500, longitudinalMeters: 1500)
        _position = State(initialValue: new ? .userLocation(fallback: .region(region)) : .region(region))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack {
                    Map(position: $position) {
                        UserAnnotation()
                        MapCircle(center: center, radius: place.radius)
                            .foregroundStyle(.orange.opacity(0.25))
                            .stroke(.orange, lineWidth: 2)
                    }
                    .onMapCameraChange(frequency: .continuous) { center = $0.region.center }
                    .mapControls { MapUserLocationButton() }
                    Image(systemName: "mappin").font(.largeTitle).foregroundStyle(.orange)
                        .offset(y: -16).allowsHitTesting(false)
                }
                Form {
                    TextField("Nombre (por ejemplo, Casa)", text: $place.name)
                    TextField("Buscar dirección", text: $query)
                        .submitLabel(.search)
                        .onSubmit { search() }
                    VStack(alignment: .leading) {
                        Text("Avisar a \(Int(place.radius)) metros")
                        Slider(value: $place.radius, in: 100...2000, step: 50)
                    }
                }
                .frame(height: 260)
            }
            .navigationTitle(isNew ? "Nuevo lugar" : "Editar lugar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                        .disabled(place.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func search() {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.region = MKCoordinateRegion(center: center, latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        MKLocalSearch(request: request).start { response, _ in
            guard let first = response?.mapItems.first else { return }
            position = .item(first)
        }
    }

    private func save() {
        place.latitude = center.latitude
        place.longitude = center.longitude
        let settings = AppSettings.shared
        if let index = settings.places.firstIndex(where: { $0.id == place.id }) {
            settings.places[index] = place
        } else {
            settings.places.append(place)
        }
        dismiss()
    }
}
