import Foundation

/// How far a page pane is zoomed (ADR 0048's amendment of 2026-12-15): the levels ⌘+ and ⌘− step through, what a saved level is read as, and the script that sets it. zebkit has no zoom
/// call, so the page is zoomed by CSS `zoom` on its root element. Pure, so `make check-zoom` can run it with no Varnick and no engine.
public enum PageZoom {
    /// Chrome's levels, in percent.
    public static let steps = [25, 33, 50, 67, 75, 80, 90, 100, 110, 125, 150, 175, 200, 250, 300, 400, 500]
    public static let standard = 100

    /// The level one step up from `percent`, which may be between levels: the next one above it, and the top one at the top.
    public static func bigger(than percent: Int) -> Int {
        steps.first { $0 > percent } ?? steps[steps.count - 1]
    }

    /// The level one step down from `percent`: the next one below it, and the bottom one at the bottom.
    public static func smaller(than percent: Int) -> Int {
        steps.last { $0 < percent } ?? steps[0]
    }

    /// What a saved level is read as: the nearest level, ties going up. A record is a file the user can edit, so any number is read, none is trusted.
    public static func level(from saved: Int?) -> Int {
        guard let given = saved else { return standard }
        // Clamped first: the differences below would overflow, and trap, for a number near Int.min.
        let saved = min(max(given, steps[0]), steps[steps.count - 1])
        return steps.min { abs($0 - saved) < abs($1 - saved) || (abs($0 - saved) == abs($1 - saved) && $0 > $1) } ?? standard
    }

    /// What is saved for a level: nothing at 100, so a pane that was never zoomed (or is back to 100) has no field in its record.
    public static func saved(_ percent: Int) -> Int? {
        percent == standard ? nil : percent
    }

    /// The script that puts a page at `percent`. At 100 it removes the property instead of setting `zoom: 1`, so the page's own style is what it was. It does nothing while there is no
    /// root element yet (a commit can come before the document has one); the load's finish asks again. Whole numbers only: 33 is 0.33, not a third.
    public static func script(percent: Int) -> String {
        let at = level(from: percent)
        let change = at == standard
            ? "e.style.removeProperty('zoom')"
            : "e.style.zoom='\(at / 100).\(at % 100 < 10 ? "0" : "")\(at % 100)'"
        return "(function(){var e=document.documentElement;if(e){\(change)}})()"
    }

    /// What the address bar says of a level: nothing at 100.
    public static func label(_ percent: Int) -> String? {
        percent == standard ? nil : "\(percent)%"
    }
}
