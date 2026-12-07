import SwiftUI

struct FluidBackgroundView: View {
    let palette: AppPalette
    let isPlaying: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let speed = isPlaying ? 0.28 : 0.10
            let phase = t * speed

            Canvas { context, size in
                context.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .color(Color(red: 0.04, green: 0.05, blue: 0.08))
                )

                let orbs: [(color: Color, cx: CGFloat, cy: CGFloat, radius: CGFloat, opacity: Double)] = [
                    (
                        palette.primary.swiftUIColor,
                        size.width * (0.28 + 0.18 * sin(phase * 0.9)),
                        size.height * (0.24 + 0.14 * cos(phase * 0.7)),
                        max(size.width, size.height) * 0.58,
                        0.72
                    ),
                    (
                        palette.secondary.swiftUIColor,
                        size.width * (0.76 + 0.16 * cos(phase * 0.8)),
                        size.height * (0.68 + 0.15 * sin(phase * 0.6)),
                        max(size.width, size.height) * 0.62,
                        0.68
                    ),
                    (
                        palette.accent.swiftUIColor,
                        size.width * (0.52 + 0.22 * sin(phase * 1.1 + 1.4)),
                        size.height * (0.45 + 0.18 * cos(phase * 0.85 + 0.8)),
                        max(size.width, size.height) * 0.44,
                        isPlaying ? 0.42 : 0.26
                    )
                ]

                for orb in orbs {
                    let rect = CGRect(
                        x: orb.cx - orb.radius,
                        y: orb.cy - orb.radius,
                        width: orb.radius * 2,
                        height: orb.radius * 2
                    )
                    let gradient = Gradient(colors: [orb.color.opacity(orb.opacity), orb.color.opacity(0)])
                    context.fill(
                        Path(ellipseIn: rect),
                        with: .radialGradient(
                            gradient,
                            center: CGPoint(x: orb.cx, y: orb.cy),
                            startRadius: 0,
                            endRadius: orb.radius
                        )
                    )
                }
            }
            .blur(radius: 46)
            .overlay(Color.black.opacity(0.24))
            .ignoresSafeArea()
        }
    }
}
