import XCTest
@testable import SessionPresentation

final class RouteDirectionsPolicyTests: XCTestCase {
    enum Failure: Error, Equatable { case missing, offline }

    func testConnectedLegsRespectProviderOrderAndTheExistingGapLimit() throws {
        let choices = [[0, 1], [], [2, 3], [4, 5]]
        XCTAssertEqual(RouteDirectionsPolicy.connectedLegs(choices) { _, _ in 25 }, [0, nil, 2, 4])
        XCTAssertNil(RouteDirectionsPolicy.connectedLegs(choices) { _, _ in 25.01 })
        // 0 → 2 joins locally but neither final leg departs from 2.
        let result = RouteDirectionsPolicy.connectedLegs(choices) { from, to in
            switch (from, to) {
            case (0, 2), (1, 3), (3, 5): return 10
            default: return 40
            }
        }
        XCTAssertEqual(try XCTUnwrap(result), [1, nil, 3, 5])
    }

    func testPlannerFooterChecksEveryLegOnTheKeptPath() {
        let walk = RoutePathSource.apple(.walking)
        let note = "Walking paths · Mode set by leg"
        XCTAssertEqual(walk.plannerNote(modes: [.drive, .walk], defaultMode: .drive), note)
        XCTAssertEqual(walk.plannerNote(modes: [.walk, .drive], defaultMode: .walk), note)
        XCTAssertNil(walk.plannerNote(modes: [.run, .walk], defaultMode: .drive))
        XCTAssertEqual(walk.plannerNote(modes: [.drive, .drive], defaultMode: .walk),
                       walk.playbackNote(mode: .drive))
        XCTAssertEqual(walk.plannerNote(modes: [], defaultMode: .drive), walk.playbackNote(mode: .drive))
        let warning = "Bikes follow walking paths. Check for stairs or bike restrictions."
        XCTAssertEqual(walk.plannerNote(modes: [.drive, .eBike, .walk], defaultMode: .drive), warning)
        XCTAssertEqual(walk.plannerNote(modes: [], defaultMode: .cycle), warning)
        let fallback = RoutePathSource.walkingForCycling(fallback: true)
        XCTAssertEqual(fallback.plannerNote(modes: [.walk, .eBike], defaultMode: .walk), fallback.cyclingWarning)
    }

    func testWalkingAndBikeFallbackNeverClaimACyclingSegment() {
        let walk = RoutePathSource.apple(.walking)
        let fallback = RoutePathSource.walkingForCycling(fallback: true)
        let preferred = RoutePathSource.walkingForCycling(fallback: false)
        for legs in [[walk, fallback], [fallback, walk], [walk, preferred, fallback]] {
            XCTAssertEqual(RouteDirectionsPolicy.itinerarySource(legs), fallback)
        }
        XCTAssertEqual(RouteDirectionsPolicy.itinerarySource([walk, preferred]), preferred)
        XCTAssertEqual(RouteDirectionsPolicy.itinerarySource([walk, walk]), walk)
        XCTAssertEqual(RouteDirectionsPolicy.itinerarySource([.apple(.cycling), fallback]), .mixedCyclingWalking)
        XCTAssertEqual(RouteDirectionsPolicy.itinerarySource([fallback, .apple(.driving)]), .mixedModes)
        XCTAssertEqual(RouteDirectionsPolicy.itinerarySource([.apple(.cycling), .apple(.cycling)]), .apple(.cycling))
    }

    func testLegNoteUsesThePathAndOnlyAppearsForAMismatch() {
        let paths = [RoutePathSpan(startMetres: 0, endMetres: 100, source: .apple(.driving)),
                     RoutePathSpan(startMetres: 100, endMetres: 300, source: .walkingForCycling(fallback: true)),
                     RoutePathSpan(startMetres: 300, endMetres: 400, source: .apple(.cycling))]
        func note(_ mode: TravelMode, _ start: Double, _ end: Double) -> String? {
            RoutePathSpan.pathNote(in: paths, from: start, to: end, fallback: .mixedModes, mode: mode)
        }
        XCTAssertNil(note(.drive, 0, 100))
        XCTAssertEqual(note(.cycle, 0, 100), "Driving route")
        XCTAssertEqual(note(.eBike, 100, 300), "Walking path")
        XCTAssertNil(note(.walk, 100, 300))
        XCTAssertNil(note(.cycle, 300, 400))
        XCTAssertEqual(note(.walk, 300, 400), "Cycling route")
        XCTAssertEqual(note(.eBike, 100, 400), "Cycling and walking paths")
        XCTAssertEqual(note(.eBike, 50, 150), "Mixed paths")
        XCTAssertNil(note(.eBike, 100, 100))
        XCTAssertNil(note(.eBike, .nan, 100))
        XCTAssertNil(note(.eBike, 120, 100))
        for source in [RoutePathSource.gpx, .drawn, .mixedModes] {
            XCTAssertNil(RoutePathSpan.pathNote(in: [], from: 0, to: 100, fallback: source, mode: .drive))
        }
        XCTAssertEqual(RoutePathSpan.pathNote(in: [], from: 0, to: 100, fallback: .apple(.walking),
                                             mode: .cycle), "Walking path")
    }

