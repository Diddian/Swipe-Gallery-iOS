import Foundation

@main
struct GalleryDragSelectionChecks {
    static func main() {
        let grid = GalleryDragGrid(width: 300, itemCount: 8)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        precondition(grid.index(at: p(0, 0)) == 0)
        precondition(grid.index(at: p(299, 199)) == 5)
        precondition(grid.index(at: p(250, 250)) == nil)
        precondition(grid.index(at: p(300, 70)) == nil)
        precondition(grid.index(at: p(50, -1)) == nil)
        precondition(grid.index(at: p(.nan, 0)) == nil)
        precondition(GalleryDragGrid(width: 0, itemCount: 8).region(from: p(0, 0), to: p(200, 200)) == nil)
        precondition(grid.region(from: p(250, 250), to: p(40, 40)) == nil) // Empty tail tile cannot start drag.

        let initial: Set<Int> = [2, 4]
        var selection = initial
        var rectangle = GallerySelectionRectangle(start: p(10, 25))
        func extend(_ point: CGPoint, expecting expected: Set<Int>) -> GallerySelectionRectangle.Delta {
            let delta = rectangle.extend(to: point, in: grid)
            selection = GallerySelectionRectangle.updatedSelection(
                selection, adding: Set(delta.added), removing: Set(delta.removed), preserving: initial
            )
            precondition(selection == expected, "Unexpected rectangle \(selection.sorted())")
            return delta
        }
        let expand = extend(p(290, 245), expecting: Set(0..<8))
        precondition(expand.added.count == 8 && expand.removed.isEmpty)
        let sameTile = extend(p(299, 299), expecting: Set(0..<8))
        precondition(sameTile.isEmpty)
        let shrink = extend(p(15, 30), expecting: [0, 2, 4])
        precondition(Set(shrink.removed) == Set(1..<8) && shrink.added.isEmpty)
        _ = extend(p(380, 125), expecting: Set(0..<6))
        _ = extend(p(-50, 245), expecting: [0, 2, 3, 4, 6])
        precondition(extend(p(.nan, 0), expecting: [0, 2, 3, 4, 6]).isEmpty)
        // Preview is an independent transaction: nothing mutates the owner's
        // committed set until the matching successful lift. A late cancellation
        // cannot remove a newer tap or rectangle.
        let tokenA = UUID()
        let tokenB = UUID()
        var owner: Set<Int> = [2, 4]
        var pending = GallerySelectionPreview<Int>()
        precondition(!pending.isActive && pending.selected == nil)
        pending.begin(tokenA, committed: owner)
        pending.change(tokenA, adding: [0, 1, 2, 3], removing: [])
        precondition(owner == [2, 4] && pending.selected == [0, 1, 2, 3, 4])
        pending.change(tokenA, adding: [], removing: [1, 2, 3])
        precondition(owner == [2, 4] && pending.selected == [0, 2, 4])
        pending.cancel(tokenA)
        precondition(!pending.isActive && owner == [2, 4])
        precondition(pending.finish(tokenA) == nil)

        pending.begin(tokenA, committed: owner)
        pending.change(tokenA, adding: [0, 1], removing: [])
        pending.invalidate() // interrupted by a competing committed tap
        owner.insert(1)
        pending.cancel(tokenA) // UIKit rollback arrives later
        precondition(owner == [1, 2, 4] && !pending.isActive)
        pending.begin(tokenB, committed: owner)
        pending.change(tokenB, adding: [7], removing: [])
        pending.cancel(tokenA)
        pending.change(tokenA, adding: [6], removing: [7])
        precondition(pending.finish(tokenA) == nil)
        precondition(pending.isActive && pending.selected == [1, 2, 4, 7])
        owner = pending.finish(tokenB)!
        precondition(owner == [1, 2, 4, 7] && !pending.isActive)
        pending.cancel(tokenB)
        precondition(owner == [1, 2, 4, 7])
        switch GallerySelectionEvent<Int>.cancelled(tokenB).map({ _ -> String in
            preconditionFailure("Cancellation must not resolve obsolete photo indices")
        }) {
        case .cancelled(let token): precondition(token == tokenB)
        default: preconditionFailure("Lost gesture identity")
        }

        var reverse = GallerySelectionRectangle(start: p(150, 150))
        precondition(Set(reverse.extend(to: p(15, -90), in: grid).added) == [0, 1, 3, 4])
        let crossedOrigin = reverse.extend(to: p(290, 280), in: grid)
        precondition(Set(crossedOrigin.removed) == [0, 1, 3] && Set(crossedOrigin.added) == [5, 7])
        let edgeMovement = reverse.extend(to: p(290, 95), in: grid)
        precondition(Set(edgeMovement.removed) == [7] && Set(edgeMovement.added) == [1, 2])

        // Exhaust the cell endpoints (plus overshoot) across small partial-last-row grids.
        // Compare every delta against a separately computed naive rectangle occupancy oracle.
        let coordinates: [Int] = [-10, 50, 100, 150, 200, 250, 310]
        var comparisons = 0
        for count in 1...8 {
            let grid = GalleryDragGrid(width: 300, itemCount: count)
            for original in 0..<count {
                let col = original % 3
                let row = original / 3
                var box = GallerySelectionRectangle(start: p(CGFloat(col * 100 + 50), CGFloat(row * 100 + 50)))
                var previous = Set<Int>()
                for x in coordinates {
                    for y in coordinates {
                        let cornerColumn = max(0, min(2, x / 100))
                        let cornerRow = max(0, min((count - 1) / 3, y / 100))
                        let expected = Set((0..<count).filter { id in
                            (min(col, cornerColumn)...max(col, cornerColumn)).contains(id % 3)
                            && (min(row, cornerRow)...max(row, cornerRow)).contains(id / 3)
                        })
                        let delta = box.extend(to: p(CGFloat(x), CGFloat(y)), in: grid)
                        let added = Set(delta.added)
                        let removed = Set(delta.removed)
                        precondition(added == expected.subtracting(previous) && added.count == delta.added.count)
                        precondition(removed == previous.subtracting(expected) && removed.count == delta.removed.count)
                        previous = expected
                        comparisons += 1
                    }
                }
            }
        }
        // A second independent oracle for every density, including partial last
        // rows. Rectangular identity still maps to the reversed PhotoKit index.
        for columns in 1...5 {
            for count in 1...17 {
                let grid = GalleryDragGrid(width: CGFloat(columns * 100), itemCount: count, columns: columns)
                for original in 0..<count {
                    let col = original % columns, row = original / columns
                    let origin = p(CGFloat(col * 100 + 50), CGFloat(row * 100 + 50))
                    precondition(grid.index(at: origin) == original)
                    var box = GallerySelectionRectangle(start: origin)
                    var previous = Set<Int>()
                    for x in [-10, 50, 150, 250, 350, 450, 510] {
                        for y in [-10, 50, 150, 250, 450, 850, 1810] {
                            let cx = max(0, min(columns - 1, x / 100))
                            let cy = max(0, min((count - 1) / columns, y / 100))
                            let expected = Set((0..<count).filter { id in
                                (min(col,cx)...max(col,cx)).contains(id % columns) &&
                                (min(row,cy)...max(row,cy)).contains(id / columns)
                            })
                            let delta = box.extend(to: p(CGFloat(x), CGFloat(y)), in: grid)
                            precondition(Set(delta.added) == expected.subtracting(previous))
                            precondition(Set(delta.removed) == previous.subtracting(expected))
                            previous = expected
                            comparisons += 1
                        }
                    }
                }
            }
        }
        let count = 2_000_000
        precondition(GalleryGridChronology.sourceIndex(displayIndex: 0, count: count) == count - 1)
        precondition(GalleryGridChronology.sourceIndex(displayIndex: count - 1, count: count) == 0)
        precondition(GalleryGridChronology.sourceIndex(displayIndex: 999_999, count: count) == 1_000_000)
        for baseline in 1...5 {
            precondition(GalleryGridChronology.columns(from: baseline, magnification: 1) == baseline)
            precondition(GalleryGridChronology.columns(from: baseline, magnification: 100) == 1)
            precondition(GalleryGridChronology.columns(from: baseline, magnification: 0.001) == 5)
            precondition(GalleryGridChronology.columns(from: baseline, magnification: .nan) == baseline)
        }
        var densityCases = 0
        for saved in 1...5 {
            var preferred = saved
            for count in [0, 1, 2, 3, 4, 5, 6, 2_000_000] {
                let shown = GalleryGridChronology.presentationColumns(preferred: preferred, selectedCount: count)
                let expected = count == 0 ? 1 : (count > 5 ? 5 : count)
                precondition(shown == expected)
                precondition(GalleryGridChronology.presentationColumns(preferred: preferred, selectedCount: nil) == saved)
                densityCases += 2
            }
            // Normal pinch remains an independent preference owner.
            preferred = GalleryGridChronology.columns(from: preferred, magnification: 1.4)
            precondition(GalleryGridChronology.presentationColumns(preferred: preferred, selectedCount: 1) == 1)
            precondition(GalleryGridChronology.presentationColumns(preferred: preferred, selectedCount: nil) == preferred)
            densityCases += 2
        }
        print("PASS \(densityCases) selected-only density, empty/few/large projection and exact saved density restoration checks")
        precondition(GalleryGridChronology.columns(from: 3, magnification: 1.4) == 2)
        precondition(GalleryGridChronology.columns(from: 3, magnification: 0.7) == 4)
        precondition(GalleryGridChronology.focusedIndex(anchor: p(0.5, 0.5), offset: 300, viewport: CGSize(width: 500,height: 400), columns: 5, count: 100) == 27)
        precondition(GalleryGridChronology.focusedIndex(anchor: p(1, 0), offset: 0, viewport: CGSize(width: 500,height: 400), columns: 5, count: 100) == 4)
        precondition(GalleryGridChronology.focusedIndex(anchor: p(0.5, 0), offset: -50, viewport: CGSize(width: 500,height: 400), columns: 5, count: 100) == nil)
        precondition(GalleryGridChronology.focusedIndex(anchor: p(0.99, 0.99), offset: 2000, viewport: CGSize(width: 500,height: 400), columns: 5, count: 100) == nil)
        precondition(GalleryGridChronology.visibleIndices(offset: 100, viewport: CGSize(width: 500,height: 100), columns: 5, count: 48) == 5...9)
        precondition(GalleryGridChronology.visibleIndices(offset: 980, viewport: CGSize(width: 500,height: 300), columns: 5, count: 48) == 45...47)
        precondition(GalleryGridChronology.visibleIndices(offset: 0, viewport: CGSize(width: 0, height: 0), columns: 5, count: 48) == nil)
        precondition(GalleryDragGrid.yieldsToScroll(translation: p(3, -5)))
        precondition(GalleryDragGrid.yieldsToScroll(translation: p(-5, 5)))
        precondition(!GalleryDragGrid.yieldsToScroll(translation: p(0, -4.9)), "Do not classify touch-down jitter")
        precondition(!GalleryDragGrid.yieldsToScroll(translation: p(6, 5)), "An initially lateral drag may develop")
        for (x, y) in [(11.0, -10.0), (-11.0, -10.0), (-9.0, 8.0)] {
            let ambivalent = p(x, y)
            precondition(GalleryDragGrid.yieldsToScroll(translation: ambivalent),
                         "An established near-diagonal never selects and must stop delaying scrolling")
            precondition(!GalleryDragGrid.startsSelection(translation: ambivalent, velocity: p(200, 0)))
        }
        precondition(!GalleryDragGrid.yieldsToScroll(translation: p(-10, -8)),
                     "Preserve the exact 1.25:1 select boundary in either direction")
        precondition(!GalleryDragGrid.yieldsToScroll(translation: p(.nan, 8)))
        for verticalTravel in [-10.0, -6.0, 6.0, 10.0] {
            for lateralDrift in [-5.0, 0.0, 5.0] {
                let travel = p(lateralDrift, verticalTravel)
                precondition(GalleryDragGrid.yieldsToScroll(translation: travel))
                precondition(!GalleryDragGrid.startsSelection(translation: travel, velocity: p(200, 0)))
            }
        }
        precondition(GalleryDragGrid.startsSelection(translation: p(10, 0), velocity: p(0, 0)))
        precondition(!GalleryDragGrid.startsSelection(translation: p(10, 11), velocity: p(20, 1)),
                     "Vertical-major travel must scroll despite a last-moment lateral velocity")
        precondition(!GalleryDragGrid.startsSelection(translation: p(-10, -10), velocity: p(0, 0)),
                     "A balanced diagonal should not capture the scroll view")
        precondition(GalleryDragGrid.startsSelection(translation: p(-12, -9), velocity: p(0, 0)),
                     "A deliberate horizontal start still selects in either direction")
        precondition(!GalleryDragGrid.startsSelection(translation: p(1, 16), velocity: p(0, 0)))
        precondition(!GalleryDragGrid.startsSelection(translation: p(0, 0), velocity: p(0, 0)))
        precondition(GalleryDragGrid.startsSelection(translation: p(0, 0), velocity: p(99, 10)))
        print("PASS \(comparisons) exhaustive rectangle steps, plus anchoring, shrink, transactional preview, interruption, cancellation and scroll intent")
    }
}
