import XCTest
@testable import SessionPresentation

final class RouteDirectionsPolicyTests: XCTestCase {
    enum Failure: Error, Equatable { case missing, offline }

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
