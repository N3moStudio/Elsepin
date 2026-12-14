import UIKit
import SwiftUI
import UniformTypeIdentifiers
import MapKit

struct MapShareCard: View {
    let providers: [NSItemProvider]
    let finish: (Bool) -> Void
    @State private var item: SharedMapLink?
    @State private var issue: String?
    @State private var saved = false
    @State private var writing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Elsepin", systemImage: "map.fill").font(.headline)
                Spacer()
                if !saved { Button("Cancel") { finish(false) }.disabled(writing) }
            }
            Spacer(minLength: 8)
            if let issue {
                Text("Couldn’t save link").font(.title2.bold())
                Text(issue).foregroundStyle(.secondary)
            } else if saved {
                Label("Saved for review", systemImage: "checkmark.circle.fill").font(.title2.bold())
                Text("Open Elsepin to review your place or route. Sharing leaves your location unchanged.")
                    .foregroundStyle(.secondary)
            } else if let item {
                Text("Save this \(item.provider) link?").font(.title2.bold())
                Text("Review it in Elsepin within 24 hours. The link stays on this iPhone until you review or discard it.")
                    .foregroundStyle(.secondary)
            } else {
                ProgressView("Reading shared link…")
            }
            Spacer(minLength: 8)
            if item != nil || issue != nil {
                Button {
                    if saved || issue != nil { finish(saved) } else { save() }
                } label: {
                    Text(saved || issue != nil ? "Done" : "Save for review")
                        .font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 36)
                }.buttonStyle(.borderedProminent).tint(Color(red: 0.16, green: 0.23, blue: 0.26)).disabled(writing)
            }
        }
        .padding(24)
        .task {
            guard item == nil, issue == nil else { return }
            guard SharedMapInbox.current != nil else {
                issue = "Shared storage is unavailable. In Elsepin, open Plan a route and paste the link under Import from Maps."
                return
            }
            let link = await Self.read(providers)
            guard !Task.isCancelled else { return }
            if let link { item = link }
            else { issue = "Share one place or directions from Google Maps or Apple Maps." }
        }
    }

    private func save() {
        guard !writing, let item, let inbox = SharedMapInbox.current else { return }
        writing = true
        defer { writing = false }
        do {
            try inbox.save(item)
            saved = true
        } catch SharedMapInbox.Problem.full {
            issue = "Review or discard a pending link in Elsepin first."
        } catch {
            issue = "Open Elsepin and paste the link under Plan a route → Import from Maps."
        }
    }

    private static func read(_ providers: [NSItemProvider]) async -> SharedMapLink? {
        for type in [UTType.url.identifier, "com.apple.mapkit.map-item", UTType.plainText.identifier] {
            let matches = providers.filter { provider in
                if type == UTType.url.identifier, provider.canLoadObject(ofClass: NSURL.self) { return true }
                if type == UTType.plainText.identifier, provider.canLoadObject(ofClass: NSString.self) { return true }
                return provider.hasItemConformingToTypeIdentifier(type)
            }
            guard matches.count <= 1 else { return nil }
            guard let provider = matches.first else { continue }
            if Task.isCancelled { return nil }
            // NSItemProvider(object:) may supply a typed NSURL or NSString and
            // no useful untyped loadItem payload. Request its native class first.
            if type == UTType.url.identifier, provider.canLoadObject(ofClass: NSURL.self) {
                let native: SharedMapLink? = await withCheckedContinuation { continuation in
                    provider.loadObject(ofClass: NSURL.self) { object, _ in
                        continuation.resume(returning: (object as? URL).flatMap { SharedMapLink($0.absoluteString) })
                    }
                }
                if let native { return native }
            }
            if type == UTType.plainText.identifier, provider.canLoadObject(ofClass: NSString.self) {
                let native: SharedMapLink? = await withCheckedContinuation { continuation in
                    provider.loadObject(ofClass: NSString.self) { object, _ in
                        continuation.resume(returning: (object as? String).flatMap { SharedMapLink($0) })
                    }
                }
                if let native { return native }
            }
            guard !Task.isCancelled else { return nil }
            // Legacy extensions may offer data, plain text, or a MapKit item.
            let link: SharedMapLink? = await withCheckedContinuation { continuation in
                provider.loadItem(forTypeIdentifier: type, options: nil) { value, _ in
                    var result: SharedMapLink?
                    if let url = value as? URL { result = SharedMapLink(url.absoluteString) }
                    else if let text = value as? String { result = SharedMapLink(text) }
                    else if let data = value as? Data, data.count <= SharedMapLink.maxBytes,
                            let text = String(data: data, encoding: .utf8) { result = SharedMapLink(text) }
                    else if let map = value as? MKMapItem {
                        let point = map.placemark.coordinate
                        if CLLocationCoordinate2DIsValid(point), !map.isCurrentLocation {
                            result = SharedMapLink("https://maps.apple.com/place?coordinate=\(point.latitude),\(point.longitude)")
                        }
                    }
                    continuation.resume(returning: result)
                }
            }
            if let link { return link }
        }
        return nil
    }
}
