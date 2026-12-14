import SwiftUI

/// Shared loading/retry content; callers place it in their existing List or Form.
struct TripLibraryLoadStatus: View {
    @EnvironmentObject private var library: TripLibrary

    var body: some View {
        Group {
            if !library.isCurrentWorkspace {
                Text("The data workspace changed. Reopen this screen.")
                    .foregroundStyle(.secondary)
            } else {
                switch library.loadState {
                case .loading:
                    ProgressView("Loading saved routes…")
                        .accessibilityIdentifier("library.loading")
                case .failed:
                    VStack(alignment: .leading, spacing: 8) {
                        Text(library.error ?? "Saved routes could not be read. The original file was kept.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Retry loading saved routes") { library.retryLoading() }
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("library.retry")
                    }
                case .ready:
                    EmptyView()
                }
            }
        }
    }
}
