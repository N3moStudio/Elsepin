import Foundation

struct DeveloperSessionContext: Equatable {
    let provider: DevelopmentProvider
    let wifiInterface: String?
    let endpoint: String
    let pairingPath: String
    let pairingAttributes: PairingAttributes

    struct PairingAttributes: Equatable {
        let fileSystem: UInt64
        let fileNumber: UInt64
        let creationDate: Date
        let modificationDate: Date
        let size: UInt64
    }

    init?(endpoint: String, pairingPath: String, provider: DevelopmentProvider = .localDevVPN,
          wifiInterface: String? = nil) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: pairingPath),
              let fileSystem = attributes[.systemNumber] as? NSNumber,
              let fileNumber = attributes[.systemFileNumber] as? NSNumber,
              let creationDate = attributes[.creationDate] as? Date,
              let modificationDate = attributes[.modificationDate] as? Date,
              let size = attributes[.size] as? NSNumber else { return nil }
        self.provider = provider
        self.wifiInterface = wifiInterface
        self.endpoint = endpoint
        self.pairingPath = pairingPath
        self.pairingAttributes = PairingAttributes(fileSystem: fileSystem.uint64Value,
            fileNumber: fileNumber.uint64Value, creationDate: creationDate,
            modificationDate: modificationDate, size: size.uint64Value)
    }

    /// An authenticated handle never dials its bootstrap address again. Keep
    /// it available for Stop even if DHCP changed or Wi-Fi disappeared.
    func canReuse(_ connected: Self?) -> Bool {
        guard let connected, provider == connected.provider, wifiInterface == connected.wifiInterface,
              pairingPath == connected.pairingPath, pairingAttributes == connected.pairingAttributes else { return false }
        switch provider {
        case .directWiFi: return wifiInterface != nil
        case .builtIn: return connected.endpoint == DevelopmentProvider.builtInIP
        case .localDevVPN, .wireGuard, .clashMi: return endpoint == connected.endpoint
        }
    }
}

enum DeveloperSessionCommand {
    /// Only opening a new service needs the bootstrap transport. The command
    /// itself supplies the result on either path and is attempted at most once.
    static func run<Failure: Error>(
        requested: DeveloperSessionContext?, connected: DeveloperSessionContext?,
        discard: () -> Void, open: () -> Result<Void, Failure>,
        perform: () -> Result<Void, Failure>
    ) -> Result<Void, Failure> {
        if requested?.canReuse(connected) != true {
            discard()
            if case .failure(let error) = open() { return .failure(error) }
        }
        return perform()
    }
}
