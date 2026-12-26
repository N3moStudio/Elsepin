import XCTest
@testable import SessionPresentation

final class SpeedUnitTests: XCTestCase {
    func testSliderTracksFingerThroughReversalsAndRepeatedSamples() throws {
        for rtl in [false, true] {
            let drag = SpeedSliderDrag(startX: rtl ? 25 : 200, startFraction: 1,
                                       minimumX: rtl ? 207 : 18, maximumX: rtl ? 18 : 207)
            // Grab seven points off center, pause twice, then change direction.
            let xs: [CGFloat] = [200, 172, 109, 109, 67, 42, 42, 108, 165, 220, 0]
            let f = try xs.map { try XCTUnwrap(drag.fraction(at: rtl ? 225 - $0 : $0)) }
            XCTAssertEqual(f[0], 1)
            XCTAssertEqual(f[2], 1 - 91.0 / 189.0, accuracy: 0.0001)
            XCTAssertEqual(f[2], f[3])
            XCTAssertEqual(f[5], f[6])
            XCTAssertEqual(f[9], 1)
            XCTAssertEqual(f[10], 0)
            for mode in TravelMode.allCases {
                for unit in SpeedUnit.allCases {
                    let range = unit.range(for: mode)
                    let speeds = f.map { unit.selectedMPH(range.lowerBound + $0 * (range.upperBound - range.lowerBound), mode: mode) }
                    XCTAssertEqual(Array(speeds[0...6]), speeds[0...6].sorted(by: >))
                    XCTAssertEqual(Array(speeds[6...9]), speeds[6...9].sorted())
                    XCTAssertGreaterThan(speeds[7], speeds[6])
                }
            }
            XCTAssertNil(drag.fraction(at: .nan))
        }
        XCTAssertNil(SpeedSliderDrag(startX: 0, startFraction: 0, minimumX: 0, maximumX: 0).fraction(at: 1))
    }

    func testFastReleasesUseActualThumbTravelInBothDirections() {
        func release(_ start: CGFloat, _ end: CGFloat, rtl: Bool = false, dy: CGFloat = 0) -> SpeedSliderEndpoint? {
            SpeedSliderEndpoint.reached(from: CGPoint(x: start, y: 0), to: CGPoint(x: end, y: dy),
                                        minimumX: rtl ? 207 : 18, maximumX: rtl ? 18 : 207)
        }
        // iPhone 17 simulator, 224.7 pt slider. The reverse sweep ended
        // near x=2.2 even when the raw thumb stopped at 1.3 or 2.9 mph.
        XCTAssertEqual(release(206.88, 2.20), .minimum)
        XCTAssertEqual(release(134.86, 222.40), .maximum)
        XCTAssertEqual(release(206.88, 2.20, rtl: true), .maximum)
        XCTAssertEqual(release(134.86, 222.40, rtl: true), .minimum)
        XCTAssertEqual(release(120, 18), .minimum)
        XCTAssertEqual(release(120, 207), .maximum)
        XCTAssertNil(release(206, 19))
        XCTAssertNil(release(18, 206))
        XCTAssertNil(release(15, 14))
        XCTAssertNil(release(10, 16))
        XCTAssertNil(release(20, 14, dy: 80))
        XCTAssertNil(release(.nan, 2))
        XCTAssertNil(SpeedSliderEndpoint.reached(from: .zero, to: CGPoint(x: 500, y: 0),
                                                minimumX: 0, maximumX: 0))
    }

    func testStretchLengthIsSeparateFromRoutePositionOnEitherSideOfUTurn() {
        let mile = 1609.344
        let before = RoadSpeedProfile.Span(start: 4.1 * mile, end: 4.4 * mile, metresPerSecond: nil)
        let after = RoadSpeedProfile.Span(start: before.end, end: 6.8 * mile, metresPerSecond: nil)
        for instruction in ["Make a U-turn", "Make a U‑turn.", "U turn"] {
            let turns: [Double: RoadStretchLabel.Landmark] = [before.end: .direction(instruction)]
            let first = RoadStretchLabel(before, landmarks: turns, unit: .mph)
            XCTAssertEqual(first.title, "Before the U-turn")
            XCTAssertEqual(first.length, "0.30 mi long")
            XCTAssertEqual(first.position, "Starts 4.10 mi into the trip")
            let second = RoadStretchLabel(after, landmarks: turns, unit: .mph)
            XCTAssertEqual(second.title, "After the U-turn")
            XCTAssertEqual(second.length, "2.40 mi long")
        }
    }

