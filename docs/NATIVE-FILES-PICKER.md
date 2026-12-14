# Native Files picker for Arithvale and Tendelm

Elsepin uses two native entry points. Pairing uses UIKit's `UIDocumentPickerViewController` in copy mode with broad type filters. GPX and JSON backups use SwiftUI's `fileImporter` with format-specific filters and generic fallbacks. Both patterns let Files select the item and let the app validate its contents. This handoff is based on Elsepin Build 103 source commit `984685245be4d2ae6f0862890bf3a7465275a7f9`.

## Copy-mode picker

Use this wrapper where a known-valid file appears dimmed or unavailable because the provider reports a generic file type. Paste the following into one Swift file. The example reads small, bounded files and shows a preview. For a real import, make the decoder return the app's own typed preview and have a separate confirmation apply it.

```swift
import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct NativeFilesPicker: UIViewControllerRepresentable {
    let types: [UTType]
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: types,
            asCopy: true
        )
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        return picker
    }

    func updateUIViewController(
        _ controller: UIDocumentPickerViewController,
        context: Context
    ) {
        context.coordinator.onPick = onPick
        context.coordinator.onCancel = onCancel
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var onPick: (URL) -> Void
        var onCancel: () -> Void

        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(
            _ controller: UIDocumentPickerViewController,
            didPickDocumentsAt urls: [URL]
        ) {
            guard let url = urls.first else { onCancel(); return }
            onPick(url)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}

enum NativeImport {
    static func types(for extensions: [String], fallbacks: [UTType]) -> [UTType] {
        let specific = extensions.flatMap {
            UTType.types(tag: $0, tagClass: .filenameExtension, conformingTo: nil)
        }
        var seen = Set<String>()
        return (specific + fallbacks).filter { seen.insert($0.identifier).inserted }
    }

    static func readSmallCopy(_ url: URL, limit: Int) throws -> Data {
        precondition(limit > 0 && limit < Int.max)
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }

        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true else { throw CocoaError(.fileReadUnknown) }
        if let size = info.fileSize, size > limit { throw CocoaError(.fileReadTooLarge) }

        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var bytes = Data()
        while let chunk = try file.read(upToCount: min(64 * 1024, limit - bytes.count + 1)),
              !chunk.isEmpty {
            guard chunk.count <= limit - bytes.count else {
                throw CocoaError(.fileReadTooLarge)
            }
            bytes.append(chunk)
        }
        return bytes
    }
}

struct JSONImportExample: View {
    private struct ExampleDocument: Decodable {
        let title: String
    }

    @State private var showingPicker = false
    @State private var preview: String?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading) {
            Button("Choose file") {
                message = nil
                showingPicker = true
            }
            if let preview { Text(preview) }
            if let message { Text(message).foregroundStyle(.secondary) }
        }
        .sheet(isPresented: $showingPicker) {
            NativeFilesPicker(
                types: NativeImport.types(for: ["json"], fallbacks: [.json, .text, .data, .item]),
                onPick: { url in
                    showingPicker = false
                    do {
                        let bytes = try NativeImport.readSmallCopy(url, limit: 1_048_576)
                        preview = try JSONDecoder().decode(ExampleDocument.self, from: bytes).title
                        message = nil
                    } catch {
                        message = "Couldn't import the selected document. \(error.localizedDescription)"
                    }
                },
                onCancel: { showingPicker = false }
            )
            .ignoresSafeArea()
        }
    }
}
```

Attach the presentation to a stable parent outside conditional rows. The copy-mode file URL is for the current import. Read or stage it promptly and persist your own validated data if needed later. A false security-scope return can be normal for a readable local copy. Always balance a successful start with a stop. For potentially slow or large files, keep the access lease alive until coordinated background reading finishes, cancel on leaving the screen and ignore results from stale requests. The small-copy example keeps I/O synchronous and is intended for small files already copied locally.

## Apply it to each app