    func testCyclingSuccessDoesNotRequestWalking() async throws {
        var calls: [RouteNetwork] = []
        let source = try await RouteDirectionsPolicy.calculate(mode: .eBike, preferWalkingPaths: false,
            isMissingPath: { _ in true }) { network, source in
            calls.append(network); return source
        }
        XCTAssertEqual(calls, [.cycling])
        XCTAssertEqual(source, .apple(.cycling))
    }

    func testBothBikeModesUseLabeledWalkingFallbackOnlyAfterMissingCyclingPath() async throws {
        for mode in [TravelMode.cycle, .eBike] {
            var calls: [RouteNetwork] = []
            let source = try await RouteDirectionsPolicy.calculate(mode: mode, preferWalkingPaths: false,
                isMissingPath: { ($0 as? Failure) == .missing }) { network, source in
                calls.append(network)
                if network == .cycling { throw Failure.missing }
                return source
            }
            XCTAssertEqual(calls, [.cycling, .walking])
            XCTAssertEqual(source, .walkingForCycling(fallback: true))
            XCTAssertTrue(source.supports(mode))
        }
    }

    func testAutomobileOnlyReplyToBikeRequestRequiresSeparateWalkingPath() async throws {
        // The iOS 27.2 simulator returned a drive with only driving steps
        // for the public New York and Irvine cycling samples.
        let bike: Set<String> = ["bike"], walk: Set<String> = ["walk"], car: Set<String> = ["car"]
        for mode in [TravelMode.cycle, .eBike] {
            var calls: [RouteNetwork] = []
            let source = try await RouteDirectionsPolicy.calculate(mode: mode, preferWalkingPaths: false,
                isMissingPath: { ($0 as? Failure) == .missing }) { network, requested in
                calls.append(network)
                if network == .cycling {
                    let options = RouteDirectionsPolicy.orderedBikeRoutes([car]) { reported in
                        RouteDirectionsPolicy.cyclingSource(reported: reported, movingSteps: [car],
                            cycling: bike, walking: walk, unspecified: bike.union(walk).union(car))
                    }
                    guard let ride = options.first else { throw Failure.missing }
                    return ride.1
                }
                return requested
            }
            XCTAssertEqual(calls, [.cycling, .walking])
            XCTAssertEqual(source, .walkingForCycling(fallback: true))
            XCTAssertEqual(source.pathNetwork, .walking)
            XCTAssertEqual(source.trayNote(mode: mode), "Walking path · \(mode.title) speed")
            XCTAssertNotNil(source.cyclingWarning)
        }
    }

    func testOfflineAndCancellationDoNotRequestFallback() async {
        let failures: [Error] = [Failure.offline, URLError(.timedOut), CancellationError()]
        for failure in failures {
            var calls = 0
            do {
                let _: RoutePathSource = try await RouteDirectionsPolicy.calculate(mode: .eBike,
                    preferWalkingPaths: false,
                    isMissingPath: { ($0 as? Failure) == .missing }) { _, _ in
                    calls += 1; throw failure
                }
                XCTFail("Expected original failure")
            } catch {
                XCTAssertTrue(error is CancellationError || (error as? Failure) == .offline ||
                    (error as? URLError)?.code == .timedOut)
            }
            XCTAssertEqual(calls, 1)
        }
    }

    func testDetoursUseActualPathForEachLegEvenWhenPaceChanges() {
        let paths = [
            RoutePathSpan(startMetres: 0, endMetres: 50, source: .apple(.cycling)),
            RoutePathSpan(startMetres: 50, endMetres: 80, source: .walkingForCycling(fallback: true)),
            RoutePathSpan(startMetres: 80, endMetres: 100, source: .mixedCyclingWalking)
        ]
        func network(_ position: Double) -> RouteNetwork? {
            RouteDirectionsPolicy.detourNetwork(at: position, source: .mixedModes, spans: paths, legacyNetwork: .driving)
        }
        XCTAssertEqual(network(10), .cycling)
        XCTAssertEqual(network(50), .walking)
        XCTAssertEqual(network(75), .walking)
        XCTAssertEqual(network(100), .cycling)
        XCTAssertNil(network(101))
        XCTAssertNil(network(.nan))
        XCTAssertNil(RouteDirectionsPolicy.detourNetwork(at: 1, source: .gpx, spans: paths, legacyNetwork: .cycling))
        XCTAssertNil(RouteDirectionsPolicy.detourNetwork(at: 1, source: .mixedModes, spans: [], legacyNetwork: .cycling))
        XCTAssertEqual(RouteDirectionsPolicy.detourNetwork(at: 1, source: .mixedModes, spans: [], legacyNetwork: .walking), .walking)
    }

