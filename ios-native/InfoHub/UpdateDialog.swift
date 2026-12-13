import SwiftUI

struct UpdateDialog: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    let info: JSON
    let later: () -> Void

    private var dark: Bool { scheme == .dark }
    private var surface: Color { dark ? Color(white: 0.125) : .white }
    private var required: Bool { info["isMandatory"].flag }
    private var title: String {
        let version = info["latestVersion"].text
        return required ? "请更新至 InfoHub v\(version)" : "🎉 InfoHub v\(version) 已发布"
    }

    var body: some View {
        ZStack {
            Color.black.opacity(dark ? 0.59 : 0.32).ignoresSafeArea()
            VStack(spacing: 0) {
                if verticalSizeClass != .compact {
                    UpdateSunrise(dark: dark, surface: surface)
                }
                VStack(spacing: 10) {
                    Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        .fixedSize(horizontal: false, vertical: true)
                    let message = required ? "更新后即可继续使用 InfoHub。" : info["updateMessage"].text
                    if !message.isEmpty {
                        let notes = Text(message).font(.subheadline).lineSpacing(4)
                            .foregroundStyle(Color(white: dark ? 0.77 : 0.35))
                            .fixedSize(horizontal: false, vertical: true)
                        ViewThatFits(in: .vertical) {
                            notes
                            ScrollView { notes.frame(maxWidth: .infinity) }
                        }
                    }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
                .padding(.top, verticalSizeClass == .compact ? 22 : 4)
                actions
            }
            .background(surface)
            .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 32, style: .continuous)
                    .strokeBorder(.white.opacity(dark ? 0.105 : 0.45), lineWidth: 0.6)
            }
            .shadow(color: .black.opacity(0.15), radius: 30, y: 10)
            .frame(maxWidth: 338)
            .padding(24)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if !required {
                Button(action: later) {
                    Text("稍后").font(.body.weight(.medium))
                        .frame(width: 103).frame(minHeight: 48)
                        .background(Color.primary.opacity(dark ? 0.095 : 0.055), in: Capsule())
                }
            }
            // A required update must still offer a way to the store if the server omits the URL.
            if let url = webURL(info["updateUrl"].text) ?? URL(string: "https://apps.apple.com/app/id6739748229") {
                Link(destination: url) {
                    Text("前往 App Store").font(.body.weight(.semibold))
                        .foregroundStyle(dark ? Color.black : Color.white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Color(white: dark ? 0.97 : 0.20), in: Capsule())
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 18).padding(.bottom, 18).padding(.top, 23)
    }
}

private struct UpdateSunrise: View {
    let dark: Bool
    let surface: Color

    var body: some View {
        Canvas { context, size in
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * size.width, y: y * size.height)
            }
            let sky = dark ? Color(red: 0.105, green: 0.135, blue: 0.20) : Color(red: 1, green: 0.975, blue: 0.944)
            let horizon = dark ? Color(red: 0.33, green: 0.215, blue: 0.20) : Color(red: 0.99, green: 0.86, blue: 0.72)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [sky, horizon]), startPoint: point(0, 0), endPoint: point(0, 1)))
            let center = point(0.5, 0.64)
            func sun(_ radius: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            }
            context.fill(sun(123), with: .radialGradient(Gradient(colors: [Color.orange.opacity(0.45), .clear]),
                                                       center: center, startRadius: 18, endRadius: 122))
            context.fill(sun(57), with: .color(.orange.opacity(dark ? 0.07 : 0.09)))
            context.fill(sun(43), with: .color(.orange.opacity(dark ? 0.11 : 0.13)))
            let sunlight = Gradient(colors: [Color(red: 1, green: 0.60, blue: 0.12), Color(red: 1, green: 0.33, blue: 0.01)])
            context.fill(sun(31), with: .linearGradient(sunlight, startPoint: point(0.5, 0.32), endPoint: point(0.5, 0.82)))

            func ridge(_ start: CGFloat, _ color: Color, _ curves: [(CGPoint, CGPoint, CGPoint)]) {
                var path = Path()
                path.move(to: point(0, start))
                for (first, second, end) in curves {
                    path.addCurve(to: end, control1: first, control2: second)
                }
                path.addLine(to: point(1, 1))
                path.addLine(to: point(0, 1))
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
            ridge(0.52, dark ? Color(red: 0.30, green: 0.34, blue: 0.41) : Color(red: 0.80, green: 0.83, blue: 0.86), [
                (point(0.13, 0.38), point(0.23, 0.74), point(0.42, 0.74)),
                (point(0.55, 0.74), point(0.67, 0.39), point(0.79, 0.55)),
                (point(0.88, 0.67), point(0.94, 0.45), point(1, 0.42))
            ])
            ridge(0.77, dark ? Color(red: 0.215, green: 0.25, blue: 0.307) : Color(red: 0.89, green: 0.912, blue: 0.93), [
                (point(0.16, 0.71), point(0.21, 0.44), point(0.36, 0.62)),
                (point(0.48, 0.75), point(0.59, 0.86), point(0.74, 0.71)),
                (point(0.84, 0.60), point(0.91, 0.67), point(1, 0.54))
            ])
            ridge(0.82, surface, [
                (point(0.24, 1.14), point(0.38, 0.62), point(0.50, 0.62)),
                (point(0.59, 0.62), point(0.62, 0.81), point(0.72, 0.80)),
                (point(0.82, 0.77), point(0.91, 0.81), point(1, 0.91))
            ])
            for (origin, span) in [(point(0.227, 0.30), CGFloat(6)), (point(0.293, 0.225), 4), (point(0.77, 0.35), 4.5)] {
                func wing(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                    CGPoint(x: origin.x + span * x, y: origin.y + span * y)
                }
                var bird = Path()
                bird.move(to: wing(-1, -0.26))
                bird.addQuadCurve(to: origin, control: wing(-0.4, -0.38))
                bird.addQuadCurve(to: wing(0.92, -0.62), control: wing(0.23, -0.48))
                context.stroke(bird, with: .color((dark ? Color.white : .black).opacity(0.45)),
                               style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(height: 105)
        .accessibilityHidden(true)
    }
}
