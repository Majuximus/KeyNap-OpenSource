import SwiftUI

enum PauseState {
    case open, closed, opening, closing

    var isTransition: Bool { self == .opening || self == .closing }
}

struct PauseBackdrop: View {
    var center: UnitPoint = .init(x: 0.76, y: 0.5)

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            RadialGradient(
                colors: [Color(red: 0.61, green: 0.42, blue: 0.99),
                         Color(red: 0.34, green: 0.20, blue: 0.69),
                         Color(red: 0.17, green: 0.14, blue: 0.41),
                         Color(red: 0.06, green: 0.08, blue: 0.23)],
                center: center, startRadius: 0, endRadius: size.width * 0.76
            )
            ForEach([0.91, 1.22, 1.55], id: \.self) { ratio in
                Circle()
                    .stroke(.white.opacity(0.10), lineWidth: 0.75)
                    .frame(width: size.height * ratio, height: size.height * ratio)
                    .position(x: size.width * center.x, y: size.height * center.y)
            }
        }
        .clipped()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct PauseEmblem: View {
    let pose: PauseState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var finished = false

    private var open: Bool {
        let target = pose == .open || pose == .opening
        return pose.isTransition && !finished && !reduceMotion ? !target : target
    }

    var body: some View {
        GeometryReader { proxy in
            let unit = min(proxy.size.width, proxy.size.height) / 100
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 32 * unit, y: 49 * unit))
                    path.addArc(center: CGPoint(x: 50 * unit, y: 32 * unit), radius: 18 * unit,
                                startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                    path.addLine(to: CGPoint(x: 68 * unit, y: 49 * unit))
                }
                .stroke(.linearGradient(colors: [.white, Color(red: 0.79, green: 0.69, blue: 1)],
                                        startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: 8 * unit, lineCap: .round))
                .rotationEffect(.degrees(open ? -26 : 0), anchor: .init(x: 0.32, y: 0.49))

                RoundedRectangle(cornerRadius: 12 * unit, style: .continuous)
                    .fill(.linearGradient(colors: [.white, Color(red: 0.86, green: 0.81, blue: 1)],
                                          startPoint: .top, endPoint: .bottom))
                    .shadow(color: Color(red: 0.60, green: 0.50, blue: 0.91), radius: 0, y: 2 * unit)
                    .frame(width: 64 * unit, height: 44 * unit)
                    .overlay {
                        HStack(spacing: 6 * unit) {
                            Capsule()
                            Capsule()
                        }
                        .frame(width: 22 * unit, height: 22 * unit)
                        .foregroundStyle(Color(red: 0.24, green: 0.13, blue: 0.51))
                    }
                    .position(x: 50 * unit, y: 65 * unit)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard pose.isTransition && !reduceMotion else { return }
            withAnimation(.spring(duration: 0.6, bounce: 0.22).delay(0.1)) { finished = true }
        }
        .onDisappear { finished = false }
    }
}

struct PauseScene: View {
    static let duration = 1.5
    let pose: PauseState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dismissing = false

    var body: some View {
        ZStack {
            PauseBackdrop(center: .center)
            PauseEmblem(pose: pose)
                .frame(width: 114, height: 114)
                .shadow(color: .black.opacity(0.24), radius: 6, y: 4)
        }
        .frame(width: 242, height: 174)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .opacity(dismissing ? 0 : 1)
        .onAppear {
            guard pose.isTransition && !reduceMotion else { return }
            withAnimation(.linear(duration: 0.18).delay(Self.duration - 0.18)) { dismissing = true }
        }
        .onDisappear { dismissing = false }
    }
}
