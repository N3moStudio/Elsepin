import SwiftUI

struct GPXImportReviewView: View {
    @ObservedObject var model: GPXImportReviewModel
    var reviewingDuringTrip = false
    var onChooseAnother: (() -> Void)? = nil
    var onImport: (GPXSelection) -> Void
    var body: some View {
        NavigationStack {
            List {
                if model.loading {
                    ProgressView("Reading GPX…").accessibilityIdentifier("gpx.loading")
                } else if let error = model.error {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Couldn’t read this GPX")
                                .elsepinTitle(.headline, fallbackWeight: .semibold)
                                .accessibilityAddTraits(.isHeader)
                            Text(error).elsepinSupportingText()
                                .accessibilityIdentifier("gpx.error")
                        }
                        .padding(.vertical, 4)
                        if let onChooseAnother {
                            Button("Choose another file", systemImage: "folder", action: onChooseAnother)
                                .accessibilityIdentifier("gpx.chooseAnother")
                        }
                        Button("Try again", systemImage: "arrow.clockwise") { model.retry() }
                            .accessibilityHint("Reads the same file again.")
                            .accessibilityIdentifier("gpx.retry")
                    }
                } else if let document = model.document {
                    Section("Path") {
                        Picker("Path", selection: $model.pathIndex) {
                            ForEach(Array(document.paths.enumerated()), id: \.offset) { index, path in
                                Text(path.name).tag(index)
                            }
                        }.accessibilityIdentifier("gpx.path")
                        if let path = model.selectedPath, path.hasGaps {
                            Picker("Sections", selection: $model.segmentIndex) {
                                ForEach(path.segments.indices, id: \.self) { index in
                                    Text("Section \(index + 1)").tag(index)
                                }
                                Text("Connect all sections").tag(-1)
                            }.accessibilityIdentifier("gpx.sections")
                            Text(model.segmentIndex == -1
                                 ? "Gaps will be connected with straight lines. These connections aren't verified roads or paths."
                                 : "This track has separate sections. Choose one, or explicitly connect them.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        if model.selectedPath?.kind == .waypoints {
                            Text("Waypoints will be connected in file order with straight lines, not road directions.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Text("\(model.selectedPoints.count) points").foregroundStyle(.secondary)
                    }
                    Section {
                        Button("Use this path") { if let selection = model.takeSelection() { onImport(selection) } }
                            .disabled(!model.canImport).accessibilityIdentifier("gpx.apply")
                    } footer: {
                        Text(reviewingDuringTrip ? "Preview the path without changing your current route." : "Review the path in the planner before you start. Your saved routes stay unchanged.")
                    }
                }
            }
            .elsepinSettingsScreen()
            .navigationTitle("Import GPX")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { model.cancel() }.accessibilityIdentifier("gpx.cancel")
            } }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in model.interrupt() }
    }
}
