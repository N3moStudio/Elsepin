import XCTest
import UIKit

/// Baselines for the disposable validation host, not signed production startup.
/// Fixture preparation occurs before measured launches. Repeated launches are
/// fresh processes with warm simulator caches, not a reboot-cold launch or resume.
final class ElsepinPerformanceUITests: XCTestCase {
    private var app: XCUIApplication!
    private enum LaunchPhase: String {
        case fixture, framework, terminate, measureStart, launch, measureStop, verify
    }
    private var launchPhase: LaunchPhase?
    private var launchIteration = 0

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "home-professional-demo"
    }

    override func tearDownWithError() throws {
        app?.terminate()
        app = nil
    }

    override func record(_ issue: XCTIssue) {
        if let launchPhase {
            let message = issue.compactDescription.lowercased()
            let category: String
            if message.contains("failed to launch") || message.contains("terminated") {
                category = "app_process"
            } else if message.contains("launch event") || message.contains("launch metric") {
                category = "native_launch_event"
            } else if message.contains("metric") || message.contains("measurement") {
                category = "metric_collection"
            } else if message.contains("timed out") || message.contains("timeout") {
                category = "timeout"
            } else {
                category = "other"
            }
            // Only allowlisted classifications, phase and iteration are
            // published. XCTest still records the original issue and failure.
            print("ELSEPIN_LAUNCH_ISSUE phase=\(launchPhase.rawValue) iteration=\(min(launchIteration, 9)) type=\(issue.type.rawValue) category=\(category)")
        }
        super.record(issue)
    }

    private func seedFixture() {
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Map"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["validation.banner"].exists)
    }

    func testWarmValidationLaunchToResponsiveBaseline() {
        launchPhase = .fixture
        launchIteration = 0
        defer { launchPhase = nil }
        seedFixture()
        app.terminate()
        app.launchArguments.append("--preserve-performance-fixture")
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        options.invocationOptions = [.manuallyStart, .manuallyStop]
        // Native launch events are absent on some simulator runs. Always collect
        // a separately labelled clock around the synchronous launch call; never
        // present this automation-inclusive duration as native first-frame time.
        launchPhase = .framework
        measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true), XCTClockMetric()],
                options: options) {
            launchIteration += 1
            launchPhase = .terminate
            app.terminate() // Exclude termination and fixture seeding from both metrics.
            launchPhase = .measureStart
            startMeasuring()
            launchPhase = .launch
            let began = ProcessInfo.processInfo.systemUptime
            app.launch()
            let launchCallSeconds = ProcessInfo.processInfo.systemUptime - began
            launchPhase = .measureStop
            stopMeasuring()
            launchPhase = .verify
            XCTAssertTrue(app.tabBars.buttons["Map"].isSelected)
            XCTAssertTrue(app.staticTexts["validation.banner"].exists)
            // Preserve a diagnostic even if XCTest rejects inconsistent native
            // event counts at aggregation. This never substitutes for a metric.
            print("ELSEPIN_LAUNCH_CALL invocation=\(launchIteration) seconds=\(launchCallSeconds) includes_automation=true")
            launchPhase = .framework
        }
        print("PERFORMANCE_BASELINE warm_validation_launch iterations=3 fixture_seed_excluded=true production_entrypoint=false clock_includes_automation=true")
    }

    func testRepeatedTabJourneyBaseline() {
        seedFixture()
        let tabs = app.tabBars.firstMatch
        let settings = tabs.buttons["Settings"]
        let library = tabs.buttons["Library"]
        let map = tabs.buttons["Map"]
        func journey() {
            settings.tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
            XCTAssertTrue(settings.isSelected)
            library.tap()
            XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 10))
            XCTAssertTrue(library.isSelected)
            map.tap()
            XCTAssertTrue(app.staticTexts["Where to next?"].waitForExistence(timeout: 10))
            XCTAssertTrue(map.isSelected)
        }
        journey() // Measure warm repeats separately from first tab realization.
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(application: app),
                          XCTMemoryMetric(application: app)], options: options) {
            journey()
        }
        print("PERFORMANCE_BASELINE warm_tab_journey iterations=3 clock_includes_automation_and_waits=true physical_device=false")
    }

    func testFirstAndRepeatProductionMapZoomEmpty() throws {
        try measureFirstAndRepeatMapZoom(workload: "empty")
    }

    func testFirstAndRepeatProductionMapZoomPins() throws {
        try measureFirstAndRepeatMapZoom(workload: "pins")
    }

    func testFirstAndRepeatProductionMapZoomRoute() throws {
        try measureFirstAndRepeatMapZoom(workload: "route")
    }

    // Keep each first/repeat pair in the same app process. XCTest tears the
    // process down once after this workload, outside the measurement body.
    private func measureFirstAndRepeatMapZoom(workload: String) throws {
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "home-map-zoom-" + workload
        app.launch()
        let near = app.buttons["validation.mapZoom.near"]
        let wide = app.buttons["validation.mapZoom.wide"]
        let finish = app.buttons["validation.mapZoom.finishSample"]
        let settled = app.staticTexts["validation.mapZoom.settled"]
        let load = app.staticTexts["validation.mapZoom.workload"]
        let cameraRequests = app.staticTexts["validation.mapZoom.cameraRequests"]
        let sampleRequests = app.staticTexts["validation.mapZoom.sampleRequests"]
        func waitFor(_ label: XCUIElement, phase: String, check: String,
                     expected: ClosedRange<Int>, timeout: TimeInterval = 30) {
            // Resolve existence and the numeric value in one accessibility
            // snapshot. A late diagnostic read must never satisfy this check.
            let deadline = ProcessInfo.processInfo.systemUptime + timeout
            var observed: Int?
            func matches() -> Bool {
                observed = (try? label.snapshot()).flatMap { Int($0.label) }
                return observed.map(expected.contains) == true &&
                    ProcessInfo.processInfo.systemUptime <= deadline
            }
            var passed = matches()
            if !passed {
                let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in matches() }, object: nil)
                let remaining = deadline - ProcessInfo.processInfo.systemUptime
                if remaining > 0 {
                    passed = XCTWaiter.wait(for: [ready], timeout: remaining) == .completed
                }
            }
            reportZoomCheck(workload: workload, phase: phase, check: check,
                            expected: expected, observed: observed, passed: passed)
            XCTAssertTrue(passed, "Map zoom \(workload) / \(phase) / \(check)")
        }
        func requireHittable(_ button: XCUIElement, phase: String, check: String) {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                button.exists && button.isHittable
            }, object: nil)
            let passed = XCTWaiter.wait(for: [ready], timeout: 20) == .completed
            reportZoomCheck(workload: workload, phase: phase, check: check,
                            expected: 1...1, observed: passed ? 1 : 0, passed: passed)
            XCTAssertTrue(passed, "Map zoom \(workload) / \(phase) / \(check) is not hittable")
        }
        let expectedLoad = workload == "route" ? 80_000 : workload == "pins" ? 180 : 0
        waitFor(load, phase: "setup", check: "workload", expected: expectedLoad...expectedLoad)
        var reports: [ZoomReport] = []
        for (trial, phase) in ["first", "repeat"].enumerated() {
            let nearRequest = trial * 2 + 1
            let wideRequest = nearRequest + 1
            requireHittable(near, phase: phase, check: "near_target")
            near.tap()
            waitFor(cameraRequests, phase: phase, check: "near_request", expected: nearRequest...nearRequest, timeout: 5)
            waitFor(settled, phase: phase, check: "near_camera", expected: 401...1_599)
            requireHittable(wide, phase: phase, check: "wide_target")
            let started = ProcessInfo.processInfo.systemUptime
            wide.tap()
            let tapReturnedMilliseconds = milliseconds(since: started)
            var samples: [ZoomSample] = []
            var firstImage: CGImage?
            var finalImage: CGImage?
            var firstDetailedImage: CGImage?
            for _ in 0..<8 {
                let cameraAtTarget = (14_000.0...22_000.0).contains(Double(settled.label) ?? 0)
                let capturedFrom = milliseconds(since: started)
                let crop = try croppedMapScreenshot()
                let capturedTo = milliseconds(since: started)
                let score = try textureScore(crop)
                let detailed = cameraAtTarget && score >= 3
                samples.append(.init(capturedFromMilliseconds: capturedFrom,
                                     capturedToMilliseconds: capturedTo,
                                     cameraAtTarget: cameraAtTarget, texturedQuadrants: score,
                                     usefulContentProxy: detailed))
                if firstImage == nil { firstImage = crop }
                if detailed && firstDetailedImage == nil { firstDetailedImage = crop }
                finalImage = crop
                if capturedTo >= 6_000 { break }
                Thread.sleep(forTimeInterval: 0.4)
            }
            // Verify the request after image sampling so acknowledgement
            // polling does not hide blank frames at the start of a trial.
            waitFor(cameraRequests, phase: phase, check: "wide_request", expected: wideRequest...wideRequest, timeout: 5)
            waitFor(settled, phase: phase, check: "wide_camera", expected: 14_001...21_999)
            let pins = app.staticTexts["validation.mapZoom.visiblePins"]
            if workload == "pins" {
                waitFor(pins, phase: phase, check: "visible_pins", expected: 0...0)
            }
            requireHittable(finish, phase: phase, check: "finish_target")
            finish.tap()
            let sampleRequest = trial + 1
            waitFor(sampleRequests, phase: phase, check: "finish_request", expected: sampleRequest...sampleRequest, timeout: 5)
            let measuredUsage = (finish.value as? String).flatMap(ZoomProcessUsage.init)
            reportZoomCheck(workload: workload, phase: phase, check: "process_sample",
                            expected: 1...1, observed: measuredUsage == nil ? 0 : 1, passed: measuredUsage != nil)
            let usage = try XCTUnwrap(measuredUsage, "Invalid app process measurement for \(workload) / \(phase)")
            let name = "map-zoom-\(workload)-\(phase)"
            try retainPNG(firstImage, name: name + "-initial")
            if let firstDetailedImage { try retainPNG(firstDetailedImage, name: name + "-useful-proxy") }
            try retainPNG(finalImage, name: name + "-final")
            reports.append(.init(phase: phase, tapReturnedMilliseconds: tapReturnedMilliseconds,
                firstUsefulSampleByMilliseconds: samples.first(where: \.usefulContentProxy)?.capturedToMilliseconds,
                longestConsecutiveBlankSampleSpanMilliseconds: longestBlankSpan(samples),
                settledCameraDistance: settled.label, visiblePins: Int(pins.label),
                appProcessUsage: usage, samples: samples))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let evidence = XCTAttachment(data: try encoder.encode(reports), uniformTypeIdentifier: "public.json")
        evidence.name = "map-zoom-\(workload)-measurements"
        evidence.lifetime = .keepAlways
        add(evidence)
    }

    private func reportZoomCheck(workload: String, phase: String, check: String,
                                 expected: ClosedRange<Int>, observed: Int?, passed: Bool) {
        let value = observed.map { (0...50_000_000).contains($0) ? String($0) : "invalid" } ?? "unavailable"
        print("ELSEPIN_MAP_ZOOM workload=\(workload) phase=\(phase) check=\(check) min=\(expected.lowerBound) max=\(expected.upperBound) observed=\(value) result=\(passed ? "pass" : "fail")")
    }

    private struct ZoomSample: Codable {
        let capturedFromMilliseconds: Int
        let capturedToMilliseconds: Int
        let cameraAtTarget: Bool
        let texturedQuadrants: Int
        let usefulContentProxy: Bool
    }

    private struct ZoomReport: Codable {
        let phase: String
        let tapReturnedMilliseconds: Int
        let firstUsefulSampleByMilliseconds: Int?
        let longestConsecutiveBlankSampleSpanMilliseconds: Int?
        let settledCameraDistance: String
        let visiblePins: Int?
        let appProcessUsage: ZoomProcessUsage
        let samples: [ZoomSample]
    }

    private struct ZoomProcessUsage: Codable {
        let cpuStartMicroseconds: Int64
        let cpuEndMicroseconds: Int64
        let cpuUsedMicroseconds: Int64
        let peakRSSStartBytes: Int64
        let peakRSSEndBytes: Int64
        let intervalMicroseconds: Int64

        init?(_ value: String) {
            let fields = value.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.count == 5,
                  let startCPU = Int64(fields[0]), let endCPU = Int64(fields[1]),
                  let startRSS = Int64(fields[2]), let endRSS = Int64(fields[3]),
                  let duration = Int64(fields[4]),
                  startCPU >= 0, endCPU >= startCPU, startRSS > 0, endRSS >= startRSS,
                  duration > 0 else { return nil }
            cpuStartMicroseconds = startCPU
            cpuEndMicroseconds = endCPU
            cpuUsedMicroseconds = endCPU - startCPU
            peakRSSStartBytes = startRSS
            peakRSSEndBytes = endRSS
            intervalMicroseconds = duration
        }
    }

    private func milliseconds(since start: TimeInterval) -> Int {
        // Quantize to 50 ms. XCTest screenshot transport adds variable latency.
        Int((ProcessInfo.processInfo.systemUptime - start) * 20) * 50
    }

    private func croppedMapScreenshot() throws -> CGImage {
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let region = CGRect(x: width * 0.22, y: height * 0.42, width: width * 0.56, height: height * 0.14)
        return try XCTUnwrap(image.cropping(to: region.integral))
    }

    private func textureScore(_ image: CGImage) throws -> Int {
        let side = 64
        let context = try XCTUnwrap(CGContext(data: nil, width: side, height: side,
            bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(side), height: CGFloat(side)))
        let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        var edges = [0, 0, 0, 0]
        for y in 0..<(side - 1) {
            for x in 0..<(side - 1) {
                let offset = y * side + x
                if max(abs(Int(data[offset]) - Int(data[offset + 1])),
                       abs(Int(data[offset]) - Int(data[offset + side]))) >= 12 {
                    edges[(y / (side / 2)) * 2 + x / (side / 2)] += 1
                }
            }
        }
        return edges.filter { $0 >= 20 }.count
    }

    private func longestBlankSpan(_ samples: [ZoomSample]) -> Int? {
        var first: Int?
        var longest: Int?
        for sample in samples {
            if !sample.cameraAtTarget || sample.usefulContentProxy {
                first = nil
            } else {
                if first == nil { first = sample.capturedToMilliseconds }
                longest = max(longest ?? 0, sample.capturedToMilliseconds - (first ?? sample.capturedToMilliseconds))
            }
        }
        return longest
    }

    private func retainPNG(_ image: CGImage?, name: String) throws {
        let png = try XCTUnwrap(UIImage(cgImage: try XCTUnwrap(image)).pngData())
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
