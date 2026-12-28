import MapKit
import SwiftUI

struct MapOptionsMenu: View {
    @Binding var mapStyle: Int

    private func title(for index: Int) -> LocalizedStringKey {
        switch index {
        case 1: return "Satellite + names"
        case 2: return "Satellite"
        default: return "Standard"
        }
    }

    var body: some View {
        Menu {
            Picker("Map style", selection: $mapStyle) {
                Text(title(for: 0)).tag(0)
                Text(title(for: 2)).tag(2)
                Text(title(for: 1)).tag(1)
            }.pickerStyle(.inline)
        } label: {
            Image(systemName: "square.3.layers.3d")
                .font(.system(size: 20))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Map options")
        .accessibilityValue(Text(title(for: mapStyle)))
    }
}

struct LocationMarkerBadge: View {
    static let diameter: CGFloat = 38
    let icon: String
    let style: ElsepinVisualStyle
    var isLastKnown = false

    var body: some View {
        Image(systemName: icon)
            .font(.headline)
            .foregroundStyle(isLastKnown ? Color.white : ElsepinPalette.color(.onAccent, style: style))
            .frame(width: Self.diameter, height: Self.diameter)
            .background(isLastKnown ? Color(uiColor: .darkGray) : ElsepinPalette.color(.accent, style: style), in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 3))
            .shadow(radius: 3)
    }
}

/// Build polygon geometry only when the saved area list changes, not on route ticks.
/// Let MapKit render the cached overlays in the visible map region.
struct SavedMapArea: Identifiable {
    let id: UUID
    let polygon: MKPolygon

    init(_ area: NamedArea) {
        id = area.id
        let coordinates = area.points.map(\.coordinate)
        polygon = MKPolygon(coordinates: coordinates, count: coordinates.count)
    }
}
