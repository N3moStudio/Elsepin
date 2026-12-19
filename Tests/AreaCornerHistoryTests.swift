import XCTest
@testable import SessionPresentation

final class AreaCornerHistoryTests: XCTestCase {
    private let points = [RoutePoint(latitude: 1, longitude: 1), RoutePoint(latitude: 1, longitude: 2), RoutePoint(latitude: 2, longitude: 2)]

    func testExistingCornersCanBeUndoneAndRedoneInOrder() {
        var history = AreaCornerHistory(points)
        history.undo(); history.undo()
        XCTAssertEqual(history.points, Array(points.prefix(1)))
        history.redo(); history.redo()
        XCTAssertEqual(history.points, points)
        XCTAssertFalse(history.canRedo)
    }

    func testNewCornerOrEditedOutlineDiscardsRedo() {
        var history = AreaCornerHistory(points)
        history.undo()
        let revised = history.points + [RoutePoint(latitude: 3, longitude: 3)]
        history.replace(revised)
        XCTAssertFalse(history.canRedo)
        history.redo()
        XCTAssertEqual(history.points, revised)
    }

    func testReopeningSavedOutlineDoesNotRestorePreviousRedo() {
        var history = AreaCornerHistory(points)
        history.undo()
        let reopened = AreaCornerHistory(history.points)
        XCTAssertFalse(reopened.canRedo)
        XCTAssertTrue(reopened.canUndo)
        var empty = AreaCornerHistory([])
        empty.undo(); empty.redo()
        XCTAssertFalse(empty.canUndo)
        XCTAssertFalse(empty.canRedo)
    }

    func testOneCommittedDragRestoresTheMovedCornerAndKeepsTheLastOne() {
        var history = AreaCornerHistory(points)
        var moved = points
        moved[0] = RoutePoint(latitude: 0.9, longitude: 1.2)
        history.replace(moved)
        history.undo()
        XCTAssertEqual(history.points, points)
        history.redo()
        XCTAssertEqual(history.points, moved)
        history.undo()
        history.undo()
        XCTAssertEqual(history.points, Array(points.prefix(2)))
        history.redo()
        history.redo()
        XCTAssertEqual(history.points, moved)
    }

    func testInsertionAndDeletionUndoAtTheSelectedIndex() {
        var history = AreaCornerHistory(points)
        var extended = points
        extended.insert(RoutePoint(latitude: 1.2, longitude: 1.5), at: 1)
        history.replace(extended)
        var revised = extended
        revised.remove(at: 2)
        history.replace(revised)
        history.undo()
        XCTAssertEqual(history.points, extended)
        history.undo()
        XCTAssertEqual(history.points, points)
        history.redo()
        history.redo()
        XCTAssertEqual(history.points, revised)
    }

    func testNoOpAndRejectedEditsLeaveRedoIntact() {
        var history = AreaCornerHistory(points)
        history.undo()
        let unchanged = history.points
        history.replace(unchanged)
        history.replace([RoutePoint(latitude: 91, longitude: 2)])
        history.replace(Array(repeating: points[0], count: 201))
        XCTAssertEqual(history.points, unchanged)
        history.redo()
        XCTAssertEqual(history.points, points)
    }

    func testExhaustingEditHistoryCannotRemoveAnUnrelatedSavedCorner() {
        var history = AreaCornerHistory(points)
        for i in 1...201 {
            var revised = points
            revised[0] = RoutePoint(latitude: 1 + Double(i) / 1000, longitude: 1)
            history.replace(revised)
        }
        for _ in 1...201 { history.undo() }
        XCTAssertFalse(history.canUndo)
        XCTAssertEqual(history.points.count, points.count)
        XCTAssertEqual(history.points[0].latitude, 1.001, accuracy: 0.000001)
    }
}
