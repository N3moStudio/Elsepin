import SwiftUI

// 11A uses the user's map mark, independent of the selected color theme.
private struct ConnectionHandset: View {
    let selection: ElsepinIconSelection

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(colors: [.gray, .white, .gray, .white],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.black.opacity(0.8), lineWidth: 1))
            RoundedRectangle(cornerRadius: 14).fill(.black).padding(2)
            ZStack {
                Color(red: 0.25, green: 0.34, blue: 0.55)
                EllipticalGradient(stops: [
                    .init(color: Color(red: 1, green: 0.91, blue: 0.79), location: 0),
                    .init(color: Color(red: 0.75, green: 0.63, blue: 0.90), location: 0.62),
                    .init(color: .clear, location: 1)
                ], center: UnitPoint(x: 1.27, y: 0.04), endRadiusFraction: 0.9)
                EllipticalGradient(stops: [
                    .init(color: Color(red: 0.71, green: 0.98, blue: 0.93), location: 0),
                    .init(color: Color(red: 0.58, green: 0.76, blue: 0.94), location: 0.62),
                    .init(color: Color(red: 0.73, green: 0.80, blue: 0.99), location: 0.64),
                    .init(color: .clear, location: 1)
                ], center: UnitPoint(x: 0, y: 1.24), endRadiusFraction: 0.92)
                ElsepinMapIcon(selection: selection, size: 32)
            }
            .overlay(alignment: .top) {
                Capsule().fill(.black).frame(width: 17, height: 5).padding(.top, 4)
            }
            .clipShape(RoundedRectangle(cornerRadius: 11))
            .padding(4.5)
        }
        .frame(width: 62, height: 126)
        .overlay(alignment: .leading) {
            VStack(spacing: 4) {
                Capsule().frame(width: 1.5, height: 11)
                Capsule().frame(width: 1.5, height: 11)
            }.foregroundStyle(.gray).offset(x: -1, y: -17)
        }
        .overlay(alignment: .trailing) {
            Capsule().fill(.gray).frame(width: 1.5, height: 19).offset(x: 1, y: -14)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.22), radius: 2, y: 2)
        .shadow(color: Color(red: 0.07, green: 0.14, blue: 0.22).opacity(0.27), radius: 7, y: 9)
        .accessibilityHidden(true)
    }
}

// The contours are the original Studio vector path. Keep the line weight
// constant as the path fans out and fade it before it reaches the labels.
private struct OverviewContours: Shape {
    func path(in rect: CGRect) -> Path {
        var line = Path()
        line.move(to: CGPoint(x: -40, y: -90))
        line.addCurve(to: CGPoint(x: 66, y: -32), control1: CGPoint(x: 15, y: -100), control2: CGPoint(x: 43, y: -41))
        line.addCurve(to: CGPoint(x: 82, y: 42), control1: CGPoint(x: 89, y: -23), control2: CGPoint(x: 118, y: 5))
        line.addCurve(to: CGPoint(x: 10, y: 77), control1: CGPoint(x: 46, y: 79), control2: CGPoint(x: 24, y: 44))
        line.addCurve(to: CGPoint(x: -80, y: 40), control1: CGPoint(x: -4, y: 110), control2: CGPoint(x: -77, y: 110))
        line.addCurve(to: CGPoint(x: -40, y: -90), control1: CGPoint(x: -83, y: -30), control2: CGPoint(x: -141, y: -81))
        line.closeSubpath()
        var result = Path()
        for index in 0..<21 {
            let i = CGFloat(index)
            let scale = 0.26 + 0.114 * i
            let transform = CGAffineTransform(translationX: 36, y: 47)
                .rotated(by: -i * .pi / 90)
                .scaledBy(x: scale, y: scale)
            result.addPath(line, transform: transform)
        }
        return result
    }
}

private struct OverviewSurface: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            ElsepinPalette.surface
            if contrast != .increased {
                EllipticalGradient(colors: [Color(red: 0.36, green: 0.76, blue: 0.79).opacity(0.15), .clear],
                                   center: .init(x: 0, y: 0.65), endRadiusFraction: 0.65)
                EllipticalGradient(colors: [Color(red: 0.26, green: 0.46, blue: 0.91).opacity(0.16), .clear],
                                   center: .topLeading, endRadiusFraction: 0.85)
                OverviewContours()
                    .stroke(scheme == .dark ? Color.white : Color(red: 0.35, green: 0.56, blue: 0.65), lineWidth: 0.7)
                    .opacity(scheme == .dark ? 0.16 : 0.34)
                    .mask(LinearGradient(colors: [.black, .clear], startPoint: .leading,
                                         endPoint: .init(x: 0.52, y: 0.5)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 25))
        .shadow(color: .black.opacity(0.035), radius: 4, y: 2)
        .allowsHitTesting(false)
    }
}