| Import job | Picker and validation |
| --- | --- |
| Arithvale encrypted backup | Keep `BackupInputModel` as the owner of preparation and review. In `Sources/Calc84/BackupChooserView.swift`, the stable `BackupPickerPresentation` already distinguishes file and folder requests. If file selection fails for generic provider items, bridge only the file branch to the wrapper and feed its URL into the existing pick handler as `.success([url])` with the captured request. Keep request-ID checks and the folder path using its existing `.folder` importer. Validate the encrypted envelope and authenticate/decrypt with the existing app logic before review or commit. |
| Tendelm | Supply Tendelm's actual file extensions and declared UTTypes. Try a narrow set first, then include `.data` and `.item` if a provider labels valid files generically. Call the real decoder on bounded contents and validate format ID/version and required fields before review. Preserve the previous document on cancel or failure. For a one-file replacement, write a unique sibling staging file, validate it, then move or replace it with FileManager. |
| SwiftUI alternative | Call `.fileImporter(isPresented:allowedContentTypes:allowsMultipleSelection:onCompletion:onCancellation:)` with the same type list, and use `.fileDialogBrowserOptions(.displayFileExtensions)` when available for the deployment target. Keep cancel distinct from failure and hold scope across any async work. |

## Exact Elsepin paths

Paths below are relative to the Elsepin repository at the build commit. The generic wrapper above is an adaptation. The source paths point to the original implementations.

| Piece | Exact source and behavior |
| --- | --- |
| Pairing picker and presentation | `Locus/Support/PairingDocumentPicker.swift` contains the original wrapper. `Locus/Features/Setup/SetupFlowView.swift` and `Locus/Features/Settings/SettingsView.swift` present it via `.sheet`, dismiss on pick or cancel, recheck the pairing-change guard on pick and show an error in the parent. |
| Pairing types and access | `Locus/Engine/PairingStore.swift` accepts `.item`, `.data`, `.propertyList`, `.xml`, filename-derived types for `plist`, `mobiledevicepairing`, and `mobiledevicepair`, plus `com.n3mostudio.shift.rppairing` if recognized. It opens a security scope when granted and reads up to 1 MiB plus one byte. The file lives in the app's Application Support `Pairing` directory after installation. |
| Pairing staging | `Shared/PairingFileImport.swift` checks the 1 MiB bound and dictionary-shaped property list, stages a random sibling with iOS file protection and owner-only permissions, calls the vendor decoder supplied by `PairingStore`, then replaces or moves the verified file. It defers cleanup. The app updates pairing revision only after install succeeds. |
| GPX | `Locus/Support/ImportFileTypes.swift` gathers all installed `gpx` extension types and falls back to the declared GPX type, XML, text, data and item. `Locus/Features/Routes/RoutePlannerSheet.swift` uses SwiftUI's importer, then opens review. `Shared/GPXDocument.swift` reads a bounded regular file on a cancellable worker, coordinates the read and validates the GPX with a 32 MiB and 100,000-point cap. |
| JSON backup | `Locus/Features/Settings/LibraryBackupView.swift` uses the SwiftUI single-selection importer with explicit cancellation handling. `Locus/Support/LibraryBackupInput.swift` retains an access lease until the worker finishes and drops stale results. `Shared/BackupImportReader.swift` and `Shared/LibraryBackup.swift` bound the read to 32 MiB and prepare the verified preview for selective review. JSON, text, data and item fallbacks support generic providers. |
| Coordination | `Shared/ImportFileReadCoordinator.swift` wraps a cancellable `NSFileCoordinator` read. Prefer this pattern for provider-backed URLs or asynchronous reads. |

## Test against the real Files UI

The Elsepin reference is `Validation/UITests/ElsepinBackupUITests.swift`. Use its `prepareFilesProvider`, `openLocalFilesStorage`, `localStorageTitle`, `filesItem`, `selectVisibleFile`, `saveToLocalFiles`, and `exportValidationFixture` helpers as a template. These query the actual out-of-process picker from XCTest. System accessibility identifiers are simulator-version details.

