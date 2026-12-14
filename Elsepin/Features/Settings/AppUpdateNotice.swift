import SwiftUI

struct AppUpdateNotice: View {
    let release: StableRelease
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                Label("Elsepin \(release.displayVersion) is available", systemImage: "arrow.down.circle")
                    .font(.headline).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.body.weight(.medium))
                        .foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Dismiss update notice")
                .accessibilityHint("Hides this release. A newer official release can appear later.")
            }
            Text("An official release is ready on GitHub.")
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Link(destination: release.url) {
                Label("More info", systemImage: "arrow.up.right")
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            .elsepinRowAction()
            .accessibilityHint("Opens this release’s notes and downloads on GitHub.")
        }.padding(.vertical, 4)
    }
}

struct AppUpdateStatusSection: View {
    @EnvironmentObject private var updates: AppUpdateController
    var body: some View {
        Section {
            Button {
                Task { await updates.checkNow() }
            } label: {
                HStack {
                    Label(updates.isChecking ? "Checking…" : "Check for updates now", systemImage: "arrow.clockwise")
                    Spacer()
                    if updates.isChecking { ProgressView().accessibilityLabel("Checking GitHub") }
                }.frame(minHeight: 44)
            }
            .buttonStyle(ElsepinActionStyle(kind: .secondary, immediatePress: true, compact: true))
            .disabled(updates.isChecking)
            .accessibilityIdentifier("updates.check")
            if let result = updates.manualResult {
                Text(result).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let release = updates.availableUpdate {
                releaseLink("Elsepin \(release.displayVersion) release details", destination: release.url)
            } else {
                releaseLink("Official releases on GitHub",
                            destination: URL(string: "https://github.com/N3moStudio/Elsepin-Releases/releases/latest")!)
            }
            if updates.state.lastCheckFailed {
                Text("Couldn’t check for updates. Try again when you have a connection.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let date = updates.state.lastChecked {
                LabeledContent("Last checked") { Text(date, format: .dateTime.month(.abbreviated).day().hour().minute()) }
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Software updates").accessibilityAddTraits(.isHeader)
                Divider().overlay(Color.primary.opacity(0.18)).accessibilityHidden(true)
            }
        } footer: {
            Text("Checks official releases when you open Elsepin. You choose when to download.")
        }
        .elsepinSettingsRows()
    }

    private func releaseLink(_ title: String, destination: URL) -> some View {
        Link(destination: destination) {
            HStack(spacing: 10) {
                Text(title).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right").accessibilityHidden(true)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ElsepinTheme.accent)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("updates.releaseLink")
    }
}

#Preview("Official update") {
    List {
        Section {
            AppUpdateNotice(release: StableRelease(id: 1, tag: "v2.6.0", url: URL(string: "https://github.com/N3moStudio/Elsepin-Releases/releases/tag/v2.6.0")!), dismiss: {})
        }.elsepinSettingsRows()
    }.elsepinSettingsScreen()
}
