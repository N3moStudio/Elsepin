import CryptoKit
import Foundation
import MetricKit

private protocol SystemReportSubscription: AnyObject {
    @MainActor func stop()
}

/// OS-generated evidence only. Reports may arrive later/on a later launch;
/// absence is NOT proof of a clean exit. Nothing is uploaded automatically.
@MainActor final class SystemDiagnosticCollector {
    static let shared = SystemDiagnosticCollector()
    private var subscription: (any SystemReportSubscription)?
#if ELSEPIN_UI_TESTING
    var collectingReports: Bool { subscription != nil }
#endif
    func update(recording: Bool) {
        guard recording else {
            // MetricKit warns that removing a subscriber during deallocation
            // can crash. Unsubscribe while the collector still owns it.
            subscription?.stop()
            subscription = nil
            return
        }
        guard subscription == nil else { return }
#if ELSEPIN_SDK26
        subscription = LegacySystemDiagnostics()
#else
        if #available(iOS 27.0, *) { subscription = ModernSystemDiagnostics() }
        else { subscription = LegacySystemDiagnostics() }
#endif
    }

    nonisolated static func save(_ data: Data, kind: String) {
        let log = DeveloperLogStore.shared
        guard log.enabled else { return }
        let id = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard let chunks = DiagnosticReportChunks.encode(data) else {
            log.record("system_report_omitted", ["report_id": id, "kind": kind,
                "bytes": String(data.count), "reason": "empty_or_exceeds_256_KiB"])
            return
        }
        log.record("system_report_begin", ["report_id": id, "kind": kind,
            "bytes": String(data.count), "parts": String(chunks.count), "encoding": "base64"])
        for (index, chunk) in chunks.enumerated() {
            log.record("system_report_part", ["report_id": id, "index": String(index), "data": chunk])
        }
        log.record("system_report_end", ["report_id": id, "parts": String(chunks.count)])
        log.maintenance(flush: true)
    }
}

#if !ELSEPIN_SDK26
@available(iOS 27.0, *)
@MainActor private final class ModernSystemDiagnostics: SystemReportSubscription {
    private let manager = MetricManager()
    private var tasks: [Task<Void, Never>] = []
    init() {
        let manager = manager
        tasks = [Task {
            for await report in manager.diagnosticReports {
                guard !Task.isCancelled else { return }
                if let data = try? JSONEncoder().encode(report) {
                    SystemDiagnosticCollector.save(data, kind: "diagnostic")
                }
            }
        }, Task {
            for await report in manager.metricReports {
                guard !Task.isCancelled else { return }
                if let data = try? JSONEncoder().encode(report) {
                    SystemDiagnosticCollector.save(data, kind: "daily_metrics")
                }
            }
        }]
    }
    func stop() { tasks.forEach { $0.cancel() } }
}
#endif

#if !ELSEPIN_SDK26
@available(iOS, introduced: 14.0, obsoleted: 27.0)
#endif
private final class LegacySystemDiagnostics: NSObject, MXMetricManagerSubscriber, SystemReportSubscription {
    override init() { super.init(); MXMetricManager.shared.add(self) }
    func stop() { MXMetricManager.shared.remove(self) }
    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for report in payloads { SystemDiagnosticCollector.save(report.jsonRepresentation(), kind: "diagnostic") }
    }
    func didReceive(_ payloads: [MXMetricPayload]) {
        for report in payloads { SystemDiagnosticCollector.save(report.jsonRepresentation(), kind: "daily_metrics") }
    }
}
