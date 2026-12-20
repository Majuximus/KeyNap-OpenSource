import SwiftUI

struct MenuView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var access: AccessStore
    let choose: @MainActor (Shortcut) -> Void
    let start: () -> Void
    let quit: () -> Void
    enum Page {
        case controls, settings, info, privacy, media, faq
    }
    @State var page: Page = .controls
    @State private var faqOrigin: Page = .info
    @Environment(\.colorScheme) private var scheme

    private var language: AppLanguage { preferences.language }
    private var systemKeys: SystemKeyAccess { preferences.systemKeys }
    private var spokenShortcut: String { preferences.shortcut.spoken(in: language) }

    private var palette: MenuPalette { MenuPalette(scheme: scheme) }
    private var accent: Color { palette.accent }

    var body: some View {
        VStack(spacing: 0) {
            if page == .controls {
                MenuHeader(language: language) {
                    preferences.cancelSelection()
                    page = .settings
                }
            }
            VStack(spacing: 12) {
                switch page {
                case .settings: settings
                case .media:
                    VStack(alignment: .leading, spacing: 14) {
                        MediaControls(access: systemKeys, language: language, accent: accent)
                        faqButton
                    }
                case .controls:
                    controls
                case .faq: faq
                case .info: information
                case .privacy: privacy
                }
                footer
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)
        }
        .environment(\.locale, Locale(identifier: language.rawValue))
        .frame(width: 342)
        .fixedSize(horizontal: false, vertical: true)
        .background(palette.surface)
        .task {
            // The main window can stay visible while the user changes
            // access in System Settings. SwiftUI cancels this on dismissal.
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                systemKeys.refreshPermission()
                if page == .settings { preferences.loginItem.refresh() }
            }
        }
        .onDisappear {
            preferences.cancelSelection()
            page = .controls
        }
    }

    private var footer: some View {
        HStack {
            Button {
                preferences.cancelSelection()
                switch page {
                case .controls, .privacy: page = .info
                case .faq: page = faqOrigin
                default: page = .controls
                }
            } label: {
                Label(language.text(page == .controls ? .info : .back),
                      systemImage: page == .controls ? "info.circle" : "chevron.left")
                    .frame(minHeight: 24).contentShape(Rectangle())
            }
            Spacer()
            Button(action: quit) {
                Label(language.text(.quit), systemImage: "power")
                    .frame(minHeight: 24).contentShape(Rectangle())
            }
            .keyboardShortcut("q")
        }
        .buttonStyle(.plain)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(palette.hint)
    }

    private var settings: some View {
        let launchHint = language.text(preferences.startMinimized ? .startMinimizedHelp : .startWithWindowHelp)
        return VStack(alignment: .leading, spacing: 14) {
            Text(language.text(.settings))
                .font(.system(size: 19, weight: .bold, design: .rounded))
            VStack(alignment: .leading, spacing: 0) {
                loginItemRow
                Divider().padding(.leading, 35)
                row(language.text(.startMinimized), icon: "menubar.rectangle") {
                    Toggle(language.text(.startMinimized), isOn: $preferences.startMinimized)
                        .toggleStyle(.switch).labelsHidden().tint(palette.tint).controlSize(.small)
                        .disabled(preferences.choosing)
                        .accessibilityHint(launchHint)
                }
                Text(launchHint)
                    .font(.callout).foregroundStyle(palette.hint)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 35).padding(.bottom, 12)
            }
            .padding(.horizontal, 12)
            .background(card)
            .onAppear { preferences.loginItem.refresh() }
            options
            shortcutFeedback
        }
    }

    @ViewBuilder private var loginItemRow: some View {
        let item = preferences.loginItem
        let notice = item.notice.map { language.text($0, AppDelegate.displayName) }
        row(language.text(.startAtLogin), icon: "power") {
            Toggle(language.text(.startAtLogin), isOn: Binding(get: { item.isEnabled }, set: { item.setEnabled($0) }))
                .toggleStyle(.switch).labelsHidden().tint(palette.tint).controlSize(.small)
                .disabled(preferences.choosing)
                .help(language.text(.startAtLoginHelp))
                .accessibilityHint(notice ?? language.text(.startAtLoginHelp))
        }
        if let notice {
            VStack(alignment: .leading, spacing: 6) {
                Label(notice, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.primary, .orange)
                    .fixedSize(horizontal: false, vertical: true)
                Button(language.text(.openLoginItems), action: item.openSettings)
                    .buttonStyle(.link).tint(accent)
                    .disabled(preferences.choosing)
            }
            .font(.callout)
            .padding(.leading, 35).padding(.bottom, 12)
        }
    }

    @ViewBuilder private var controls: some View {
        options
        shortcutFeedback
        if !preferences.choosing {
            if let issue = systemKeys.issue {
                accessWarning(issue)
            } else {
                extendedLock
            }
            lockAction
        }
    }

    private var options: some View {
        VStack(spacing: 0) {
            row(language.text(.shortcut), icon: "keyboard") {
                Button {
                    if preferences.choosing {
                        preferences.cancelSelection()
                    } else {
                        preferences.beginSelection(choose: choose)
                    }
                } label: {
                    if preferences.choosing {
                        Text(language.text(.cancel)).foregroundStyle(accent)
                    } else {
                        HStack(spacing: 7) {
                            ShortcutCaps(keys: preferences.shortcut.keycaps(in: language), palette: palette)
                            Image(systemName: "pencil").foregroundStyle(palette.hint)
                        }
                        .frame(minHeight: 34).contentShape(Rectangle())
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(language.text(preferences.choosing ? .cancel : .changeShortcut))
                .accessibilityValue(spokenShortcut)
                .help(language.text(.shortcutHelp, spokenShortcut))
            }
            Divider().padding(.leading, 35)
            row(language.text(.unlockAfter), icon: "timer") {
                Picker(language.text(.unlockAfter), selection: $preferences.limit) {
                    ForEach(TimeLimit.allCases, id: \.self) { time in
                        Text(time.label(in: language)).tag(time)
                    }
                }
                .labelsHidden()
                .frame(width: 105)
                .disabled(preferences.choosing)
                .help(language.text(.timerHelp))
            }
            Divider().padding(.leading, 35)
            soundRow
            Divider().padding(.leading, 35)
            languagePicker
        }
        .padding(.horizontal, 12)
        .background(card)
    }

    private var languagePicker: some View {
        row(language.text(.language), icon: "globe") {
            Picker(language.text(.language), selection: $preferences.languageOverride) {
                Text(language.text(.automatic)).tag(nil as AppLanguage?)
                ForEach(AppLanguage.allCases, id: \.self) { option in
                    Text(verbatim: option.name).tag(Optional(option))
                }
            }
            .labelsHidden()
            .frame(width: 132)
            .disabled(preferences.choosing)
        }
    }

    private var soundRow: some View {
        row(language.text(.sounds), icon: preferences.sound ? "speaker.wave.2" : "speaker.slash") {
            Toggle(language.text(.sounds), isOn: $preferences.sound)
                .toggleStyle(.switch).labelsHidden().tint(palette.tint).controlSize(.small)
                .disabled(preferences.choosing)
                .help(language.text(.soundHelp))
        }
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 15).fill(palette.card)
            .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(palette.line, lineWidth: 0.6))
    }

    private func openMedia() {
        systemKeys.refreshPermission()
        page = .media
    }

    private var extendedLock: some View {
        let off = systemKeys.groups.isEmpty
        let count = systemKeys.groups.rawValue.nonzeroBitCount
        let summary = off ? language.extended(.standardOnly) : language.extended(.groupCount, count)
        return Button(action: openMedia) {
            HStack(spacing: 10) {
                palette.tile(off ? "slider.horizontal.3" : "checkmark.shield", large: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(language.extended(.mediaKeys)).fontWeight(.semibold)
                    Text(summary)
                        .font(.system(size: 12))
                        .foregroundStyle(off ? palette.hint : accent)
                }
                Spacer()
                chevron
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 12)
            .frame(minHeight: 55)
            .background(card)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(language.extended(.mediaKeys))
        .accessibilityValue(summary)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(palette.hint).accessibilityHidden(true)
    }

    private func accessWarning(_ issue: SystemKeyAccess.Issue) -> some View {
        ExtendedLockWarning(issue: issue, language: language, details: openMedia) {
            systemKeys.requestPermission(openSettingsIfNeeded: true)
        }
    }

    @ViewBuilder private var shortcutFeedback: some View {
        if let warning = preferences.warning {
            Label(warning.text(in: language), systemImage: "exclamationmark.triangle")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
        }

        if preferences.choosing {
            VStack(spacing: 6) {
                Text(language.text(.recordShortcut)).fontWeight(.medium)
                Button(language.text(.useDefault)) { choose(.standard) }
                    .buttonStyle(.plain).foregroundStyle(accent)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    @ViewBuilder private var lockAction: some View {
        Button(action: primaryAction) {
            HStack(spacing: 8) {
                Image(systemName: primaryIcon)
                Text(primaryTitle).fixedSize()
            }
            .font(.system(size: 15, weight: .bold, design: .rounded))
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 45)
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(LockButtonStyle(palette: palette))
        .accessibilityLabel(primaryTitle)
        .accessibilityHint(preferences.ready ? language.text(.unlockWith, spokenShortcut) : "")
        .disabled(access.busy)
    }

    private var primaryTitle: String {
        if !preferences.ready { return language.text(.retryShortcut) }
        if let issue = systemKeys.issue {
            return language.extended(issue == .missingPermission ? .lockAnyway : .retryLock)
        }
        return language.text(.lockNow)
    }

    private var primaryIcon: String {
        if !preferences.ready { return "arrow.clockwise" }
        return "lock.fill"
    }

    private func primaryAction() {
        guard preferences.ready else { choose(preferences.shortcut); return }
        start()
    }

    private func row<Control: View>(_ title: String, icon: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 10) {
            palette.tile(icon)
            Text(title).fontWeight(.medium).fixedSize().accessibilityHidden(true)
            Spacer()
            control()
        }
        .frame(minHeight: 44)
    }

    private var faqButton: some View {
        Button {
            faqOrigin = page
            page = .faq
        } label: {
            Label(language.extended(.faq), systemImage: "questionmark.circle")
        }.buttonStyle(.link).tint(accent)
    }

    private var faq: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(language.extended(.faq)).font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    detail(language.extended(.basicQuestion), language.extended(.basicAnswer))
                    detail(language.extended(.volumeQuestion), language.extended(.volumeAnswer))
                    detail(language.extended(.accessQuestion), language.extended(.accessAnswer, AppDelegate.displayName))
                    detail(language.extended(.limitsQuestion), language.extended(.details))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 10)
            }
            .frame(height: 344)
        }
    }

    private var information: some View {
        VStack(alignment: .leading, spacing: 14) {
            detail(language.text(.lockHelpTitle), language.text(.lockHelp, spokenShortcut))
            detail(language.text(.costTitle), language.extended(.free))
            detail(language.text(.limitsTitle), language.text(.limits))
            Divider()
            faqButton
            Button { page = .privacy } label: {
                Label(language.text(.privacy), systemImage: "hand.raised")
            }.buttonStyle(.link)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    static func policy(in language: AppLanguage) -> String {
        let resource = language == .english ? "Privacy" : "Datenschutz"
        guard let file = Bundle.main.url(forResource: resource, withExtension: "md"),
              let text = try? String(contentsOf: file, encoding: .utf8) else {
            return language.extended(.privacyFallback)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var privacy: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Self.policy(in: language).components(separatedBy: "\n\n"), id: \.self) { part in
                    if part.hasPrefix("#") {
                        Text(String(part.drop(while: { $0 == "#" || $0 == " " }))).fontWeight(.semibold)
                    } else {
                        Text((try? AttributedString(markdown: part)) ?? AttributedString(part)).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
            .padding(.trailing, 10)
        }
        .frame(height: 290)
    }

    private func detail(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).fontWeight(.semibold)
            Text(body).foregroundStyle(.secondary)
        }
    }
}