    func testStretchDescriptionPreservesPlaceNamesAndShortDistances() {
        let span = RoadSpeedProfile.Span(start: 1000, end: 1006, metresPerSecond: nil)
        let gap = RoadStretchLabel(span, landmarks: [:], unit: .kilometersPerHour)
        XCTAssertEqual(gap.title, "Starts 1.00 km into the trip")
        XCTAssertEqual(gap.length, "6 m long")
        XCTAssertNil(gap.position)
        XCTAssertEqual(RoadStretchLabel(span, landmarks: [1000: .stop("U-Turn")], unit: .mph).title, "After U-Turn")
        XCTAssertEqual(RoadStretchLabel(span, landmarks: [1006: .stop("Bay")], unit: .mph).title, "Before Bay")
        XCTAssertEqual(RoadStretchLabel(span, landmarks: [1000: .direction("Gira a la derecha")], unit: .mph).title,
                       "Gira a la derecha")
    }

    func testDriveSummaryExplainsOnlyAnAppliedLowerLimit() {
        let recorded = 4023.0 / 360 // 25 mph as stored in a recorded map
        for unit in SpeedUnit.allCases {
            func summary(_ target: Double, limit: Double?, manual: Bool = false) -> String {
                DriveSpeedSummary.text(targetMPH: target, manual: manual, limit: limit, unit: unit)
            }
            let mapped = unit.formatted(mph: SpeedConversion.mph(metresPerSecond: recorded))
            XCTAssertEqual(summary(30, limit: recorded), "Road limit · \(mapped)")
            XCTAssertEqual(summary(25, limit: recorded), "Driving speed · \(unit.formatted(mph: 25))")
            XCTAssertEqual(summary(20, limit: recorded), "Driving speed · \(unit.formatted(mph: 20))")
            XCTAssertEqual(summary(25, limit: SpeedConversion.metresPerSecond(mph: 25)),
                           "Driving speed · \(unit.formatted(mph: 25))")
            XCTAssertEqual(summary(30, limit: recorded, manual: true), "Manual · \(unit.formatted(mph: 30))")
            XCTAssertEqual(summary(30, limit: nil), "No mapped limit · \(unit.formatted(mph: 30))")
            XCTAssertEqual(summary(30, limit: nil, manual: true), "Manual · \(unit.formatted(mph: 30))")
        }
    }

    func testEveryWholeSecondThrough24HoursHasLosslessComponents() {
        for total in 0...86_400 {
            let seconds = Double(total)
            let hours = StopDuration.value(.hours, in: seconds)
            let minutes = StopDuration.value(.minutes, in: seconds)
            let remainder = StopDuration.value(.seconds, in: seconds)
            XCTAssertEqual(hours * 3600 + minutes * 60 + remainder, total)
            XCTAssertTrue(StopDuration.isValid(seconds))
        }
    }
    func testEditingDurationComponentsPreservesOtherUnitsAndCaps24Hours() {
        XCTAssertEqual(StopDuration.replacing(.minutes, in: 3661, with: 30), 5401)
        XCTAssertEqual(StopDuration.replacing(.seconds, in: 3661, with: 59), 3719)
        XCTAssertEqual(StopDuration.replacing(.hours, in: 3661, with: 24), 86_400)
        XCTAssertEqual(StopDuration.replacing(.hours, in: 86_400, with: 23), 82_800)
        XCTAssertEqual(StopDuration.replacing(.minutes, in: 86_400, with: 1), 86_400)
        XCTAssertEqual(StopDuration.replacing(.seconds, in: 0, with: Int.max), 59)
        XCTAssertEqual(StopDuration.replacing(.hours, in: 3661, with: Int.min), 61)
    }
    func testLongDurationLabelsAndUnclampedRouteTotals() {
        XCTAssertEqual(StopDuration.label(3600), "1 hr")
        XCTAssertEqual(StopDuration.label(3601), "1 hr 1 sec")
        XCTAssertEqual(StopDuration.label(86_399), "23 hr 59 min 59 sec")
        XCTAssertEqual(StopDuration.label(86_400), "24 hr")
        XCTAssertEqual(StopDuration.formatted(172_815), "48 hr 15 sec")
        XCTAssertEqual(StopDuration.formatted(0), "0 sec")
        XCTAssertFalse(StopDuration.isValid(86_401))
        XCTAssertFalse(StopDuration.isValid(.nan))
        XCTAssertFalse(StopDuration.isValid(-1))
    }
    func testExactConversionsAndPhysicalLimits() {
        XCTAssertEqual(SpeedUnit.kilometersPerHour.value(fromMPH: 60), 96.56064, accuracy: 1e-10)
        XCTAssertEqual(SpeedConversion.metresPerSecond(mph: 1), 0.44704, accuracy: 1e-10)
        let mph = SpeedUnit.kilometersPerHour.mph(from: 36)
        XCTAssertEqual(SpeedConversion.metresPerSecond(mph: mph), 10, accuracy: 1e-10)
        for mode in TravelMode.allCases {
            let range = SpeedUnit.kilometersPerHour.range(for: mode)
            XCTAssertEqual(SpeedUnit.kilometersPerHour.mph(from: range.lowerBound), mode.speedRangeMPH.lowerBound, accuracy: 1e-10)
            XCTAssertEqual(SpeedUnit.kilometersPerHour.mph(from: range.upperBound), mode.speedRangeMPH.upperBound, accuracy: 1e-10)
        }
    }

