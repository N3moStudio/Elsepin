import Foundation
import NetworkExtension
import SwiftUI

struct DevelopmentVPNMapButton: View {
    @ObservedObject private var controller = DevelopmentTunnelController.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSettings = false

    private var symbol: String {
        switch controller.status {
        case .connected: return "lock.shield.fill"
        case .connecting, .reasserting, .disconnecting: return "clock"
        case .disconnected: return "shield.slash"
        case nil where controller.configurationKnown: return "shield.slash"
        default: return "questionmark.circle"
        }
    }

    var body: some View {
        Button { showSettings = true } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(controller.status == .connected ? ElsepinTheme.accent : Color.secondary)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("map.developmentVPN")
        .accessibilityLabel("Built-in VPN")
        .accessibilityValue(controller.statusText)
        .accessibilityHint("Opens connection details.")
        .onAppear { controller.refresh() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { controller.refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: .NEVPNStatusDidChange)) { _ in controller.updateStatus() }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                DevelopmentTunnelSettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showSettings = false } }
                    }
                #else
                ConnectionDetailsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showSettings = false } }
                    }
                #endif
            }
        }
    }
}