// Measure both labels before choosing the two-column presentation. One
// naturally longer label should have room without squeezing its neighbor.
private struct OverviewActions: Layout {
    private let gap: CGFloat = 8

    private func columns(_ width: CGFloat, _ items: Subviews) -> [CGFloat] {
        guard items.count == 2 else { return items.map { _ in width } }
        let remaining = width - gap
        let first = items[0].sizeThatFits(.unspecified).width
        let last = items[1].sizeThatFits(.unspecified).width
        guard first + last <= remaining else { return [width, width] }
        let doctor = min(remaining - last, max(first, (remaining * 0.53).rounded()))
        return [doctor, remaining - doctor]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width } + gap
        let widths = columns(width, subviews)
        let heights = zip(subviews, widths).map { item, column in
            item.sizeThatFits(.init(width: column, height: nil)).height
        }
        let stacked = widths.first == width
        return CGSize(width: width, height: stacked ? heights.reduce(0, +) + gap : (heights.max() ?? 0))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = columns(bounds.width, subviews)
        let stacked = widths.first == bounds.width
        var origin = bounds.origin
        for (item, width) in zip(subviews, widths) {
            let size = ProposedViewSize(width: width, height: stacked ? nil : bounds.height)
            item.place(at: origin, anchor: .topLeading, proposal: size)
            if stacked { origin.y += item.sizeThatFits(size).height + gap }
            else { origin.x += width + gap }
        }
    }
}

private struct OverviewButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                ZStack {
                    ElsepinPalette.surface
                    ElsepinPalette.secondary.opacity(0.095)
                }.clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed && !reduced ? 0.98 : 1)
            .animation(reduced ? nil : .smooth(duration: 0.16), value: configuration.isPressed)
    }
}

struct ThisPhoneOverview: View {
    let navigation: ConnectionNavigation
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var preferences: SessionPreferences
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dynamicTypeSize) private var typeSize

    private var summary: String {
        if pairing.unreadable { return "Pairing needs attention" }
        if !pairing.hasPairingFile { return "No pairing saved" }
        return pairing.isPairingVerified ? "Pairing verified" : "Pairing file saved"
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("This iPhone").font(.title.weight(.semibold)).tracking(-0.45)
            Text(session.statusTitle).font(.body)
            HStack(spacing: 6) {
                Image(systemName: pairing.isPairingVerified ? "checkmark.circle" : "key")
                    .foregroundStyle(pairing.isPairingVerified ? ElsepinPalette.good : ElsepinPalette.secondary)
                    .rotationEffect(.degrees(pairing.isPairingVerified ? 0 : 45))
                    .accessibilityHidden(true)
                Text(summary)
            }
            .font(.callout)
            .foregroundStyle(pairing.isPairingVerified ? ElsepinPalette.good : ElsepinPalette.color(.muted))
            .padding(.top, 6)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var tools: some View {
        OverviewActions {
            Button { navigation.doctor = true } label: {
                HStack(spacing: 7) {
                    Image(systemName: "stethoscope").foregroundStyle(ElsepinPalette.secondary)
                    Text("Connection Doctor")
                }
            }.accessibilityIdentifier("connection.doctor")
            Button { navigation.sheet = .manage } label: {
                HStack(spacing: 7) {
                    Image(systemName: "key").rotationEffect(.degrees(45)).foregroundStyle(ElsepinPalette.secondary)
                    Text("Manage pairing")
                }
            }.accessibilityIdentifier("connection.managePairing")
        }
        .buttonStyle(OverviewButtonStyle())
    }

    var body: some View {
        VStack(spacing: 21) {
            HStack(spacing: 29) {
                if !typeSize.isAccessibilitySize {
                    ConnectionHandset(selection: preferences.iconSelection)
                }
                labels
                Spacer(minLength: 0)
            }
            .padding(.leading, 14)
            .padding(.top, 8)
            tools
        }
        .padding(14)
        .background { OverviewSurface() }
        .connectionRow()
    }
}

extension View {
    func connectionRow(top: CGFloat = 0) -> some View {
        fontDesign(.default)
            .listRowInsets(EdgeInsets(top: top, leading: 18, bottom: 0, trailing: 18))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    func connectionPanel() -> some View {
        background(ElsepinPalette.surface, in: RoundedRectangle(cornerRadius: 25))
    }
}

struct ConnectionGroupTitle: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            .padding(.leading, 16).padding(.bottom, 7).padding(.top, 19)
    }
}