    func testMetricSelectionUsesMetricGridAndRejectsInvalidSpeed() {
        let unit = SpeedUnit.kilometersPerHour
        XCTAssertEqual(unit.value(fromMPH: unit.selectedMPH(36.1, mode: .drive)), 36, accuracy: 1e-10)
        XCTAssertEqual(unit.value(fromMPH: unit.selectedMPH(4.24, mode: .walk)), 4.2, accuracy: 1e-10)
        XCTAssertEqual(unit.selectedMPH(-10, mode: .drive), 1)
        XCTAssertEqual(unit.selectedMPH(1000, mode: .drive), 90)
        XCTAssertEqual(unit.selectedMPH(.nan, mode: .drive), TravelMode.drive.defaultSpeedMPH)
    }

    func testRepeatedConversionsDoNotRoundSavedSpeeds() {
        for initial in [1.0, 3.14159, 15.0, 22.369362920544, 85.0, 89.0, 90.0] {
            var speed = initial
            for _ in 0..<1000 {
                speed = SpeedUnit.kilometersPerHour.mph(from: SpeedUnit.kilometersPerHour.value(fromMPH: speed))
            }
            XCTAssertEqual(speed, initial, accuracy: 1e-10)
        }
    }

    func testDriveCanSelectBothPhysicalEndpointsInEitherUnit() {
        for unit in SpeedUnit.allCases {
            let bounds = unit.range(for: .drive)
            XCTAssertEqual(unit.selectedMPH(bounds.lowerBound, mode: .drive), 1)
            XCTAssertEqual(unit.selectedMPH(bounds.upperBound, mode: .drive), 90)
            XCTAssertLessThan(unit.selectedMPH(bounds.upperBound - 1, mode: .drive), 90)
            XCTAssertEqual(unit.selectedMPH(Double.greatestFiniteMagnitude, mode: .drive), 90)
        }
        XCTAssertEqual(SpeedUnit.kilometersPerHour.range(for: .drive).upperBound, 144.84096, accuracy: 1e-10)
    }

    func testMetricSpeedDrivesRealPlaybackDistanceAndSectionETA() {
        let mph = SpeedUnit.kilometersPerHour.mph(from: 36)
        let target = SpeedConversion.metresPerSecond(mph: mph)
        var distance = 0.0
        for _ in 0..<120 {
            distance += RouteMotion.step(speed: target, target: target, remaining: 1000, mode: .drive, smooth: false).metres
        }
        XCTAssertEqual(distance, 600, accuracy: 1e-8)
        let section = RouteTravelSection(id: UUID(), startMetres: 0, endMetres: 600, mode: .drive, speedMPH: mph)
        XCTAssertEqual(section.metresPerSecond, 10, accuracy: 1e-10)
        XCTAssertEqual(RouteTravelSection.remainingSeconds([section], from: 0), 60, accuracy: 1e-10)
        XCTAssertEqual(RouteTravelSection.remainingSeconds([section], from: 300), 30, accuracy: 1e-10)
    }
}