1. Install the test app in a disposable simulator. The native validation workflow at `.github/workflows/validate-native.yml` first launches `com.apple.DocumentsApp` using `xcrun simctl launch "$SIMULATOR_UDID" com.apple.DocumentsApp` and queries the app groups using `xcrun simctl get_app_container "$SIMULATOR_UDID" com.apple.DocumentsApp groups`. A successful shell launch is only warmup.
2. In XCTest, activate Files using `XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")`. Wait for Browse, tap into the provider list, open **On My iPhone**, and verify the current navigation title. A back button can have the same label, so exclude `BackButton` from the title match. Reactivate the app and wait for its ready control.
3. Seed fixtures by exporting through the real Files UI in the same simulator, or provide test files through a supported app fixture route. Elsepin's workflow starts `scripts/stage_validation_backup.py` to observe real exports. Exercise the app's own **Choose file** and navigate the system picker back to the intended provider root.
4. Wait for `FullDocumentManagerViewControllerNavigationBar`, then for the enabled file cell. Accept a label with the filename or stem since Files may omit an extension or append accessibility metadata. Avoid fixtures with ambiguous duplicate stems. Tap a hittable thumbnail in grid mode or the upper portion of the cell, then wait for either the app's result screen or an enabled **Open** button. Tap **Open** only when present. Assert the actual review or rejection in the app.
5. Test cancel and reopen, a valid file reported as generic, malformed and oversized input, and persistence after accepting and relaunching. Verify rejection, cancellation and a failed decoder leave the existing document intact. Run a separate check on a physical device with each supported external provider before claiming compatibility.

## Evidence and limits

- The Elsepin pairing UI scenario in `Validation/UITests/ElsepinFlowUITests.swift` opens and cancels the UIKit picker from setup and confirms the app stays unpaired. Positive pairing-file validation belongs to the parser/vendor-decoder path and real-device testing.
- The historical Elsepin native validation run [45563634593](https://github.com/HonorableLordFishy/Elsepin/actions/runs/45563634593) ran the GPX and JSON journeys against the real **On My iPhone** provider in an iPhone 17 simulator. Tests exercised GPX export and reimport, JSON selective restore and relaunch, malformed files, a GPX without an extension reported as generic data, and cancel/reopen. A 90,000-point GPX was the largest Files import measured and reopened after relaunch.
- The reusable Swift snippet is adapted from the source and has no separate native build result. The documented simulator evidence covers local Files storage and the tested app revisions. Test iCloud Drive and third-party providers separately.

## Original code at the tested revision

- [Full UIKit picker](https://github.com/HonorableLordFishy/Elsepin/blob/984685245be4d2ae6f0862890bf3a7465275a7f9/Locus/Support/PairingDocumentPicker.swift)
- [Setup presentation and callbacks](https://github.com/HonorableLordFishy/Elsepin/blob/984685245be4d2ae6f0862890bf3a7465275a7f9/Locus/Features/Setup/SetupFlowView.swift)
- [Pairing type list and import](https://github.com/HonorableLordFishy/Elsepin/blob/984685245be4d2ae6f0862890bf3a7465275a7f9/Locus/Engine/PairingStore.swift)
- [Validate and replace a pairing file](https://github.com/HonorableLordFishy/Elsepin/blob/984685245be4d2ae6f0862890bf3a7465275a7f9/Shared/PairingFileImport.swift)
- [Type filters for GPX and backups](https://github.com/HonorableLordFishy/Elsepin/blob/984685245be4d2ae6f0862890bf3a7465275a7f9/Locus/Support/ImportFileTypes.swift)
- [Native Files XCTest helpers and journeys](https://github.com/HonorableLordFishy/Elsepin/blob/984685245be4d2ae6f0862890bf3a7465275a7f9/Validation/UITests/ElsepinBackupUITests.swift)
- [Simulator provider warmup](https://github.com/HonorableLordFishy/Elsepin/blob/984685245be4d2ae6f0862890bf3a7465275a7f9/.github/workflows/validate-native.yml)
