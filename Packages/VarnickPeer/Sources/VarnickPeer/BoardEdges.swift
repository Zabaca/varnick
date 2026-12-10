import Foundation

/// The edges and corners of the session board's overlay that take a drag, and the frame a drag from one of them gives. The overlay is a borderless panel AppKit draws no edge for, and its own
/// resize zones sat partly outside the frame, so the cursor and the drag did not agree; Varnick owns one band instead (`SearchOverlayWindow`). Coordinates are AppKit's, y up: a point is
/// in the window's own (0, 0 at its bottom left), a frame and a pointer in the screen's.
public enum BoardEdges {
    public struct Edge: OptionSet, Equatable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let left = Edge(rawValue: 1)
        public static let right = Edge(rawValue: 2)
        public static let bottom = Edge(rawValue: 4)
        public static let top = Edge(rawValue: 8)
    }

    /// How deep a band along an edge is, inside the frame.
    public static let edgeWidth = 6.0
    /// How large the square at each corner is.
    public static let cornerSize = 14.0

    /// What a pointer at `point` (in the window, y up) of a window `width` by `height` grabs: one edge in the band along it, two (a corner) in the square at a corner, nothing
    /// anywhere else, and nothing outside the window.
    public static func hit(at point: (x: Double, y: Double), width: Double, height: Double,
                           edge: Double = edgeWidth, corner: Double = cornerSize) -> Edge? {
        guard point.x >= 0, point.y >= 0, point.x < width, point.y < height else { return nil }
        func side(_ along: Double, _ length: Double, _ reach: Double, low: Edge, high: Edge) -> Edge {
            along < reach ? low : along >= length - reach ? high : []
        }
        let inCorner = side(point.x, width, corner, low: .left, high: .right).union(side(point.y, height, corner, low: .bottom, high: .top))
        if inCorner.contains(.left) || inCorner.contains(.right), inCorner.contains(.bottom) || inCorner.contains(.top) { return inCorner }
        let band = side(point.x, width, edge, low: .left, high: .right).union(side(point.y, height, edge, low: .bottom, high: .top))
        return band.isEmpty ? nil : band
    }

    /// The frame a drag gives: `start` as it was when the button went down, the pointer `delta` from where it went down. The edges dragged move and the opposite ones stay, so a window cut by
    /// its least or its most is held by the edge that did not move. Each side is kept between `least` and `most` (a `most` below `least` is `least`).
    public static func frame(dragging edges: Edge, from start: WindowRect, by delta: (dx: Double, dy: Double),
                             least: (width: Double, height: Double), most: (width: Double, height: Double)) -> WindowRect {
        func clamp(_ size: Double, _ lo: Double, _ hi: Double) -> Double { min(max(size, lo), max(hi, lo)) }
        var frame = start
        if edges.contains(.right) {
            frame.width = clamp(start.width + delta.dx, least.width, most.width)
        } else if edges.contains(.left) {
            frame.width = clamp(start.width - delta.dx, least.width, most.width)
            frame.x = start.maxX - frame.width
        }
        if edges.contains(.top) {
            frame.height = clamp(start.height + delta.dy, least.height, most.height)
        } else if edges.contains(.bottom) {
            frame.height = clamp(start.height - delta.dy, least.height, most.height)
            frame.y = start.maxY - frame.height
        }
        return frame
    }
}
