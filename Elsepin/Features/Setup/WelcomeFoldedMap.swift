import SwiftUI

/// Offline paper map with three projected folds. It never needs the user's location.
struct WelcomeFoldedMap: View {
    @Environment(\.elsepinVisualStyle) private var style
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 360, size.height / 230)
            var drawing = context
            drawing.translateBy(x: (size.width - 360 * scale) / 2, y: (size.height - 230 * scale) / 2)
            drawing.scaleBy(x: scale, y: scale)

            let isDark = scheme == .dark
            let paper = isDark ? Color(red: 0.24, green: 0.30, blue: 0.37) : Color(red: 0.96, green: 0.97, blue: 0.95)
            let road = isDark ? Color(red: 0.43, green: 0.48, blue: 0.53) : Color.white
            let blocks = isDark ? Color(red: 0.31, green: 0.36, blue: 0.41) : Color(red: 0.86, green: 0.87, blue: 0.84)
            let water = isDark ? Color(red: 0.27, green: 0.51, blue: 0.58) : Color(red: 0.64, green: 0.80, blue: 0.82)
            let park = isDark ? Color(red: 0.33, green: 0.46, blue: 0.40) : Color(red: 0.76, green: 0.82, blue: 0.72)
            let ink = ElsepinPalette.color(.accent, style: style)

            let folds: [CGFloat] = [75, 50, 77, 52]
            let width: CGFloat = 98
            let height: CGFloat = 133
            let left: CGFloat = 48
            var route = Path()
            route.addLines([CGPoint(x: 31, y: 90), CGPoint(x: 81, y: 90), CGPoint(x: 81, y: 62),
                            CGPoint(x: 181, y: 62), CGPoint(x: 181, y: 36), CGPoint(x: 224, y: 36)])
            var river = Path()
            river.move(to: CGPoint(x: 160, y: -20))
            river.addCurve(to: CGPoint(x: 130, y: 155), control1: CGPoint(x: 118, y: 40),
                           control2: CGPoint(x: 165, y: 96))

            for panel in 0..<3 {
                let start = CGFloat(panel) * width
                let slope = (folds[panel + 1] - folds[panel]) / width
                let transform = CGAffineTransform(a: 1, b: slope, c: -0.21, d: 0.84,
                                                  tx: left, ty: folds[panel] - start * slope)
                let area = CGRect(x: start, y: 0, width: width, height: height)
                var plane = drawing
                plane.concatenate(transform)
                plane.clip(to: Path(area))
                plane.fill(Path(area), with: .color(paper))
                for column in 0..<12 {
                    for row in 0..<8 {
                        let block = CGRect(x: column * 29 + 3, y: row * 22 + 4, width: 23, height: 15)
                        let green = (column == 1 && row <= 2) || (column == 7 && row >= 4)
                        plane.fill(Path(roundedRect: block, cornerRadius: 2),
                                   with: .color(green ? park : blocks))
                    }
                }
                plane.stroke(river, with: .color(road), lineWidth: 27)
                plane.stroke(river, with: .color(water), lineWidth: 24)
                plane.stroke(route, with: .color(road),
                             style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                plane.stroke(route, with: .color(ink),
                             style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                let origin = Path(ellipseIn: CGRect(x: 27, y: 86, width: 8, height: 8))
                plane.fill(origin, with: .color(road))
                plane.stroke(origin, with: .color(ink), lineWidth: 2)
                if panel == 1 { plane.fill(Path(area), with: .color(.black.opacity(isDark ? 0.12 : 0.07))) }
                if panel == 2 { plane.fill(Path(area), with: .color(.white.opacity(0.07))) }
                plane.stroke(Path(area), with: .color(.black.opacity(0.14)), lineWidth: 1)
            }

            // The upright marker meets the route at exactly the last projected map coordinate.
            let x: CGFloat = 224, y: CGFloat = 36
            drawing.translateBy(x: left + x - 0.21 * y,
                                y: folds[2] + (x - 2 * width) * (folds[3] - folds[2]) / width + 0.84 * y)
            drawing.fill(Path(ellipseIn: CGRect(x: -12, y: -3, width: 24, height: 6)),
                         with: .color(.black.opacity(0.13)))
            var pin = Path()
            pin.move(to: .zero)
            pin.addCurve(to: CGPoint(x: -20, y: -37), control1: CGPoint(x: -3, y: -5), control2: CGPoint(x: -20, y: -23))
            pin.addArc(center: CGPoint(x: 0, y: -37), radius: 20,
                       startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            pin.addCurve(to: .zero, control1: CGPoint(x: 20, y: -24), control2: CGPoint(x: 3, y: -5))
            pin.closeSubpath()
            drawing.fill(pin, with: .color(ink))
            drawing.fill(Path(ellipseIn: CGRect(x: -7, y: -44, width: 14, height: 14)),
                         with: .color(ElsepinPalette.color(.onAccent, style: style)))
        }
    }
}
