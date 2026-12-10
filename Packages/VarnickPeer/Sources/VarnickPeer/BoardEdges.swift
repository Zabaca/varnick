import Foundation

/// The edges and corners of the session board's overlay that take a drag, and the frame a drag gives (why the band is Varnick's own: ADR 0055, amendment of 2026-12-10, second). AppKit's
/// coordinates, y up: a point is in the window's own (0, 0 at its bottom left), a frame and a pointer in the screen's.
public enum BoardEdges {
    public struct Edge: OptionSet, Equatable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let left = Edge(rawValue: 1)
        public static let right = Edge(rawValue: 2)
        public static let bottom = Edge(rawValue: 4)
        public static let top = Edge(rawValue: 8)

        /// Whether the edge moves the width, or the height.
        public var movesWidth: Bool { !isDisjoint(with: [.left, .right]) }
        public var movesHeight: Bool { !isDisjoint(with: [.bottom, .top]) }
    }

    /// How deep a band along an edge is, inside the frame, and how large the square at each corner is.
    public static let edgeWidth = 6.0
    public static let cornerSize = 14.0

    /// Whether `point` (in the window) is in a window `width` by `height` with corners rounded by `radius`: the shape that takes the pointer, the transparent corners being no window's.
    public static func isInside(_ point: (x: Double, y: Double), width: Double, height: Double, radius: Double) -> Bool {
        guard point.x >= 0, point.y >= 0, point.x < width, point.y < height else { return false }
        let centre = (x: min(max(point.x, radius), width - radius), y: min(max(point.y, radius), height - radius))
        return (point.x - centre.x) * (point.x - centre.x) + (point.y - centre.y) * (point.y - centre.y) <= radius * radius
    }

    /// What a pointer at `point` (in the window) of a window `width` by `height` with corners rounded by `radius` grabs: one edge in the band along it, two in the square at a corner, nothing
    /// elsewhere, and nothing outside the window or its rounded corners (no window is there to take the press).
    public static func hit(at point: (x: Double, y: Double), width: Double, height: Double, radius: Double) -> Edge? {
        guard isInside(point, width: width, height: height, radius: radius) else { return nil }
        func side(_ along: Double, _ length: Double, _ reach: Double, low: Edge, high: Edge) -> Edge {
            along < reach ? low : along >= length - reach ? high : []
        }
        func near(_ reach: Double) -> Edge {
            side(point.x, width, reach, low: .left, high: .right).union(side(point.y, height, reach, low: .bottom, high: .top))
        }
        let corner = near(cornerSize)
        if corner.movesWidth, corner.movesHeight { return corner }
        let band = near(edgeWidth)
        return band.isEmpty ? nil : band
    }

    /// The frame a drag gives: `start` as it was when the button went down, the pointer `delta` from there. The edges dragged move and the opposite ones stay. Each side is kept between `least`
    /// and the display's `visible` area (a `least` past it wins; nil is no display), and a dragged edge stops at the display's edge unless it was already past it, which it keeps.
    public static func frame(dragging edges: Edge, from start: WindowRect, by delta: (dx: Double, dy: Double),
                             least: (width: Double, height: Double), within visible: WindowRect?) -> WindowRect {
        func clamp(_ size: Double, _ lo: Double, _ hi: Double) -> Double { min(max(size, lo), max(hi, lo)) }
        let infinite = Double.greatestFiniteMagnitude
        var frame = start
        if edges.contains(.right) {
            frame.width = clamp(start.width + delta.dx, least.width, min(visible?.width ?? infinite, max((visible?.maxX ?? infinite) - start.x, start.width)))
        } else if edges.contains(.left) {
            frame.width = clamp(start.width - delta.dx, least.width, min(visible?.width ?? infinite, max(start.maxX - (visible?.x ?? -infinite), start.width)))
            frame.x = start.maxX - frame.width
        }
        if edges.contains(.top) {
            frame.height = clamp(start.height + delta.dy, least.height, min(visible?.height ?? infinite, max((visible?.maxY ?? infinite) - start.y, start.height)))
        } else if edges.contains(.bottom) {
            frame.height = clamp(start.height - delta.dy, least.height, min(visible?.height ?? infinite, max(start.maxY - (visible?.y ?? -infinite), start.height)))
            frame.y = start.maxY - frame.height
        }
        return frame
    }
}
