import XCTest

final class ElsepinBackupUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUpWithError() throws {
        continueAfterFailure = false
        executionTimeAllowance = 900
    }
    override func tearDownWithError() throws {
        if let app, app.state == .runningForeground { capture("backup-final"); app.terminate() }
    }
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = name + "-tree"; tree.lifetime = .keepAlways; add(tree)
    }
    private func visible(_ element: XCUIElement) -> XCUIElement {
        // The 320 pt fixture is centered in a 440 pt window. A drag at
        // x = 396 misses the Settings list completely in that fixture.
        let dragX: CGFloat = app.launchArguments.contains("--narrow") ? 0.5 : 0.9
        for _ in 0..<12 {
            // One frame per scroll step keeps both edges from the same layout.
            let frame = element.exists ? element.frame : nil
            if let frame, frame.minY >= 145, frame.maxY <= app.frame.maxY - 50, element.isHittable { return element }
            let above = frame.map { $0.minY < 145 } ?? false
            app.coordinate(withNormalizedOffset: CGVector(dx: dragX, dy: above ? 0.35 : 0.77))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: dragX, dy: above ? 0.77 : 0.35)))
        }
        XCTFail("Unreachable import/export control: \(element)"); return element
    }

    private enum LocalFilesPath: String { case root, appFolder }

    private func openLocalFilesStorage(acceptAppFolder: Bool) -> LocalFilesPath {
        // DocumentManager loads out of process. Wait for its navigation before
        // querying locations or choosing the provider root as the destination.
        let started = ProcessInfo.processInfo.systemUptime
        let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
        XCTAssertTrue(picker.waitForExistence(timeout: 60), "Native Files did not finish presenting")
        filesNavigationPhase(.surfaceReady, surface: .picker, started: started)
        // On a cold provider the system navigation bar can exist while its
        // first accessibility snapshots are still loading.
        return navigateToLocalFilesStorage(in: app, navigation: picker, surface: .picker,
                                           locationTimeout: 45, titleTimeout: 30, started: started,
                                           acceptAppFolder: acceptAppFolder)
    }
    private func localStorageTitle(in navigation: XCUIElement) -> XCUIElement {
        navigation.descendants(matching: .any).matching(NSPredicate(format: "identifier != 'BackButton' AND (label == %@ OR label BEGINSWITH %@)",
            "On My iPhone", "On My iPhone,")).firstMatch
    }
    private func snapshot() throws -> [String: Any] {
        app.buttons["Read settings and export"].tap()
        let text = app.staticTexts["validation.backupSnapshot"].label
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }
    private func settings(_ snapshot: [String: Any]) throws -> [String: Any] {
        try XCTUnwrap(snapshot["settings"] as? [String: Any])
    }
    private func prepareFilesProvider(returningTo ready: XCUIElement? = nil) {
        // A successful simctl launch does not mean Files' provider has finished
        // its first-run indexing. Verify actual enumeration before opening an
        // export sheet; a blank system sheet is not a backup interaction result.
        let started = ProcessInfo.processInfo.systemUptime
        let files = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")
        filesNavigationPhase(.activateRequested, surface: .files, started: started)
        files.activate()
        filesNavigationPhase(.activateReturned, surface: .files, started: started)
        let navigation = files.navigationBars.firstMatch
        let browse = files.tabBars["DOC.browsingModeTabBar"].buttons["Browse"]
        let surfaceReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            navigation.exists || browse.exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [surfaceReady], timeout: 60), .completed,
                       "Simulator Files did not become ready")
        filesNavigationPhase(.surfaceReady, surface: .files, started: started)
        navigateToLocalFilesStorage(in: files, navigation: navigation, surface: .files,
                                   locationTimeout: 60, titleTimeout: 60, started: started)
        filesNavigationPhase(.appReturnRequested, surface: .files, started: started)
        app.activate()
        XCTAssertTrue((ready ?? app.buttons["Read settings and export"]).waitForExistence(timeout: 20))
        filesNavigationPhase(.appReady, surface: .files, started: started)
    }

    private enum FilesNavigationSurface: String { case files, picker }
    private enum FilesNavigationPhase: String {
        case activateRequested = "activate_requested", activateReturned = "activate_returned"
        case surfaceReady = "surface_ready", browseRequested = "browse_requested", browseReturned = "browse_returned"
        case localBackRequested = "local_back_requested", localBackReturned = "local_back_returned"
        case browseBackRequested = "browse_back_requested", browseBackReturned = "browse_back_returned"
        case destinationReady = "destination_ready", locationRequested = "location_requested", locationReturned = "location_returned"
        case localRootReady = "local_root_ready", destinationUnavailable = "destination_unavailable"
        case appReturnRequested = "app_return_requested", appReady = "app_ready"
    }

    private func filesNavigationPhase(_ phase: FilesNavigationPhase, surface: FilesNavigationSurface, started: TimeInterval) {
        let elapsed = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"),
                             max(0, ProcessInfo.processInfo.systemUptime - started))
        print("ELSEPIN_FILES_NAV surface=\(surface.rawValue) phase=\(phase.rawValue) elapsed_seconds=\(elapsed)")
    }

    private func localFilesLocation(in application: XCUIApplication, navigation: XCUIElement) -> XCUIElement? {
        let row = application.cells.containing(.staticText, identifier: "On My iPhone").firstMatch
        if row.exists { return row }
        let text = application.staticTexts["On My iPhone"].firstMatch
        // Some Files versions expose only location text. Do not confuse the
        // same text in a navigation title or Back control with a location row.
        guard text.exists, !navigation.exists || text.frame.minY >= navigation.frame.maxY else { return nil }
        return text
    }

    private func localFilesBackButton(in navigation: XCUIElement) -> XCUIElement {
        navigation.buttons.matching(NSPredicate(format: "identifier == 'BackButton' AND label == 'On My iPhone'")).firstMatch
    }

    private func browseFilesBackButton(in navigation: XCUIElement) -> XCUIElement {
        navigation.buttons.matching(NSPredicate(format: "identifier == 'BackButton' AND label == 'Browse'")).firstMatch
    }

    private func appFolderTitle(in navigation: XCUIElement) -> XCUIElement {
        navigation.buttons.matching(NSPredicate(
            format: "identifier != 'BackButton' AND (label == 'Elsepin' OR label BEGINSWITH 'Elsepin,')")).firstMatch
    }

    @discardableResult
    private func navigateToLocalFilesStorage(in application: XCUIApplication, navigation: XCUIElement,
                                            surface: FilesNavigationSurface, locationTimeout: TimeInterval,
                                            titleTimeout: TimeInterval, started: TimeInterval,
                                            acceptAppFolder: Bool = false) -> LocalFilesPath {
        let title = localStorageTitle(in: navigation)
        let browse = application.tabBars["DOC.browsingModeTabBar"].buttons["Browse"]
        let localBack = localFilesBackButton(in: navigation)
        let browseBack = browseFilesBackButton(in: navigation)
        let folderTitle = appFolderTitle(in: navigation)
        var selectedBrowse = false
        var selectedParent = false

        // Opening Browse may restore the last folder. Check its title and parent
        // after every transition. A slow system tap must not consume the wait
        // for the next screen. Never navigate above the local provider root.
        var deadline = ProcessInfo.processInfo.systemUptime + locationTimeout
        while ProcessInfo.processInfo.systemUptime < deadline {
            if title.exists { break }
            if acceptAppFolder && folderTitle.exists && localBack.exists {
                filesNavigationPhase(.destinationReady, surface: surface, started: started)
                return .appFolder
            }
            // isHittable retries missing elements. Query existence first, since
            // Recents has no Back button and the export sheet has no Browse tab.
            if !selectedBrowse && browse.exists && !browse.isSelected && browse.isHittable {
                selectedBrowse = true
                filesNavigationPhase(.browseRequested, surface: surface, started: started)
                browse.tap()
                filesNavigationPhase(.browseReturned, surface: surface, started: started)
            } else if !selectedParent && localBack.exists && localBack.isHittable {
                selectedParent = true
                filesNavigationPhase(.localBackRequested, surface: surface, started: started)
                localBack.tap()
                filesNavigationPhase(.localBackReturned, surface: surface, started: started)
                // Files can consume the first Back while closing the export
                // name editor. Retry once only if the same local child is
                // still visible after the transition. Re-query the named
                // parent so a delayed change cannot take us above the root.
                if !acceptAppFolder, surface == .picker, !title.waitForExistence(timeout: 5),
                   folderTitle.exists, localBack.exists, localBack.isHittable, !title.exists {
                    filesNavigationPhase(.localBackRequested, surface: surface, started: started)
                    localBack.tap()
                    filesNavigationPhase(.localBackReturned, surface: surface, started: started)
                }
            } else if let location = localFilesLocation(in: application, navigation: navigation), location.isHittable {
                filesNavigationPhase(.destinationReady, surface: surface, started: started)
                filesNavigationPhase(.locationRequested, surface: surface, started: started)
                location.tap()
                filesNavigationPhase(.locationReturned, surface: surface, started: started)
                break
            } else if !selectedParent && browseBack.exists && browseBack.isHittable {
                selectedParent = true
                filesNavigationPhase(.browseBackRequested, surface: surface, started: started)
                browseBack.tap()
                filesNavigationPhase(.browseBackReturned, surface: surface, started: started)
            } else {
                RunLoop.current.run(until: Date().addingTimeInterval(0.25))
                continue
            }
            deadline = ProcessInfo.processInfo.systemUptime + locationTimeout
        }
        // A Back button with the same label is not the provider's current title.
        guard title.waitForExistence(timeout: titleTimeout) else {
            filesNavigationPhase(.destinationUnavailable, surface: surface, started: started)
            XCTFail("Native Files did not open On My iPhone")
            return .root
        }
        filesNavigationPhase(.localRootReady, surface: surface, started: started)
        return .root
    }
    private func openImport(named filename: String, in folder: LocalFilesPath) {
        app.buttons["Import and export"].tap()
        app.buttons["Choose backup file"].tap()
        selectFile(named: filename, in: folder, captureName: "33b-original-settings-file", until: app.navigationBars["Review import"])
    }
    private func selectFile(named filename: String, in folder: LocalFilesPath,
                            captureName: String, until result: XCUIElement) {
        XCTAssertEqual(openLocalRoundTripStorage(savedAt: folder), folder)
        _ = selectVisibleFile(named: filename, captureName: captureName, until: result)
    }

    private func filesItem(named filename: String) -> XCUIElement {
        let stem = (filename as NSString).deletingPathExtension
        return app.cells.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@ OR label == %@ OR label BEGINSWITH %@",
            filename, "\(filename),",
            stem, "\(stem),")).firstMatch
    }

    private func selectVisibleFile(named filename: String, captureName: String, until result: XCUIElement,
                                   resultOrOpen: XCUIElement? = nil) -> TimeInterval {
        let file = filesItem(named: filename)
        capture(captureName)
        XCTAssertTrue(file.waitForExistence(timeout: 20), "\(filename) is missing from Files")
        XCTAssertTrue(file.isEnabled, "\(filename) is disabled in Files")
        let open = app.navigationBars.buttons["Open"]
        var startedAt: TimeInterval?
        func selectVisibleFile() -> Bool {
            // Prefer the thumbnail in grid mode, where the filename can sit
            // below the visible hit target.
            let thumbnail = file.images.firstMatch
            let tapThumbnail = thumbnail.exists && thumbnail.isHittable
            if startedAt == nil { startedAt = ProcessInfo.processInfo.systemUptime }
            if tapThumbnail { thumbnail.tap() }
            else { file.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap() }
            // Some Files builds deliver the selection immediately. Others first
            // select the row and add an asynchronously enabled Open button.
            let next = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                if let resultOrOpen { return resultOrOpen.exists }
                return result.exists || (open.exists && open.isEnabled)
            }, object: nil)
            guard XCTWaiter.wait(for: [next], timeout: 25) == .completed else { return false }
            if result.exists { return true }
            guard open.exists && open.isEnabled else { return false }
            open.tap()
            return result.waitForExistence(timeout: 25)
        }
        var opened = selectVisibleFile()
        // Retry only while the picker and its live row are still present. Never
        // tap a stale file element after Files has already dismissed itself.
        if !opened, file.exists && file.isHittable { opened = selectVisibleFile() }
        if !opened {
            capture("\(captureName)-selection-failure")
            XCTFail("Selecting \(filename) did not show the expected import result. \(app.debugDescription)")
        }
        return ProcessInfo.processInfo.systemUptime - (startedAt ?? ProcessInfo.processInfo.systemUptime)
    }
    private func tapFilesSave() {
        let export = app.navigationBars.buttons["Export"].firstMatch
        if export.exists { export.tap() }
        else { app.navigationBars.buttons["Save"].tap() }
    }

    private func saveToLocalFiles(expectReplacement: Bool = false) {
        tapFilesSave()
        let replace = app.buttons["Replace"].firstMatch
        if expectReplacement {
            XCTAssertTrue(replace.waitForExistence(timeout: 10), "Files must offer to replace the first export")
            capture("files-replace-confirmation")
            replace.tap()
        } else if replace.waitForExistence(timeout: 2) { replace.tap() }
    }

    private func exportValidationFixture(named filename: String, allowProviderExtension: Bool = false)
        -> (name: String, folder: LocalFilesPath) {
        let item = app.buttons["validation.exportFixture.\(filename)"]
        XCTAssertTrue(item.waitForExistence(timeout: 10), "Missing export fixture \(filename)")
        item.tap()
        // Files can start inside On My iPhone → Elsepin. Record the verified
        // destination of each fixture and require that exact folder on import.
        let folder = openLocalRoundTripStorage()
        saveToLocalFiles()
        let status = app.staticTexts["validation.fixtureExportStatus"]
        if !status.waitForExistence(timeout: 20) { capture("fixture-export-\(filename)-failure") }
        XCTAssertTrue(status.exists, "Files did not confirm \(filename)")
        let label = status.label
        XCTAssertTrue(label.hasPrefix("Staged "), label)
        let exportedFilename = String(label.dropFirst("Staged ".count))
        if allowProviderExtension && (exportedFilename as NSString).deletingPathExtension == filename {
            return (exportedFilename, folder)
        }
        XCTAssertEqual(exportedFilename, filename)
        return (exportedFilename, folder)
    }
    private func expandSettings() {
        let group = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Settings ·'")).firstMatch
        visible(group).tap()
    }
    private func applyImport() {
        visible(app.buttons["backup.review.apply"]).tap()
        let confirm = importConfirmation
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Import complete.'")).firstMatch.waitForExistence(timeout: 10))
        app.buttons["Close backup test"].tap()
    }

    private var importConfirmation: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@",
            "Import selected changes", "backup.review.apply")).firstMatch
    }

    func testDownloadedGPXOpensFromLibraryWithoutStarting() {
        let run = UUID()
        launchNativeGPX("home-solid-gpx-malformed", libraryRun: run)
        let file = exportValidationFixture(named: "QA-\(run.uuidString.prefix(8)).gpx")
        app.tabBars.buttons["Library"].tap()
        let routes = app.buttons["library.category.routes"]
        XCTAssertTrue(routes.waitForExistence(timeout: 10))
        routes.tap()
        let choose = app.buttons["library.importGPX"]
        XCTAssertTrue(choose.waitForExistence(timeout: 10))
        capture("library-import-gpx")
        choose.tap()
        let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
        XCTAssertTrue(picker.waitForExistence(timeout: 60))
        picker.buttons["Cancel"].tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 15))
        XCTAssertFalse(app.navigationBars["Import GPX"].exists)
        XCTAssertFalse(gpxPlanner.exists)
        XCTAssertTrue(choose.isHittable)
        choose.tap()
        let apply = app.buttons["gpx.apply"]
        XCTAssertEqual(openLocalRoundTripStorage(savedAt: file.folder), file.folder)
        _ = selectGPXForReview(named: file.name, captureName: "library-gpx-files")
        XCTAssertTrue(app.staticTexts["64 points"].exists)
        XCTAssertTrue(apply.isEnabled)
        XCTAssertFalse(gpxPlanner.exists)
        apply.tap()
        XCTAssertTrue(gpxPlanner.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Show route"].isEnabled)
        XCTAssertFalse(app.buttons["session.stop"].exists)
        visible(app.buttons["Save route"]).tap()
        let save = app.alerts["Save trip"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertEqual(save.textFields.firstMatch.value as? String, "QA small source")
        save.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Save changes"].waitForExistence(timeout: 10))
        closeGPXPlanner()
        openGPXLibraryRoute(named: "QA small source", subtitle: "GPX")
        XCTAssertTrue(app.buttons["Show route"].isEnabled)
        XCTAssertFalse(app.buttons["session.stop"].exists)
    }

    /// The system picker can restore the app's folder instead of the root.
    /// Require both its title and the local parent, and reopen that same folder.
    private func openLocalRoundTripStorage(savedAt: LocalFilesPath? = nil) -> LocalFilesPath {
        let path = openLocalFilesStorage(acceptAppFolder: savedAt != .root)
        guard savedAt == .appFolder, path == .root else { return path }
        let bar = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
        let folder = app.cells.matching(NSPredicate(
            format: "label == 'Elsepin' OR label BEGINSWITH 'Elsepin,'")).firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 12))
        folder.tap()
        XCTAssertTrue(appFolderTitle(in: bar).waitForExistence(timeout: 12))
        XCTAssertTrue(localFilesBackButton(in: bar).exists)
        return .appFolder
    }

    func testGPXExportAndImportThroughNativeFiles() throws {
        let exportedName = "Harbor switchback"
        launchNativeGPX("home-solid-gpx-round-trip")
        openGPXLibraryRoute(named: exportedName, subtitle: "Harbor entrance → Harbor overlook")

        XCTAssertTrue(visible(app.buttons["Save changes"]).isHittable)
        visible(app.buttons["Options"]).tap()
        visible(app.buttons["Export route"]).tap()
        let savedAt = openLocalRoundTripStorage()
        saveToLocalFiles()
        // A replacement sheet can remain visible while Files commits the copy.
        XCTAssertTrue(app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].waitForNonExistence(timeout: 30))

        visible(app.buttons["Import GPX"]).tap()
        let review = app.navigationBars["Import GPX"]
        XCTAssertEqual(openLocalRoundTripStorage(savedAt: savedAt), savedAt)
        _ = selectVisibleFile(named: "Elsepin-Route.gpx", captureName: "native-gpx-files", until: review)
        XCTAssertTrue(app.staticTexts["3 points"].waitForExistence(timeout: 10))
        let path = app.descendants(matching: .any)["gpx.path"].firstMatch
        XCTAssertTrue((path.exists && (path.label.contains(exportedName) || (path.value as? String)?.contains(exportedName) == true))
            || app.staticTexts[exportedName].exists || app.buttons[exportedName].exists,
            "The GPX review should show the exported track name")
        let apply = app.buttons["gpx.apply"]
        XCTAssertTrue(apply.isEnabled)
        capture("native-gpx-review")
        apply.tap()
        XCTAssertTrue(review.waitForNonExistence(timeout: 10))
        XCTAssertTrue(gpxPlanner.exists)
        // Applying a GPX creates a new draft on the planner, separate from the
        // saved Library entry used to export these coordinates.
        let saveNew = app.buttons["Save route"]
        for _ in 0..<5 where !saveNew.exists { app.swipeDown() }
        XCTAssertTrue(saveNew.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Save changes"].exists)
        visible(saveNew).tap()
        let save = app.alerts["Save trip"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        capture("native-gpx-round-trip-default-name")
        XCTAssertEqual(save.textFields.firstMatch.value as? String, exportedName,
                       "Use this path discarded the exported track name before saving")
        save.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Trip saved with its place names and stops."].waitForExistence(timeout: 10))
        closeGPXPlanner()
        openGPXLibraryRoute(named: exportedName, subtitle: "Path start → Path end")
        visible(app.buttons["Save changes"]).tap()
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertEqual(save.textFields.firstMatch.value as? String, exportedName)
        save.buttons["Cancel"].tap()
        closeGPXPlanner()
        app.buttons["validation.readGPXDiskReport"].tap()
        let text = app.staticTexts["validation.gpxDiskReport"].label
        let report = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        XCTAssertEqual(report["originalCount"] as? Int, 1)
        XCTAssertEqual(report["importCount"] as? Int, 1)
        XCTAssertEqual(report["originalID"] as? String, "5E1E4E2B-DC57-4571-BA48-947E26A5E111")
        XCTAssertEqual(report["newCopyHasDistinctID"] as? Bool, true)
        XCTAssertEqual(report["originalHasExactGeometry"] as? Bool, true)
        XCTAssertEqual(report["importHasExactEndpoints"] as? Bool, true)
        XCTAssertEqual(report["importHasExactTurn"] as? Bool, true)
        capture("native-gpx-round-trip-reopened-geometry")
    }

    private var gpxPlanner: XCUIElement { app.navigationBars["Plan a route"] }

    private func selectGPXForReview(named filename: String, captureName: String) -> TimeInterval {
        // A Files lookup can take seconds. Watch both possible next buttons
        // in one query, then require the exact review control before returning.
        let next = app.buttons.matching(NSPredicate(
            format: "enabled == true AND (identifier == 'gpx.apply' OR label == 'Open')")).firstMatch
        return selectVisibleFile(named: filename, captureName: captureName, until: app.buttons["gpx.apply"],
                                 resultOrOpen: next)
    }

    private func launchNativeGPX(_ scenario: String, libraryRun: UUID? = nil) {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = scenario
        app.launchEnvironment["ELSEPIN_GPX_LIBRARY_RUN"] = libraryRun?.uuidString
        app.launch()
        let libraryTab = app.tabBars.buttons["Library"]
        XCTAssertTrue(libraryTab.waitForExistence(timeout: 20))
        prepareFilesProvider(returningTo: libraryTab)
    }

    private func openGPXLibraryRoute(named name: String, subtitle: String? = nil) {
        let library = app.tabBars.buttons["Library"]
        if !library.isSelected { library.tap() }
        let routes = app.buttons["Routes"]
        XCTAssertTrue(routes.waitForExistence(timeout: 10))
        if !routes.isSelected { routes.tap() }
        let rowLabel = subtitle.map { NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", name, $0) }
            ?? NSPredicate(format: "label BEGINSWITH %@", name)
        let row = app.buttons.matching(rowLabel).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Missing Library route \(name)")
        row.tap()
        XCTAssertTrue(gpxPlanner.waitForExistence(timeout: 10))
    }

    private func openGPXImportPicker(in folder: LocalFilesPath) {
        let options = visible(app.buttons["Options"])
        if options.value as? String != "Expanded" { options.tap() }
        visible(app.buttons["Import GPX"]).tap()
        XCTAssertEqual(openLocalRoundTripStorage(savedAt: folder), folder)
    }

    private func closeGPXPlanner() {
        gpxPlanner.buttons["Cancel"].tap()
        XCTAssertTrue(gpxPlanner.waitForNonExistence(timeout: 10))
    }

    private func verifyReopenedGPXName(_ name: String) {
        openGPXLibraryRoute(named: name)
        visible(app.buttons["Save changes"]).tap()
        let save = app.alerts["Save trip"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertEqual(save.textFields.firstMatch.value as? String, name)
        save.buttons["Cancel"].tap()
        closeGPXPlanner()
    }

    private func gpxDiskMeasurement(for filename: String) throws -> [String: Any] {
        app.buttons["validation.readGPXDiskReport"].tap()
        let text = app.staticTexts["validation.gpxDiskReport"].label
        let report = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]])
        return try XCTUnwrap(report.first { $0["filename"] as? String == filename })
    }

    private func evidenceAttachment(_ measurement: [String: Any], named name: String) throws -> XCTAttachment {
        let data = try JSONSerialization.data(withJSONObject: measurement, options: [.prettyPrinted, .sortedKeys])
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = name
        attachment.lifetime = .keepAlways
        return attachment
    }

    func testMalformedGPXThroughNativeFilesRetriesWithoutReplacingRoute() {
        launchNativeGPX("home-solid-gpx-malformed")
        let malformed = exportValidationFixture(named: "QA-GPX-malformed.gpx")
        let valid = exportValidationFixture(named: "QA-GPX-small.gpx")
        // A generated trip title can be shorter than the destination name.
        // Compare the actual saved title before and after a failed import.
        let originalTitle = "Test botanical garden walking route"
        openGPXLibraryRoute(named: originalTitle)
        let save = app.alerts["Save trip"]
        visible(app.buttons["Save changes"]).tap()
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertEqual(save.textFields.firstMatch.value as? String, originalTitle)
        save.buttons["Cancel"].tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        openGPXImportPicker(in: malformed.folder)
        let error = app.staticTexts["gpx.error"]
        _ = selectVisibleFile(named: "QA-GPX-malformed.gpx", captureName: "native-gpx-malformed-files", until: error)
        let message = error.label
        XCTAssertTrue(message.contains("GPX"))
        XCTAssertFalse(app.buttons["gpx.apply"].exists)
        let retry = app.buttons["gpx.retry"]
        XCTAssertTrue(retry.isHittable)
        retry.tap()
        XCTAssertTrue(error.waitForExistence(timeout: 15))
        XCTAssertEqual(error.label, message)
        XCTAssertFalse(app.buttons["gpx.apply"].exists)
        capture("native-gpx-malformed-retry")
        let chooseAnother = app.buttons["gpx.chooseAnother"]
        XCTAssertTrue(chooseAnother.isHittable)
        chooseAnother.tap()
        XCTAssertTrue(error.waitForNonExistence(timeout: 10))
        let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
        XCTAssertTrue(picker.waitForExistence(timeout: 25), "Choose another file should reopen native Files")
        picker.buttons["Cancel"].tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 10))
        visible(app.buttons["Save changes"]).tap()
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertEqual(save.textFields.firstMatch.value as? String, originalTitle)
        save.buttons["Cancel"].tap()

        openGPXImportPicker(in: valid.folder)
        let apply = app.buttons["gpx.apply"]
        _ = selectVisibleFile(named: "QA-GPX-small.gpx", captureName: "native-gpx-valid-after-malformed", until: apply)
        XCTAssertTrue(app.staticTexts["64 points"].exists)
        XCTAssertTrue(apply.isEnabled)
        apply.tap()
        XCTAssertTrue(app.navigationBars["Import GPX"].waitForNonExistence(timeout: 15))
        let saveRoute = app.buttons["Save route"]
        for _ in 0..<5 where !saveRoute.exists { app.swipeDown() }
        visible(saveRoute).tap()
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        save.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Save changes"].waitForExistence(timeout: 30))
        closeGPXPlanner()
        openGPXLibraryRoute(named: originalTitle)
        XCTAssertTrue(visible(app.buttons["Save changes"]).isEnabled)
        closeGPXPlanner()
        openGPXLibraryRoute(named: "QA small source", subtitle: "Path start → Path end")
        visible(app.buttons["Save changes"]).tap()
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertEqual(save.textFields.firstMatch.value as? String, "QA small source")
        capture("native-gpx-valid-after-malformed-saved")
    }

    func testExtensionlessGPXThroughNativeFilesSavesAndReopens() throws {
        let sourceFilename = "QA-GPX-extensionless"
        let routeName = "QA generic data source"
        launchNativeGPX("home-solid-gpx-generic-data")
        let file = exportValidationFixture(named: sourceFilename, allowProviderExtension: true)
        openGPXLibraryRoute(named: "Test botanical garden walking route")
        openGPXImportPicker(in: file.folder)
        let apply = app.buttons["gpx.apply"]
        _ = selectVisibleFile(named: file.name, captureName: "native-gpx-extensionless-files", until: apply)
        XCTAssertTrue(app.staticTexts["64 points"].exists)
        XCTAssertTrue(apply.isEnabled)
        apply.tap()
        XCTAssertTrue(app.navigationBars["Import GPX"].waitForNonExistence(timeout: 15))
        let saveRoute = app.buttons["Save route"]
        for _ in 0..<5 where !saveRoute.exists { app.swipeDown() }
        visible(saveRoute).tap()
        let save = app.alerts["Save trip"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertEqual(save.textFields.firstMatch.value as? String, routeName)
        save.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Save changes"].waitForExistence(timeout: 30))
        closeGPXPlanner()
        verifyReopenedGPXName(routeName)

        var measurement = try gpxDiskMeasurement(for: sourceFilename)
        let provider = measurement["providerExport"] as? [String: Any]
        measurement["requestedExportType"] = "public.data"
        measurement["selectedFilename"] = file.name
        if provider?["contentType"] == nil || provider?["bytes"] == nil {
            measurement["providerObservationLimit"] = "The native export destination did not expose all resource metadata."
        }
        add(try evidenceAttachment(measurement, named: "native-gpx-extensionless-type-and-bytes"))
        XCTAssertEqual(measurement["name"] as? String, routeName)
        XCTAssertEqual(measurement["fromGPX"] as? Bool, true)
        XCTAssertEqual(measurement["matches"] as? Int, 1)
        XCTAssertEqual(measurement["verticesRetainedInOrder"] as? Int, 5)
        XCTAssertEqual(measurement["endpointsRetained"] as? Bool, true)
        if let observedFile = provider?["filename"] as? String { XCTAssertEqual(observedFile, file.name) }
        if let size = provider?["bytes"] as? Int { XCTAssertEqual(size, measurement["sourceBytes"] as? Int) }
        if let identical = provider?["matchesSourceBytes"] as? Bool { XCTAssertTrue(identical) }
    }

    func testNativeGPXImportSizesSaveAndReopen() throws {
        let samples = [
            (filename: "QA-GPX-small.gpx", name: "QA small", points: 64),
            (filename: "QA-GPX-medium.bin", name: "QA medium", points: 4_096),
            (filename: "QA-GPX-large.gpx", name: "QA large", points: 90_000)
        ]
        launchNativeGPX("home-solid-gpx-sizes")
        var previousBytes = 0
        for (index, sample) in samples.enumerated() {
            try XCTContext.runActivity(named: "Import, save and reopen \(sample.filename)") { activity in
                let file = exportValidationFixture(named: sample.filename)
                openGPXLibraryRoute(named: "Test botanical garden walking route")
                openGPXImportPicker(in: file.folder)
                let apply = app.buttons["gpx.apply"]
                let reviewTime = selectGPXForReview(named: file.name, captureName: "\(sample.filename)-files")
                XCTAssertTrue(app.staticTexts["\(sample.points.formatted()) points"].exists)
                XCTAssertTrue(apply.isEnabled)
                capture("\(sample.filename)-review")
                apply.tap()
                XCTAssertTrue(app.navigationBars["Import GPX"].waitForNonExistence(timeout: 15))
                XCTAssertTrue(gpxPlanner.exists)
                let saveRoute = app.buttons["Save route"]
                for _ in 0..<5 {
                    if saveRoute.exists { break }
                    app.swipeDown()
                }
                visible(saveRoute).tap()
                let save = app.alerts["Save trip"]
                XCTAssertTrue(save.waitForExistence(timeout: 10))
                let field = save.textFields.firstMatch
                let previous = try XCTUnwrap(field.value as? String)
                field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count) + sample.name)
                XCTAssertEqual(field.value as? String, sample.name)
                let startedAt = ProcessInfo.processInfo.systemUptime
                save.buttons["Save"].tap()
                XCTAssertTrue(app.buttons["Save changes"].waitForExistence(timeout: 30))
                let saveTime = ProcessInfo.processInfo.systemUptime - startedAt
                closeGPXPlanner()

                let relaunched = index == samples.count - 1
                if relaunched {
                    app.terminate()
                    app.launchArguments.append("--preserve-gpx-test-data")
                    app.launch()
                    XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 20))
                }
                verifyReopenedGPXName(sample.name)
                var measurement = try gpxDiskMeasurement(for: sample.filename)
                XCTAssertEqual(measurement["name"] as? String, sample.name)
                XCTAssertEqual(measurement["sourcePoints"] as? Int, sample.points)
                XCTAssertGreaterThanOrEqual(measurement["persistedPoints"] as? Int ?? 0, sample.points)
                XCTAssertEqual(measurement["matches"] as? Int, 1)
                XCTAssertEqual(measurement["fromGPX"] as? Bool, true)
                XCTAssertEqual(measurement["verticesRetainedInOrder"] as? Int, 5)
                XCTAssertEqual(measurement["endpointsRetained"] as? Bool, true)
                let bytes = try XCTUnwrap(measurement["sourceBytes"] as? Int)
                XCTAssertGreaterThan(bytes, previousBytes)
                if let providerExport = measurement["providerExport"] as? [String: Any] {
                    if let providerBytes = providerExport["bytes"] as? Int { XCTAssertEqual(providerBytes, bytes) }
                    if let identical = providerExport["matchesSourceBytes"] as? Bool { XCTAssertTrue(identical) }
                }
                previousBytes = bytes
                measurement["reopenedAfterAppRelaunch"] = relaunched
                measurement["uiTimings"] = ["filesSelectionToReviewSeconds": reviewTime, "saveConfirmationToSavedSeconds": saveTime]
                activity.add(try evidenceAttachment(measurement, named: "\(sample.filename)-measurement"))
                if relaunched {
                    XCTAssertEqual(measurement["legacyHistoryBytes"] as? Int, 0)
                    XCTAssertEqual(measurement["historyHasLargeRoute"] as? Bool, true)
                }
            }
        }
    }

    func testSettingsFilePickerAndEverythingExport() {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test", "--fresh-local-library-export"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "home-solid-backup"
        app.launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        prepareFilesProvider(returningTo: settings)
        settings.tap()
        visible(app.buttons["Import & export"]).tap()
        XCTAssertTrue(app.navigationBars["Import & export"].waitForExistence(timeout: 10))
        let choose = app.buttons["Choose backup file"]
        XCTAssertTrue(choose.isHittable)
        capture("files-backup-settings")

        choose.tap()
        let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
        XCTAssertTrue(picker.waitForExistence(timeout: 25))
        capture("files-native-choose-file")
        picker.buttons["Cancel"].tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 10))
        XCTAssertTrue(choose.isEnabled)

        visible(app.buttons["Export backup"]).tap()
        let everything = app.buttons["Export settings & library"]
        XCTAssertTrue(everything.waitForExistence(timeout: 10))
        XCTAssertTrue(everything.isEnabled && everything.isHittable)
        XCTAssertGreaterThanOrEqual(everything.frame.height, 44)
        capture("files-export-everything")
        everything.tap()
        // Files can restore On My iPhone → Elsepin. Navigating Back from
        // this valid destination can disconnect the picker before Save.
        let savedAt = openLocalRoundTripStorage()
        saveToLocalFiles()
        XCTAssertTrue(app.staticTexts["Backup exported."].waitForExistence(timeout: 15))
        XCTAssertFalse(picker.exists)

        visible(choose).tap()
        let review = app.navigationBars["Review import"]
        XCTAssertEqual(openLocalRoundTripStorage(savedAt: savedAt), savedAt)
        _ = selectVisibleFile(named: "Elsepin-Library.json", captureName: "files-exported-file", until: review)
        XCTAssertTrue(review.exists)
        XCTAssertEqual(app.staticTexts["backup.review.summary"].label, "No changes selected")
        XCTAssertFalse(visible(app.buttons["backup.review.apply"]).isEnabled)
        capture("files-backup-review")
    }

    private func exportInitialLibraryAndChangeSettings(in destination: LocalFilesPath? = nil) throws -> (LocalFilesPath, [String: Any], String?) {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test", "--fresh-local-library-export"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "backup-settings"
        app.launch()
        XCTAssertTrue(app.buttons["Read settings and export"].waitForExistence(timeout: 20))
        prepareFilesProvider()
        let initial = try settings(snapshot())
        app.buttons["Import and export"].tap()
        visible(app.buttons["Export backup"]).tap()
        app.buttons["Export settings & library"].tap()
        let folder = openLocalRoundTripStorage(savedAt: destination)
        saveToLocalFiles()
        assertExportReturned("initial")
        app.buttons["Close backup test"].tap()
        let first = try snapshot()
        if folder == .appFolder {
            let onDisk = try XCTUnwrap(first["Elsepin-Library.json"] as? [String: Any])
            XCTAssertTrue(NSDictionary(dictionary: onDisk).isEqual(to: initial))
        }
        app.buttons["Change disposable settings"].tap()
        let changed = try settings(snapshot())
        XCTAssertFalse(NSDictionary(dictionary: initial).isEqual(to: changed))
        return (folder, changed, first["Elsepin-Library.json.bytes"] as? String)
    }

    private func assertExportReturned(_ stage: String, file: StaticString = #filePath, line: UInt = #line,
                                      onTimeout: (() -> String)? = nil) {
        let success = app.staticTexts["Backup exported."].waitForExistence(timeout: 15)
        let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].exists
        var detail = ""
        if !success {
            capture("files-\(stage)-notice-timeout")
            // Record the failure before any diagnostic navigation. Neither a
            // late notice nor a completed write can turn this into a pass.
            if !picker, let onTimeout { detail = onTimeout() }
        }
        XCTAssertTrue(success, "\(stage) export notice missing. Files open: \(picker). \(detail)", file: file, line: line)
        XCTAssertFalse(picker, "\(stage) export left Files open", file: file, line: line)
    }

    private func presentLocalReplacement() -> XCUIElement {
        visible(app.buttons["Export backup"]).tap()
        app.buttons["Export settings & library"].tap()
        let prompt = app.alerts["Replace Elsepin-Library.json?"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 10))
        XCTAssertTrue(prompt.staticTexts["This will overwrite the backup in the Elsepin folder on this device."].exists)
        XCTAssertFalse(app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].exists)
        for name in ["Replace", "Save a Copy…", "Cancel"] {
            XCTAssertTrue(prompt.buttons[name].isHittable)
        }
        capture("files-replace-confirmation")
        return prompt
    }

    func testLocalBackupCancelAndSaveCopyPreserveOriginal() throws {
        let (folder, changed, first) = try exportInitialLibraryAndChangeSettings(in: .appFolder)
        XCTAssertEqual(folder, .appFolder)
        let original = try XCTUnwrap(first)
        app.buttons["Import and export"].tap()
        let prompt = presentLocalReplacement()
        prompt.buttons["Cancel"].tap()
        XCTAssertTrue(prompt.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Backup exported."].exists)
        XCTAssertTrue(app.buttons["backup.export"].isEnabled)
        capture("files-replace-cancelled")
        app.buttons["Close backup test"].tap()
        let afterCancel = try snapshot()
        XCTAssertEqual(afterCancel["Elsepin-Library.json.bytes"] as? String, original)
        XCTAssertNil(afterCancel["Elsepin-Library 2.json"])
        app.buttons["Import and export"].tap()
        presentLocalReplacement().buttons["Save a Copy…"].tap()
        XCTAssertEqual(openLocalRoundTripStorage(savedAt: folder), folder)
        capture("files-new-copy-name")
        tapFilesSave()
        if app.buttons["Replace"].firstMatch.waitForExistence(timeout: 2) {
            capture("files-copy-unexpected-replace")
            XCTFail("Save a Copy must not ask to overwrite another file")
            return
        }
        assertExportReturned("copy") {
            let close = self.app.buttons["Close backup test"]
            guard close.exists, close.isHittable else { return "Could not inspect the saved files." }
            close.tap()
            guard let state = try? self.snapshot() else { return "Could not read the saved files." }
            let preserved = state["Elsepin-Library.json.bytes"] as? String == original
            let copy = state["Elsepin-Library 2.json"] as? [String: Any]
            let matches = copy.map { NSDictionary(dictionary: $0).isEqual(to: changed) } ?? false
            return "Original intact: \(preserved). Copy found: \(copy != nil). Settings match: \(matches)."
        }
        capture("files-new-copy-saved")
        app.buttons["Close backup test"].tap()
        let afterCopy = try snapshot()
        XCTAssertEqual(afterCopy["Elsepin-Library.json.bytes"] as? String, original)
        let copy = try XCTUnwrap(afterCopy["Elsepin-Library 2.json"] as? [String: Any])
        XCTAssertTrue(NSDictionary(dictionary: copy).isEqual(to: changed))
    }

    func testReplaceBackupReopensTheNewSettings() throws {
        let (folder, changed, first) = try exportInitialLibraryAndChangeSettings()
        app.buttons["Import and export"].tap()
        if folder == .appFolder {
            presentLocalReplacement().buttons["Replace"].tap()
        } else {
            // Provider-owned destinations still require the native Files confirmation.
            visible(app.buttons["Export backup"]).tap()
            app.buttons["Export settings & library"].tap()
            XCTAssertEqual(openLocalRoundTripStorage(savedAt: folder), folder)
            saveToLocalFiles(expectReplacement: true)
        }
        assertExportReturned("replace")
        capture("files-replace-saved")
        visible(app.buttons["Choose backup file"]).tap()
        XCTAssertEqual(openLocalRoundTripStorage(savedAt: folder), folder)
        let review = app.navigationBars["Review import"]
        _ = selectVisibleFile(named: "Elsepin-Library.json", captureName: "files-replaced-backup", until: review)
        XCTAssertTrue(review.exists)
        XCTAssertEqual(app.staticTexts["backup.review.summary"].label, "No changes selected")
        // Unchecked settings alone cannot distinguish a stale copy. If Files
        // returned the original, at least the two presets could be selected.
        expandSettings()
        let selectAll = app.buttons["Select all settings"]
        XCTAssertTrue(selectAll.waitForExistence(timeout: 5))
        XCTAssertFalse(selectAll.isEnabled, "Reopened the earlier settings after Replace")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Already the same'")).firstMatch.exists)
        capture("files-replaced-backup-review")
        visible(app.buttons["Cancel import"]).tap()
        app.buttons["Close backup test"].tap()
        let after = try snapshot()
        XCTAssertTrue(NSDictionary(dictionary: try settings(after)).isEqual(to: changed))
        if folder == .appFolder {
            let bytes = try XCTUnwrap(after["Elsepin-Library.json.bytes"] as? String)
            XCTAssertNotEqual(bytes, try XCTUnwrap(first))
            let onDisk = try XCTUnwrap(after["Elsepin-Library.json"] as? [String: Any])
            XCTAssertTrue(NSDictionary(dictionary: onDisk).isEqual(to: changed))
            XCTAssertNil(after["Elsepin-Library 2.json"])
        }
    }

    func testExportCancelAndRepeatedTapsPresentOneConfirmation() {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "home-solid-backup"
        app.launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        visible(app.buttons["Import & export"]).tap()
        XCTAssertTrue(app.navigationBars["Import & export"].waitForExistence(timeout: 10))
        let export = visible(app.buttons["backup.export"])
        XCTAssertTrue(export.isEnabled)
        capture("backup-export-enabled-row")

        // Rapid taps must present one confirmation, not stacked dialogs or exporters.
        export.tap()
        if export.isHittable { export.tap() }
        let confirm = app.buttons["Export settings & library"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        let matches = app.buttons.matching(NSPredicate(format: "label == %@", "Export settings & library"))
        XCTAssertEqual(matches.count, 1, "Repeated taps must not stack confirmations")
        capture("backup-export-anchored-confirmation")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertTrue(export.isEnabled, "Cancel returns to an enabled row")
        XCTAssertFalse(app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].exists,
                       "Cancelling the confirmation must not open Files")
        capture("backup-export-reenabled-row")
    }

    func testSolidTabsLeaveSettingsAndPastedBackupReviewReachable() {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "home-solid-backup"
        app.launch()
        let settingsTab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 20))
        settingsTab.tap()

        func bottomControl(_ label: String) -> XCUIElement {
            let button = app.buttons[label]
            for _ in 0..<8 {
                if button.exists && button.isHittable && button.frame.maxY <= settingsTab.frame.minY { return button }
                app.swipeUp()
            }
            XCTFail("\(label) must scroll fully above solid navigation")
            return button
        }

        visible(app.buttons["Privacy & history"]).tap()
        XCTAssertTrue(app.navigationBars["Privacy & history"].waitForExistence(timeout: 10))
        _ = bottomControl("Wipe everything…")
        app.navigationBars.buttons.firstMatch.tap()

        bottomControl("About Elsepin").tap()
        XCTAssertTrue(app.navigationBars["About Elsepin"].waitForExistence(timeout: 10))
        _ = bottomControl("Licenses & acknowledgments")
        app.navigationBars.buttons.firstMatch.tap()

        app.swipeDown()
        visible(app.buttons["Import & export"]).tap()
        let paste = app.buttons["backup.paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 10))
        XCTAssertTrue(paste.isEnabled)
        paste.tap()
        let review = app.navigationBars["Review import"]
        XCTAssertTrue(review.waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["backup.review.summary"].label, "1 pin")
        _ = bottomControl("Cancel import")
        bottomControl("backup.review.apply").tap()
        XCTAssertTrue(importConfirmation.waitForExistence(timeout: 5))
        capture("backup-confirmation-above-solid-tabs")
        importConfirmation.tap()
        XCTAssertTrue(app.staticTexts["Import complete. 1 pin."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Import & export"].exists)

        paste.tap()
        XCTAssertTrue(review.waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["backup.review.summary"].label, "No changes selected")
        XCTAssertFalse(app.buttons["backup.review.apply"].isEnabled)
        bottomControl("Cancel import").tap()
        XCTAssertTrue(app.navigationBars["Import & export"].exists)

        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(app.buttons["Options for New backup pin"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Options for Test botanical garden walking route beside the riverside observatory and community orchard"].exists)
        XCTAssertFalse(app.buttons["Options for Incoming duplicate pin"].exists)
    }

    func testDarkNarrowReviewGivesRoutesPinsAndAreasSeparateSelectionRows() {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test", "--short-sample", "--dark", "--narrow", "--include-review-pin"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "home-backup-legacy-area"
        app.launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        visible(app.buttons["Import & export"]).tap()
        XCTAssertTrue(app.navigationBars["Import & export"].waitForExistence(timeout: 5))
        let paste = app.buttons["backup.paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 10))
        XCTAssertTrue(paste.isEnabled)
        paste.tap()
        let summary = app.staticTexts["backup.review.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertEqual(summary.label, "1 pin · 1 route · 1 area")
        for (group, title, remaining) in [("Routes", "Orchard path", "1 pin · 1 area"),
                                          ("Pins", "New backup pin", "1 area"),
                                          ("Named areas", "Riverside Gardens and East Gate", "No changes selected")] {
            let heading = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", group)).firstMatch
            XCTAssertTrue(heading.isHittable)
            heading.tap()
            let item = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 5))
            XCTAssertTrue(item.isHittable)
            XCTAssertEqual(item.value as? String, "Selected for import")
            XCTAssertGreaterThan(item.frame.width, 320 * 0.6)
            XCTAssertGreaterThanOrEqual(item.frame.minY, heading.frame.maxY - 1)
            capture("dark-review-" + group)
            item.tap()
            XCTAssertEqual(item.value as? String, "Not selected")
            XCTAssertEqual(summary.label, remaining)
            heading.tap()
            XCTAssertTrue(item.waitForNonExistence(timeout: 5))
        }
        let apply = app.buttons["backup.review.apply"]
        XCTAssertTrue(apply.exists)
        XCTAssertFalse(apply.isEnabled)
        capture("dark-review-none")
        app.buttons["Cancel import"].tap()
        XCTAssertTrue(app.navigationBars["Import & export"].waitForExistence(timeout: 5))
    }

    func testMixedBackupPersistsRouteAndLegacyAreaThroughRecentlyDeleted() {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test", "--short-sample"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "home-backup-legacy-area"
        let area = "Riverside Gardens and East Gate"
        let summary = app.staticTexts["backup.review.summary"]
        let apply = app.buttons["backup.review.apply"]
        let options = app.buttons["Options for " + area]
        let deleted = app.buttons["library.recentlyDeleted"]

        func reviewBackup() {
            let settings = app.tabBars.buttons["Settings"]
            XCTAssertTrue(settings.waitForExistence(timeout: 20))
            settings.tap()
            visible(app.buttons["Import & export"]).tap()
            let paste = app.buttons["backup.paste"]
            XCTAssertTrue(paste.waitForExistence(timeout: 10))
            paste.tap()
            XCTAssertTrue(summary.waitForExistence(timeout: 10))
        }
        func openAreas() {
            let library = app.tabBars.buttons["Library"]
            XCTAssertTrue(library.waitForExistence(timeout: 20))
            library.tap()
            let routes = app.buttons["library.category.routes"]
            XCTAssertTrue(routes.waitForExistence(timeout: 10))
            routes.tap()
            XCTAssertTrue(routes.isSelected)
            XCTAssertTrue(app.buttons["Options for Orchard path"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["Options for Riverside Walk"].exists, "The original route must survive import")
            let areas = app.buttons["library.category.areas"]
            areas.tap()
            XCTAssertTrue(areas.isSelected)
            XCTAssertTrue(options.waitForExistence(timeout: 10), "The full 31-character area name must survive")
            XCTAssertFalse(deleted.exists)
        }

        app.launch()
        reviewBackup()
        XCTAssertEqual(summary.label, "1 route · 1 area")
        let areas = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Named areas'")).firstMatch
        areas.tap()
        let selected = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", area)).firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout: 5))
        XCTAssertEqual(selected.value as? String, "Selected for import")
        XCTAssertGreaterThan(selected.frame.width, app.frame.width * 0.6,
                             "The area must have its own readable row below the disclosure")
        XCTAssertGreaterThanOrEqual(selected.frame.minY, areas.frame.maxY - 1)
        capture("mixed-backup-01-selected")
        selected.tap()
        XCTAssertEqual(selected.value as? String, "Not selected")
        XCTAssertEqual(summary.label, "1 route")
        selected.tap()
        XCTAssertEqual(selected.value as? String, "Selected for import")
        XCTAssertEqual(summary.label, "1 route · 1 area")
        visible(apply).tap()
        XCTAssertTrue(importConfirmation.waitForExistence(timeout: 5))
        importConfirmation.tap()
        XCTAssertTrue(app.staticTexts["Import complete. 1 route · 1 area."].waitForExistence(timeout: 10))
        capture("mixed-backup-02-complete")

        app.terminate()
        app.launchArguments.append("--preserve-backup-test-data")
        app.launch()
        reviewBackup()
        XCTAssertEqual(summary.label, "No changes selected", "Both source IDs must have persisted")
        XCTAssertFalse(visible(apply).isEnabled)
        capture("mixed-backup-03-reopened")
        visible(app.buttons["Cancel import"]).tap()
        XCTAssertTrue(app.navigationBars["Import & export"].waitForExistence(timeout: 5))
        openAreas()
        capture("mixed-backup-04-library")
        options.tap()
        let delete = app.buttons["Delete area"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        let confirm = app.alerts["Delete area?"].buttons["Delete area"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["No areas"].waitForExistence(timeout: 5))
        XCTAssertTrue(deleted.waitForExistence(timeout: 5))
        deleted.tap()
        let select = app.buttons["recentlyDeleted.select"]
        XCTAssertTrue(select.waitForExistence(timeout: 5))
        select.tap()
        let item = app.buttons["recentlyDeleted.row." + area]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
        XCTAssertTrue(item.isSelected)
        capture("mixed-backup-05-recently-deleted")
        app.buttons["recentlyDeleted.restoreSelected"].tap()
        XCTAssertTrue(app.staticTexts["Nothing recently deleted"].waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        openAreas()
        capture("mixed-backup-06-restored-after-relaunch")
        reviewBackup()
        XCTAssertEqual(summary.label, "No changes selected", "Restoring must keep the original area identity")
        XCTAssertFalse(visible(apply).isEnabled)
        capture("mixed-backup-07-identities-preserved")
    }

    func testSelectiveWidgetImportLeavesUncheckedPinEmpty() throws {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "backup-widget-review"
        app.launch()
        let open = app.buttons["Import and export"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        let before = try snapshot()["pinCount"] as? Int
        XCTAssertEqual(before, 1)
        open.tap()
        let include = app.switches["backup.export.widgets"].firstMatch
        XCTAssertTrue(include.waitForExistence(timeout: 8))
        XCTAssertEqual(include.value as? String, "0")
        visible(include).coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(include.value as? String, "1")
        capture("widget-backup-export")
        let paste = app.buttons["backup.paste"]
        if !paste.isHittable { app.swipeDown() }
        paste.tap()
        let summary = app.staticTexts["backup.review.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 8))
        XCTAssertEqual(summary.label, "1 pin")
        let pins = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pins'")).firstMatch
        pins.tap()
        visible(app.buttons["Select none"].firstMatch).tap()
        pins.tap()
        let widgets = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'My widgets'")).firstMatch
        visible(widgets).tap()
        let saturday = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Saturday'")).firstMatch
        let sunday = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sunday'")).firstMatch
        visible(saturday).tap()
        XCTAssertEqual(summary.label, "1 widget · 1 empty tile")
        capture("widget-backup-selected")
        applyImport()
        XCTAssertEqual(try snapshot()["pinCount"] as? Int, before)
        open.tap()
        XCTAssertTrue(paste.waitForExistence(timeout: 8))
        paste.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 8))
        XCTAssertEqual(summary.label, "1 pin")
        visible(widgets).tap()
        XCTAssertTrue(saturday.waitForExistence(timeout: 8))
        XCTAssertFalse(saturday.isEnabled)
        XCTAssertTrue(sunday.isEnabled)
        capture("widget-backup-reopened")
    }

    func testHistoryImportExplainsClearingAndShorteningBeforeCancel() throws {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test", "--short-sample"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "backup-history-warning"
        app.launch()
        let open = app.buttons["Import and export"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        let original = try settings(snapshot()) as NSDictionary
        open.tap()
        let paste = app.buttons["backup.paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 10))
        XCTAssertTrue(paste.isEnabled)
        capture("history-warning-01-paste")
        paste.tap()
        let review = app.navigationBars["Review import"]
        XCTAssertTrue(review.waitForExistence(timeout: 10))
        let apply = app.buttons["backup.review.apply"]
        XCTAssertFalse(visible(apply).isEnabled)
        expandSettings()
        visible(app.buttons["Select all settings"]).tap()
        let saveHistory = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Save recent locations'")).firstMatch
        XCTAssertEqual(visible(saveHistory).value as? String, "Selected for import")
        capture("history-warning-02-both-selected")

        func reviewWarning(_ expected: String, excluding other: String, captureName: String) {
            visible(apply).tap()
            XCTAssertTrue(importConfirmation.waitForExistence(timeout: 5))
            let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", expected)).firstMatch
            XCTAssertTrue(text.waitForExistence(timeout: 5))
            XCTAssertTrue(text.isHittable)
            XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", other)).firstMatch.exists)
            capture(captureName)
            let cancel = app.buttons["Keep reviewing"].firstMatch
            if cancel.exists && cancel.isHittable {
                cancel.tap()
            } else {
                // A compact popover uses an outside tap for cancellation.
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.1)).tap()
            }
            XCTAssertTrue(importConfirmation.waitForNonExistence(timeout: 5))
            XCTAssertTrue(review.exists)
        }
        let clear = "Turning off history clears recent pins, recent routes, trip history and recent-pin recovery copies."
        let shorten = "Entries older than 24 hours or without a valid date will be removed from recent locations and trip history."
        reviewWarning(clear, excluding: shorten, captureName: "history-warning-03-clear")
        visible(saveHistory).tap()
        XCTAssertEqual(saveHistory.value as? String, "Not selected")
        reviewWarning(shorten, excluding: clear, captureName: "history-warning-04-limit")
        visible(app.buttons["Cancel import"]).tap()
        XCTAssertTrue(app.staticTexts["Import canceled. Nothing was changed."].waitForExistence(timeout: 5))
        capture("history-warning-05-cancelled")
        app.buttons["Close backup test"].tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        XCTAssertEqual(try settings(snapshot()) as NSDictionary, original)
    }

    func testUnreadableAreasProtectSessionAndAllowRouteOnlyRetry() throws {
        try checkUnreadableLibraryList(pins: false)
    }

    func testUnreadablePinsProtectSessionAndAllowRouteOnlyRetry() throws {
        try checkUnreadableLibraryList(pins: true)
    }

    private func checkUnreadableLibraryList(pins: Bool) throws {
        let group = pins ? "pins" : "areas"
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test", "--short-sample"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "backup-unreadable-" + group
        app.launch()
        let check = app.buttons["Try saving and restoring"]
        let open = app.buttons["Import and export"]
        XCTAssertTrue(check.waitForExistence(timeout: 20))
        let initial = try snapshot()
        let previous = try XCTUnwrap(initial["previousBackup"] as? String)
        let routes = try XCTUnwrap(initial["readableTripCount"] as? Int)
        XCTAssertEqual(initial["settingsExported"] as? Bool, false)
        check.tap()
        let guarded = try snapshot()
        XCTAssertEqual(guarded["originalKept"] as? Bool, true)
        XCTAssertEqual(guarded["editBlocked"] as? Bool, true)
        XCTAssertEqual(guarded["restoreBlocked"] as? Bool, true)
        open.tap()
        visible(app.buttons["Export backup"]).tap()
        app.buttons["Export settings & library"].tap()
        let error = "Saved \(group) couldn’t be verified. Your original data was kept."
        XCTAssertTrue(app.staticTexts[error + " You can still export Settings."].waitForExistence(timeout: 10))
        XCTAssertFalse(app.alerts["Replace Elsepin-Library.json?"].exists)
        capture("unreadable-\(group)-export-blocked")
        visible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Backup contents'")).firstMatch).tap()
        app.buttons["Settings"].tap()
        visible(app.buttons["Export backup"]).tap()
        app.buttons["Export settings"].tap()
        let replace = app.alerts["Replace Elsepin-Settings.json?"].buttons["Replace"]
        XCTAssertTrue(replace.waitForExistence(timeout: 10))
        replace.tap()
        assertExportReturned("settings")
        func review() {
            visible(app.buttons["backup.paste"]).tap()
            XCTAssertTrue(app.navigationBars["Review import"].waitForExistence(timeout: 10))
            XCTAssertEqual(app.staticTexts["backup.review.summary"].label, pins ? "1 pin · 1 route · 1 area" : "1 route · 1 area")
        }
        review()
        visible(app.buttons["backup.review.apply"]).tap()
        XCTAssertTrue(importConfirmation.waitForExistence(timeout: 5))
        importConfirmation.tap()
        let warning = error + (pins ? " Deselect pins to import other items." : " Deselect named areas to import other items.")
        XCTAssertTrue(app.staticTexts[warning].waitForExistence(timeout: 5))
        capture("unreadable-\(group)-mixed-review")
        visible(app.buttons["Cancel import"]).tap()
        app.buttons["Close backup test"].tap()
        let blocked = try snapshot()
        XCTAssertEqual(blocked["settingsExported"] as? Bool, true)
        XCTAssertEqual(blocked["previousBackup"] as? String, previous)
        XCTAssertEqual(blocked["originalKept"] as? Bool, true)
        for key in ["readableTripCount", "pinCount", "areaCount"] {
            XCTAssertEqual(blocked[key] as? Int, initial[key] as? Int)
        }
        open.tap()
        review()
        for name in pins ? ["Pins", "Named areas"] : ["Named areas"] {
            let disclosure = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            visible(disclosure).tap()
            visible(app.buttons["Select none"].firstMatch).tap()
            disclosure.tap()
        }
        XCTAssertEqual(app.staticTexts["backup.review.summary"].label, "1 route")
        capture("unreadable-\(group)-route-only")
        applyImport()
        app.terminate()
        app.launchArguments.append("--preserve-backup-test-data")
        app.launch()
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        let reopened = try snapshot()
        XCTAssertEqual(reopened["readableTripCount"] as? Int, routes + 1)
        XCTAssertEqual(reopened["originalKept"] as? Bool, true)
        XCTAssertEqual(reopened["previousBackup"] as? String, previous)
        XCTAssertEqual(reopened["areaCount"] as? Int, initial["areaCount"] as? Int)
        XCTAssertEqual(reopened["pinCount"] as? Int, initial["pinCount"] as? Int)
    }

    func testUnreadableTripsBlockBothTripExportsButAllowSettings() throws {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "backup-unreadable-trips"
        app.launch()
        XCTAssertTrue(app.buttons["Read settings and export"].waitForExistence(timeout: 20))
        let error = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Export stopped. Saved trips couldn’t be read.")).firstMatch
        let contents = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Backup contents'")).firstMatch
        let nativePicker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
        app.buttons["Import and export"].tap()

        func assertExportBlocked(_ confirmation: String) {
            visible(app.buttons["Export backup"]).tap()
            app.buttons[confirmation].tap()
            XCTAssertTrue(error.waitForExistence(timeout: 10))
            XCTAssertFalse(nativePicker.waitForExistence(timeout: 2))
        }
        assertExportBlocked("Export settings & library")
        visible(contents).tap()
        app.buttons["Saved pins, routes & areas"].tap()
        assertExportBlocked("Export saved pins, routes & areas")
        capture("unreadable-trips-export-blocked")

        app.buttons["Close backup test"].tap()
        let after = try snapshot()
        XCTAssertEqual(after["originalKept"] as? Bool, true)
        XCTAssertNil(after["readableTripCount"])

        prepareFilesProvider()
        app.buttons["Import and export"].tap()
        visible(contents).tap()
        app.buttons["Settings"].tap()
        visible(app.buttons["Export backup"]).tap()
        app.buttons["Export settings"].tap()
        XCTAssertTrue(nativePicker.waitForExistence(timeout: 25))
        capture("unreadable-trips-settings-export-available")
    }

    func testCorruptionAfterLibraryOpenedBlocksTripExport() throws {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "backup-late-trip-corruption"
        app.launch()
        let corrupt = app.buttons["Corrupt trips after opening library"]
        XCTAssertTrue(corrupt.waitForExistence(timeout: 20))
        corrupt.tap()
        XCTAssertEqual(try snapshot()["originalKept"] as? Bool, true)

        app.buttons["Import and export"].tap()
        visible(app.buttons["Export backup"]).tap()
        app.buttons["Export settings & library"].tap()
        let error = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Export stopped. Saved trips couldn’t be read.")).firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].exists)
        app.buttons["Close backup test"].tap()
        XCTAssertEqual(try snapshot()["originalKept"] as? Bool, true)
    }

    func testSettingsExportFileSelectiveImportAndRelaunch() throws {
        app = XCUIApplication()
        app.launchArguments = ["--elsepin-ui-test"]
        app.launchEnvironment["ELSEPIN_TEST_SCENARIO"] = "backup-settings"
        app.launch()
        XCTAssertTrue(app.buttons["Read settings and export"].waitForExistence(timeout: 20))
        prepareFilesProvider()
        let malformed = exportValidationFixture(named: "Malformed-Validation-Backup.json")
        let baseline = try snapshot()
        XCTAssertNil(baseline["export"], "An earlier settings export must not satisfy this run")
        XCTAssertEqual(baseline["readableTripCount"] as? Int, 1)
        XCTAssertEqual(baseline["pinCount"] as? Int, 1)
        let original = try settings(baseline)
        app.buttons["Import and export"].tap()
        visible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Backup contents'")).firstMatch).tap()
        app.buttons["Settings"].tap()
        app.buttons["Export backup"].tap()
        app.buttons["Export settings"].tap()
        capture("32-native-settings-export-picker")
        // Files may restore a different local folder for the real export.
        let settingsFolder = openLocalRoundTripStorage()
        capture("33-local-export-destination")
        saveToLocalFiles()
        XCTAssertTrue(app.staticTexts["Backup exported."].waitForExistence(timeout: 10))
        app.buttons["Close backup test"].tap()
        var exported = try snapshot()
        for _ in 0..<20 where exported["export"] == nil {
            Thread.sleep(forTimeInterval: 0.5)
            exported = try snapshot()
        }
        XCTAssertEqual(exported["valid"] as? Bool, true)
        XCTAssertEqual(exported["folder"] as? String, settingsFolder.rawValue,
                       "The observed settings file must come from the folder selected in Files")
        let backup = try XCTUnwrap(exported["export"] as? [String: Any])
        XCTAssertEqual(backup["categories"] as? [String], ["settings"])
        XCTAssertEqual((backup["trips"] as? [Any])?.count, 0)
        XCTAssertEqual((backup["places"] as? [Any])?.count, 0)
        let exportedSettings = try XCTUnwrap(backup["preferences"] as? [String: Any])
        XCTAssertTrue(NSDictionary(dictionary: original).isEqual(to: exportedSettings))
        let filename = try XCTUnwrap(exported["file"] as? String)

        app.buttons["Change disposable settings"].tap()
        let changed = try settings(snapshot())
        XCTAssertFalse(NSDictionary(dictionary: original).isEqual(to: changed))
        openImport(named: filename, in: settingsFolder)
        XCTAssertEqual(app.staticTexts["backup.review.summary"].label, "No changes selected")
        XCTAssertTrue(app.buttons["Settings · Keep current"].exists)
        XCTAssertFalse(visible(app.buttons["backup.review.apply"]).isEnabled, "Settings must start unchecked")
        capture("34-import-starts-unchecked")
        // Back retains the valid preview. Canceling Files while choosing a
        // replacement must keep that preview available and release the picker.
        let review = app.navigationBars["Review import"]
        review.buttons["BackButton"].tap()
        let chooseFile = app.buttons["Choose backup file"]
        XCTAssertTrue(chooseFile.waitForExistence(timeout: 5))
        chooseFile.tap()
        let cancelFiles = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].buttons["Cancel"]
        XCTAssertTrue(cancelFiles.waitForExistence(timeout: 25))
        cancelFiles.tap()
        XCTAssertTrue(app.staticTexts["No file selected. Your previous preview is unchanged."].waitForExistence(timeout: 10))
        XCTAssertTrue(chooseFile.isEnabled)
        app.buttons["Review selected backup"].tap()
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        XCTAssertFalse(visible(app.buttons["backup.review.apply"]).isEnabled)

        // Replace through the real picker with truncated JSON. The rejection
        // must leave the previous preview available and let Files open again.
        review.buttons["BackButton"].tap()
        XCTAssertTrue(chooseFile.waitForExistence(timeout: 5))
        chooseFile.tap()
        let invalidBackup = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@",
            "This isn't a complete Elsepin backup.")).firstMatch
        selectFile(named: malformed.name, in: malformed.folder, captureName: "34a-malformed-json-in-files", until: invalidBackup)
        XCTAssertFalse(review.exists)
        XCTAssertTrue(chooseFile.isEnabled)
        capture("34b-malformed-json-rejected")
        app.buttons["Review selected backup"].tap()
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        XCTAssertFalse(visible(app.buttons["backup.review.apply"]).isEnabled)
        review.buttons["BackButton"].tap()
        XCTAssertTrue(chooseFile.waitForExistence(timeout: 5))
        chooseFile.tap()
        selectFile(named: filename, in: settingsFolder, captureName: "34c-valid-json-retry-in-files", until: review)
        XCTAssertFalse(visible(app.buttons["backup.review.apply"]).isEnabled)
        visible(app.buttons["Cancel import"]).tap()
        app.buttons["Close backup test"].tap()
        let afterCancel = try snapshot()
        XCTAssertTrue(NSDictionary(dictionary: try settings(afterCancel)).isEqual(to: changed),
            "Canceling the picker or review, or rejecting malformed JSON, changed settings")
        XCTAssertEqual(afterCancel["tripCount"] as? Int, baseline["tripCount"] as? Int)
        XCTAssertEqual(afterCancel["pinCount"] as? Int, baseline["pinCount"] as? Int)

        openImport(named: filename, in: settingsFolder)
        expandSettings()
        visible(app.buttons["Select all settings"]).tap()
        let drive = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Drive preset'")).firstMatch
        visible(drive).tap()
        XCTAssertEqual(drive.value as? String, "Not selected")
        capture("35-import-leaves-drive-unchecked")
        applyImport()
        let beforeRelaunch = try snapshot()
        add(try evidenceAttachment(beforeRelaunch, named: "selective-backup-before-relaunch"))
        let partial = try settings(beforeRelaunch)
        var expectedPartial = original
        var speeds = try XCTUnwrap(original["usualSpeeds"] as? [String: Any])
        speeds["drive"] = 1
        expectedPartial["usualSpeeds"] = speeds
        XCTAssertTrue(NSDictionary(dictionary: partial).isEqual(to: expectedPartial), "Selective import changed an unchecked value or missed a selected value")

        app.terminate()
        app.launchArguments.append("--preserve-backup-test-data")
        app.launch()
        XCTAssertTrue(app.buttons["Read settings and export"].waitForExistence(timeout: 20))
        let partialAfterRelaunch = try snapshot()
        add(try evidenceAttachment(partialAfterRelaunch, named: "selective-backup-after-relaunch"))
        XCTAssertTrue(NSDictionary(dictionary: try settings(partialAfterRelaunch)).isEqual(to: expectedPartial),
            "Selected settings or the unchecked Drive preset did not persist through relaunch")
        XCTAssertEqual(partialAfterRelaunch["tripCount"] as? Int, baseline["tripCount"] as? Int)
        XCTAssertEqual(partialAfterRelaunch["pinCount"] as? Int, baseline["pinCount"] as? Int)
        capture("35a-selective-settings-after-relaunch")

        openImport(named: filename, in: settingsFolder)
        expandSettings()
        XCTAssertEqual(visible(drive).value as? String, "Not selected")
        visible(app.buttons["Select all settings"]).tap()
        XCTAssertEqual(visible(drive).value as? String, "Selected for import")
        XCTAssertTrue(visible(app.buttons["Settings · 1 selected"]).exists)
        app.swipeDown()
        XCTAssertEqual(app.staticTexts["backup.review.summary"].label, "1 setting")
        applyImport()
        XCTAssertTrue(NSDictionary(dictionary: try settings(snapshot())).isEqual(to: original))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Read settings and export"].waitForExistence(timeout: 20))
        let reopened = try snapshot()
        XCTAssertTrue(NSDictionary(dictionary: try settings(reopened)).isEqual(to: original), "Restored settings did not persist through relaunch")
        XCTAssertEqual(reopened["tripCount"] as? Int, baseline["tripCount"] as? Int)
        XCTAssertEqual(reopened["pinCount"] as? Int, baseline["pinCount"] as? Int)
        openImport(named: filename, in: settingsFolder)
        XCTAssertFalse(visible(app.buttons["backup.review.apply"]).isEnabled, "Reimport should have no settings left to change")
        expandSettings()
        let selectAll = app.buttons["Select all settings"]
        XCTAssertTrue(selectAll.waitForExistence(timeout: 5))
        XCTAssertFalse(selectAll.isEnabled, "All settings should match the restored backup")
        capture("36-reimport-after-relaunch-no-changes")
        visible(app.buttons["Cancel import"]).tap()
        app.buttons["Close backup test"].tap()

        // Keep the existing paste alternative working, using bytes from the
        // real export above rather than constructing an artificial backup.
        app.buttons["Change disposable settings"].tap()
        app.buttons["Copy exported backup text"].tap()
        app.buttons["Import and export"].tap()
        let paste = app.buttons["backup.paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 5))
        XCTAssertTrue(paste.isEnabled)
        paste.tap()
        XCTAssertTrue(app.navigationBars["Review import"].waitForExistence(timeout: 10))
        expandSettings()
        visible(app.buttons["Select all settings"]).tap()
        capture("37-paste-import-retained")
        applyImport()
        XCTAssertTrue(NSDictionary(dictionary: try settings(snapshot())).isEqual(to: original))
    }
}
