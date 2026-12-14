import MapKit
import SwiftUI

/// Choosing a search viewport never edits an endpoint or starts movement.
struct PlaceSearchAreaPicker: View {
    let onChoose: (MKCoordinateRegion) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var position: MapCameraPosition
    @State private var region: MKCoordinateRegion

    init(initialRegion: MKCoordinateRegion, onChoose: @escaping (MKCoordinateRegion) -> Void) {
        self.onChoose = onChoose
        _position = State(initialValue: .region(initialRegion))
        _region = State(initialValue: initialRegion)
    }

    var body: some View {
        NavigationStack {
            Map(position: $position, interactionModes: [.pan, .zoom])
            .mapStyle(.standard(elevation: .flat))
            .onMapCameraChange(frequency: .onEnd) { context in
                if context.region.searchBounds.isValid { region = context.region }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                MapLocationSearch(center: nil) { coordinate in
                    let selected = MKCoordinateRegion(center: coordinate, latitudinalMeters: 12_000, longitudinalMeters: 12_000)
                    region = selected; position = .region(selected)
                }.padding(12).background(ElsepinCanvas())
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 8) {
                    Text("Move or zoom the map to set the search area.")
                        .elsepinSupportingText()
                        .multilineTextAlignment(.center)
                    Button("Use this area") { onChoose(region); dismiss() }
                        .buttonStyle(ElsepinActionStyle(compact: true)).disabled(!region.searchBounds.isValid)
                }.padding(.horizontal, 16).padding(.vertical, 10).background(ElsepinCanvas())
            }
            .navigationTitle("Search area").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
