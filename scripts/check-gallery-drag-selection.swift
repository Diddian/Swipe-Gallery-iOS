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
        precondition(grid.crossed(from: p(5, 50), to: p(299, 50)) == [0, 1, 2])
        precondition(grid.crossed(from: p(290, 50), to: p(10, 50)) == [2, 1, 0])
        precondition(grid.crossed(from: p(50, 50), to: p(50, 289)) == [0, 3, 6])
        precondition(grid.crossed(from: p(40, 40), to: p(260, 260)) == [0, 4])
        precondition(grid.crossed(from: p(35, 241), to: p(420, 241)) == [6, 7])
        precondition(grid.crossed(from: p(-100, 145), to: p(450, 145)) == [3, 4, 5])
        precondition(grid.crossed(from: p(301, 50), to: p(301, 280)).isEmpty)
        var stroke = GallerySelectionStroke()
        precondition(stroke.extend(to: p(10, 50), in: grid) == [0])
        precondition(stroke.extend(to: p(280, 50), in: grid) == [1, 2])
        precondition(stroke.extend(to: p(10, 50), in: grid).isEmpty)
        precondition(stroke.extend(to: p(10, 250), in: grid) == [3, 6])
        precondition(GalleryDragGrid.startsSelection(translation: p(10, 0), velocity: p(0, 0)))
        precondition(GalleryDragGrid.startsSelection(translation: p(-10, -9), velocity: p(0, 0)))
        precondition(!GalleryDragGrid.startsSelection(translation: p(1, 16), velocity: p(0, 0)))
        precondition(!GalleryDragGrid.startsSelection(translation: p(0, 0), velocity: p(0, 0)))
        precondition(GalleryDragGrid.startsSelection(translation: p(0, 0), velocity: p(99, 10)))
        print("PASS 22 drag-selection geometry, directional lock and no-double-toggle cases")
    }
}