    func testExplicitWalkingPreferenceSkipsCyclingForBothBikes() async throws {
        for mode in [TravelMode.cycle, .eBike] {
            var calls: [RouteNetwork] = []
            let source = try await RouteDirectionsPolicy.calculate(mode: mode, preferWalkingPaths: true,
                isMissingPath: { _ in false }) { network, source in
                calls.append(network); return source
            }
            XCTAssertEqual(calls, [.walking])
            XCTAssertEqual(source, .walkingForCycling(fallback: false))
        }
    }

    func testCyclingKeepsMixedRoutesAndRejectsAmbiguousTransport() {
        let bike: Set<String> = ["bike"]
        let walk: Set<String> = ["walk"]
        let car: Set<String> = ["car"]
        let any = bike.union(walk).union(car)
        func resolve(_ type: Set<String>, _ steps: [Set<String>]) -> RoutePathSource? {
            RouteDirectionsPolicy.cyclingSource(reported: type, movingSteps: steps,
                cycling: bike, walking: walk, unspecified: any)
        }

        XCTAssertEqual(resolve(bike, []), .apple(.cycling))
        XCTAssertEqual(resolve(bike, [bike, walk]), .mixedCyclingWalking)
        XCTAssertEqual(resolve(bike.union(walk), []), .mixedCyclingWalking)
        XCTAssertEqual(resolve([], [bike, walk]), .mixedCyclingWalking)
        XCTAssertEqual(resolve(any, [bike]), .apple(.cycling))
        XCTAssertEqual(resolve(walk, [walk, bike]), .mixedCyclingWalking)
        XCTAssertEqual(resolve(any, [[], bike, any]), .apple(.cycling))
        XCTAssertEqual(resolve(any, [bike.union(walk)]), .mixedCyclingWalking)
        XCTAssertNil(resolve(bike, [bike, car]))
        XCTAssertNil(resolve(bike.union(walk), [car]))
        XCTAssertNil(resolve(walk, [any, []]))
        XCTAssertNil(resolve(any, []))
        XCTAssertNil(resolve([], [walk]))
        XCTAssertNil(resolve(any, [bike, car]))
        XCTAssertNil(resolve(walk, [walk]))
        XCTAssertNil(resolve(car, [bike]))
        XCTAssertNil(resolve(bike.union(car), [bike]))
    }

    func testPreferContinuousBikePathsWithoutLosingMixedOptions() {
        let routes: [RoutePathSource?] = [.mixedCyclingWalking, nil, .apple(.cycling),
            .apple(.walking), .mixedCyclingWalking, .apple(.cycling), .apple(.driving)]
        let order = RouteDirectionsPolicy.orderedBikeRoutes(Array(routes.indices)) { routes[$0] }
        XCTAssertEqual(order.map { $0.0 }, [2, 5, 0, 4])
        XCTAssertEqual(order.map { $0.1 }, [.apple(.cycling), .apple(.cycling), .mixedCyclingWalking, .mixedCyclingWalking])
    }

    func testWalkingFailureIsNotReportedAsCyclingOnlyFailure() async {
        var calls = 0
        do {
            let _: RoutePathSource = try await RouteDirectionsPolicy.calculate(mode: .cycle, preferWalkingPaths: false,
                isMissingPath: { ($0 as? Failure) == .missing }) { _, _ in
                calls += 1; throw Failure.missing
            }
            XCTFail("Expected no usable bike path")
        } catch { XCTAssertTrue(error is RouteDirectionsPolicy.NoBikePath) }
        XCTAssertEqual(calls, 2)
    }

    func testNetworkFailureDuringWalkingFallbackIsPreserved() async {
        do {
            let _: RoutePathSource = try await RouteDirectionsPolicy.calculate(mode: .eBike,
                preferWalkingPaths: false,
                isMissingPath: { ($0 as? Failure) == .missing }) { network, _ in
                if network == .cycling { throw Failure.missing }
                throw URLError(.notConnectedToInternet)
            }
            XCTFail("Expected the walking request's connection error")
        } catch { XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet) }
    }

    func testDrivingDoesNotUseBikeFallbackEvenWithWalkingPreference() async throws {
        var calls: [RouteNetwork] = []
        let source = try await RouteDirectionsPolicy.calculate(mode: .drive, preferWalkingPaths: true,
            isMissingPath: { _ in true }) { network, source in
            calls.append(network); return source
        }
        XCTAssertEqual(calls, [.driving])
        XCTAssertEqual(source, .apple(.driving))
    }
}
