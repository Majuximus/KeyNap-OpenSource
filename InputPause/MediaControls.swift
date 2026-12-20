import SwiftUI

enum ExtendedText: String, CaseIterable {
    case mediaKeys, all, none, selected, groupCount, groupsHelp, volume, brightness, playback
    case shortcuts, permission, setup, ready, failed, extendedLock, details, free, privacyFallback
    case lockEnded, faq, basicQuestion, basicAnswer, volumeQuestion, volumeAnswer
    case noAccess, unavailable, inactive, standardOnly, consequences, useStandard, lockAnyway, retryLock, retryHelp
    case accessQuestion, accessAnswer, limitsQuestion
}

extension AppLanguage {
    func extended(_ key: ExtendedText, _ arguments: CVarArg...) -> String {
        let bundle = Self.bundles[self] ?? Self.bundles[.english] ?? .main
        let format = bundle.localizedString(forKey: key.rawValue, value: nil, table: "Extended")
        return arguments.isEmpty ? format : String(format: format, arguments: arguments)
    }
}

extension SystemKeyAccess {
    func summary(in language: AppLanguage) -> String {
        if groups.isEmpty { return language.extended(.none) }
        if let issue { return language.extended(issue == .missingPermission ? .noAccess : .unavailable) }
        if groups == .all { return language.extended(.all) }
        return language.extended(.selected, groups.rawValue.nonzeroBitCount)
    }
}

struct ExtendedLockWarning: View {
    let issue: SystemKeyAccess.Issue
    let language: AppLanguage
    var details: (() -> Void)? = nil
    let setup: () -> Void
    @Environment(\.colorScheme) private var scheme

    private var title: String {
        if details != nil {
            return language.extended(.mediaKeys) + " · " + language.extended(issue == .missingPermission ? .noAccess : .unavailable)
        }
        return issue == .missingPermission ? language.extended(.permission, AppDelegate.displayName)
                                           : language.extended(.failed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            let heading = Label(title, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(scheme == .dark ? Color(red: 1, green: 0.79, blue: 0.51)
                                                 : Color(red: 0.60, green: 0.28, blue: 0))
            if let details {
                Button(action: details) {
                    HStack(spacing: 4) {
                        heading
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                heading
            }
            Text(language.extended(.consequences)).font(.callout)
            if issue == .missingPermission {
                Button(language.extended(.setup), action: setup)
            } else {
                Text(language.extended(.retryHelp)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct MediaControls: View {
    let access: SystemKeyAccess
    let language: AppLanguage
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(language.extended(.mediaKeys)).font(.headline)
            if let issue = access.issue {
                ExtendedLockWarning(issue: issue, language: language) {
                    access.requestPermission(openSettingsIfNeeded: true)
                }
            } else {
                Text(language.extended(.groupsHelp))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                option(.volume, .volume, "speaker.wave.2")
                Divider().padding(.leading, 32)
                option(.brightness, .brightness, "sun.max")
                Divider().padding(.leading, 32)
                option(.playback, .playback, "playpause")
                Divider().padding(.leading, 32)
                option(.shortcuts, .shortcuts, "command")
            }
            .padding(.horizontal, 12)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 16))
            if access.issue != nil {
                Button(language.extended(.useStandard)) { access.groups = [] }
                    .buttonStyle(.link).tint(accent)
            } else if access.permissionGranted && !access.groups.isEmpty {
                Label(language.extended(.ready), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(accent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func option(_ group: MediaKeys, _ title: ExtendedText, _ icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(access.issue == nil ? accent : .secondary)
                .frame(width: 22).accessibilityHidden(true)
            Text(language.extended(title)).accessibilityHidden(access.issue == nil)
            Spacer()
            if access.issue != nil {
                Text(language.extended(access.groups.contains(group) ? .inactive : .none))
                    .foregroundStyle(.secondary)
            } else {
                Toggle(language.extended(title), isOn: Binding(
                    get: { access.groups.contains(group) },
                    set: { access.setGroup(group, enabled: $0) }
                ))
                .labelsHidden().toggleStyle(.switch).tint(accent)
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: access.issue == nil ? .contain : .combine)
    }
}
