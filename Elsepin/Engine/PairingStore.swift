import Foundation
import UniformTypeIdentifiers
import UIKit
import idevice

@MainActor
final class PairingStore: ObservableObject {
    @Published private(set) var hasPairingFile = false
    private var fileState = PairingFileState()
    @Published private(set) var unreadable = false
    @Published private(set) var revision: UUID
    private var recovery: PairingRecovery { PairingRecovery(live: pairingURL) }
    @Published private(set) var canRestorePairing = false
    @Published private(set) var hasRecoveryCopy = false
    @Published private(set) var previousPairingRestored = false
    @Published private(set) var isPairingVerified = false
    @Published var lastError: String?

    static let fileName = "rp_pairing_file.plist"
    static let supportedTypes: [UTType] = {
        var types: [UTType] = [
            .item,          // anything — sideloaded plists often lack a proper UTI
            .data,
            .propertyList,
            .xml,
        ]
        for ext in ["plist", "mobiledevicepairing", "mobiledevicepair"] {
            if let t = UTType(filenameExtension: ext) {
                types.append(t)
            }
        }
        if let custom = UTType("com.n3mostudio.shift.rppairing") {
            types.append(custom)
        }
        return types
    }()

    private var directoryURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pairing", isDirectory: true)
    }

    var pairingURL: URL {
        directoryURL.appendingPathComponent(Self.fileName)
    }

    var pairingPath: String { pairingURL.path }

    init() {
        revision = fileState.revision
        refresh()
        try? removeAbandonedStagingFiles()
    }

    func refresh(changed: Bool = false) {
        try? PairingFileImport.prepareDirectory(directoryURL)
        let url = pairingURL
        fileState.refresh(at: url, changed: changed, validate: Self.validate)
        let ready = fileState.status == .readable
        if fileState.status != .missing { try? PairingFileImport.excludeFromBackup(url) }
        if hasPairingFile != ready { hasPairingFile = ready }
        let invalid = fileState.status == .unreadable
        if unreadable != invalid { unreadable = invalid }
        let copy = recovery.hasCopy
        if hasRecoveryCopy != copy { hasRecoveryCopy = copy }
        let usable = copy && recovery.canRestore(validate: Self.validate)
        if canRestorePairing != usable { canRestorePairing = usable }
        if revision != fileState.revision {
            isPairingVerified = false
            previousPairingRestored = false
            revision = fileState.revision
        }
    }

    private static func validate(_ url: URL) throws {
        var handle: OpaquePointer?
        let error = url.path.withCString { rp_pairing_file_read($0, &handle) }
        defer { if let handle { rp_pairing_file_free(handle) } }
        if let error {
            idevice_error_free(error)
            throw PairingImportError.invalidContents
        }
        guard handle != nil else { throw PairingImportError.invalidContents }
    }

    func importPairing(from sourceURL: URL) throws {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessing { sourceURL.stopAccessingSecurityScopedResource() } }

        let file = try FileHandle(forReadingFrom: sourceURL)
        defer { try? file.close() }
        let data = try file.read(upToCount: PairingFileImport.maximumBytes + 1) ?? Data()
        try installPairingData(data)
    }

    /// LiveContainer / broken pickers: copy the plist text (or file) then paste here.
    func importPairingFromClipboard() throws {
        let board = UIPasteboard.general

        if let url = board.url ?? board.urls?.first {
            if url.isFileURL {
                try importPairing(from: url)
                return
            }
        }

        let candidates: [Data?] = [
            board.data(forPasteboardType: "com.apple.property-list"),
            board.data(forPasteboardType: UTType.propertyList.identifier),
            board.data(forPasteboardType: UTType.xml.identifier),
            board.data(forPasteboardType: UTType.data.identifier),
            board.string?.data(using: .utf8),
        ]

        guard let data = candidates.compactMap({ $0 }).first(where: { !$0.isEmpty }) else {
            throw PairingImportError.emptyClipboard
        }
        try installPairingData(data)
    }

    func removePairing() throws {
        PairOnDeviceService.cancelCurrentAttempt()
        try removeAbandonedStagingFiles()
        defer { refresh() }
        try recovery.removeAll()
        lastError = nil
    }

    func restorePreviousPairing() throws {
        PairOnDeviceService.cancelCurrentAttempt()
        try recovery.restore(validate: Self.validate)
        refresh(changed: true)
        previousPairingRestored = true
        lastError = nil
    }

    func rejectedPairing(_ checkedRevision: UUID) {
        guard revision == checkedRevision else { return }
        isPairingVerified = false
    }

    func verifiedPairing(_ checkedRevision: UUID) {
        guard revision == checkedRevision else { return }
        refresh()
        guard revision == checkedRevision, hasPairingFile else { return }
        isPairingVerified = true
        previousPairingRestored = false
        guard hasRecoveryCopy else { return }
        do {
            try recovery.discardCopy()
            canRestorePairing = false
            hasRecoveryCopy = false
            lastError = nil
        } catch {
            lastError = "The previous pairing could not be removed. Check the connection again."
        }
    }

    private func removeAbandonedStagingFiles() throws {
        // A canceled native worker can still write before its own final cleanup.
        guard !PairOnDeviceService.nativeWorkOutstanding else { return }
        try PairingFileImport.removeAbandonedStagingFiles(in: directoryURL)
    }

    func installOnDevicePairing(from stagedURL: URL) throws {
        let file = try FileHandle(forReadingFrom: stagedURL)
        defer { try? file.close() }
        let data = try file.read(upToCount: PairingFileImport.maximumBytes + 1) ?? Data()
        try installPairingData(data, replacingOnDeviceAttempt: true)
    }

    private func installPairingData(_ data: Data, replacingOnDeviceAttempt: Bool = false) throws {
        do {
            try recovery.replace(with: data, preserveCurrent: hasPairingFile, validate: Self.validate)
        } catch {
            refresh()
            throw error
        }
        refresh(changed: true)
        lastError = nil
        DeveloperLogStore.shared.record("pairing_file_installed", ["source": replacingOnDeviceAttempt ? "on_device" : "import"])
        if !replacingOnDeviceAttempt { PairOnDeviceService.cancelCurrentAttempt() }
    }
}

enum PairingImportError: LocalizedError {
    case emptyClipboard
    case invalidContents

    var errorDescription: String? {
        switch self {
        case .emptyClipboard:
            return "Clipboard is empty. Copy your RPPairing plist text (or the file), then try Paste again."
        case .invalidContents:
            return "That pairing file could not be read. Your existing pairing has not changed. Import the full RPPairing file and try again."
        }
    }
}
