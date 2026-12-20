import SwiftUI

struct MenuPalette {
    let scheme: ColorScheme

    func color(_ light: UInt32, _ dark: UInt32? = nil) -> Color {
        let hex = scheme == .dark ? dark ?? light : light
        return Color(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255,
                     blue: Double(hex & 255) / 255)
    }

    var surface: Color { color(0xf5f7f9, 0x20242b) }
    var card: Color { color(0xffffff, 0x2d333b) }
    var hint: Color { color(0x566576, 0xb4c0cf) }
    var accent: Color { color(0x00716f, 0x66e3d5) }
    var tint: Color { color(0x0a8c81) }
    var line: Color { Color.primary.opacity(scheme == .dark ? 0.14 : 0.09) }
    var primary: LinearGradient {
        LinearGradient(colors: [color(0x108481), color(0x056562)], startPoint: .top, endPoint: .bottom)
    }

    func tile(_ symbol: String, large: Bool = false) -> some View {
        let ink: Color
        let paper: Color
        switch symbol {
        case "timer":
            ink = color(0x6754bc, 0xc9b9ff)
            paper = color(0xeeebfe, 0x433b60)
        case "globe":
            ink = color(0x336bc0, 0x9ec6ff)
            paper = color(0xe5f0ff, 0x253e5b)
        case "speaker.wave.2", "speaker.slash":
            ink = color(0xaf600f, 0xffbb73)
            paper = color(0xfff1db, 0x533c29)
        case "slider.horizontal.3":
            ink = hint
            paper = .primary.opacity(0.06)
        default:
            ink = accent
            paper = color(0xddf4ef, 0x16494b)
        }
        let side: CGFloat = large ? 32 : 25
        return Image(systemName: symbol)
            .font(.system(size: large ? 17 : 13, weight: .medium))
            .foregroundStyle(ink)
            .frame(width: side, height: side)
            .background(paper, in: RoundedRectangle(cornerRadius: large ? 10 : 7))
            .accessibilityHidden(true)
    }
}

struct MenuHeader: View {
    let language: AppLanguage
    let settings: () -> Void

    var body: some View {
        ZStack(alignment: .leading) {
            PauseBackdrop()
            brand.padding(.leading, 20)
            PauseEmblem(pose: .open)
                .frame(width: 111, height: 111)
                .shadow(color: .black.opacity(0.32), radius: 3, y: 3)
                .padding(.trailing, 27)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: 122)
        .clipped()
        .overlay(alignment: .topTrailing) { gear.padding(8) }
    }

    private var gear: some View {
        Button(action: settings) {
            Image(systemName: "gearshape")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(.black.opacity(0.25), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(language.text(.settings))
        .help(language.text(.settings))
        .keyboardShortcut(",", modifiers: .command)
    }

    private var brand: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                Text(verbatim: "Input Pause")
                    .font(.system(size: 29, weight: .heavy, design: .rounded))
                    .tracking(-0.9)
            }
            .foregroundStyle(.white)
            Text(language.text(.tagline))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.93))
        }
        .accessibilityElement(children: .combine)
    }
}

struct ShortcutCaps: View {
    let keys: [String]
    let palette: MenuPalette

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                ForEach(keys.indices, id: \.self) { i in
                    Text(verbatim: keys[i])
                        .padding(.horizontal, 5)
                        .frame(minWidth: 25, minHeight: 25)
                        .background(palette.surface, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.17)))
                        .shadow(color: .black.opacity(0.12), radius: 0.4, y: 1)
                }
            }
            .fixedSize()
            Text(verbatim: keys.joined()).lineLimit(1).minimumScaleFactor(0.8)
        }
        .font(.system(size: 13, weight: .semibold))
        .accessibilityHidden(true)
    }
}

struct LockButtonStyle: ButtonStyle {
    let palette: MenuPalette
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .background(palette.primary, in: RoundedRectangle(cornerRadius: 14))
            .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .opacity(enabled ? 1 : 0.6)
    }
}
