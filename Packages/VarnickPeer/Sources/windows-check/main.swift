import Foundation
import VarnickPeer

// `make check-windows`: the session board's order (`BoardOrder`: every column newest update first, ties by title) and Space filter (`BoardSpaces`), and the pure rules of tab windows and of Spaces (`Spaces`, option 06, slice (a): what a switch orders and who has the keyboard, a closed window's heir, the `:` list, names, the ⌃⌥ digits, a new Space's display, the saved fallbacks and which Spaces go when their last window does) (`TabWindowPlacement`, `TabDrop`, `SearchOverlay`, `BoardOverlay`, `WindowFocus` and `WindowTabs`, Packages/VarnickPeer; option 01 of
// `tabs-tied-to-one-window`, slice 1) over made-up displays, with no Varnick and no screen: where a window goes when its display is gone and back and where a new one opens, what a tab dropped at a point does, where the launcher's and the board's overlays go, which window and pane a focus key reaches, and which tabs a strip lists, where a new tab lands, which tab a window shows after one goes and whether a window is a new, empty one. Neither Varnick nor this package has a test target; this is how `check-first-run` works. One `error:` line a failed case, exit 1 if there was any.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-windows: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

typealias P = TabWindowPlacement

let main = P.Display(id: "MAIN", name: "Laptop panel", visible: WindowRect(x: 0, y: 25, width: 1400, height: 800), isMain: true)
let left = P.Display(id: "LEFT", name: "Example Monitor 27", visible: WindowRect(x: -1920, y: 0, width: 1920, height: 1000), isMain: false)
let right = P.Display(id: "RIGHT", name: "Example Monitor 27", visible: WindowRect(x: 1400, y: -100, width: 1920, height: 1000), isMain: false)
let all = [main, left, right]

/// Shares are fractions, so a frame comes back to within rounding.
func near(_ a: WindowRect, _ b: WindowRect) -> Bool {
    abs(a.x - b.x) < 1e-6 && abs(a.y - b.y) < 1e-6 && abs(a.width - b.width) < 1e-6 && abs(a.height - b.height) < 1e-6
}

func inside(_ frame: WindowRect?, _ display: P.Display) -> Bool {
    guard let frame else { return false }
    return frame.x >= display.visible.x && frame.maxX <= display.visible.maxX && frame.y >= display.visible.y && frame.maxY <= display.visible.maxY
}

// MARK: A window on its own display

let fill = P.Wanted.filling(left, among: all)
let onLeft = P.place(fill, among: all)
expect("a new window fills its display's visible area", onLeft?.frame == left.visible && onLeft?.displayID == "LEFT" && onLeft?.onHome == true, "\(String(describing: onLeft))")

let half = P.Wanted(displayID: "RIGHT", displayName: right.name, nameCount: 2, x: 0.5, y: 0.25, width: 0.5, height: 0.5)
let onRight = P.place(half, among: all)
expect("a share of the visible area is that share of it", onRight?.frame == WindowRect(x: 1400 + 960, y: -100 + 250, width: 960, height: 500), "\(String(describing: onRight))")

// MARK: A display that is gone

let without = [main, right]
let waiting = P.place(fill, among: without)
expect("a window whose display is gone goes to the main display", waiting?.displayID == "MAIN" && waiting?.onHome == false, "\(String(describing: waiting))")
expect("and is cut down to fit it", waiting?.frame.width == 1400 && waiting?.frame.height == 800, "\(String(describing: waiting))")
expect("and lies inside it", inside(waiting?.frame, main), "\(String(describing: waiting))")

let small = P.Wanted(displayID: "LEFT", displayName: left.name, nameCount: 2, x: 0.1, y: 0.1, width: 0.25, height: 0.25)
let first = P.place(small, among: without, stepped: 0)
let second = P.place(small, among: without, stepped: 1)
let third = P.place(small, among: without, stepped: 2)
expect("windows waiting on the main display are stepped down and right", second.map { $0.frame.x - (first?.frame.x ?? 0) } == P.step && second.map { (first?.frame.y ?? 0) - $0.frame.y } == P.step,
       "\(String(describing: first)) \(String(describing: second))")
expect("each step is the same", third.map { $0.frame.x - (second?.frame.x ?? 0) } == P.step)
let farStep = P.place(small, among: without, stepped: 200)
expect("a long run of steps stays on the display", inside(farStep?.frame, main), "\(String(describing: farStep))")

// MARK: The display comes back

let back = P.place(fill, among: all)
expect("with its display back the window goes back to it, exactly as before", back == onLeft, "\(String(describing: back))")
let movedBack = P.place(small, among: all, stepped: 3)
expect("and is no longer stepped", movedBack?.onHome == true && movedBack?.frame.x == -1920 + 0.1 * 1920, "\(String(describing: movedBack))")

// MARK: Telling displays apart

let renamed = P.Wanted(displayID: "OLD-UUID", displayName: "Laptop panel")
expect("a display whose UUID changed is found by its name when one display has it", P.home(of: renamed, among: all)?.id == "MAIN")
let twins = P.Wanted(displayID: "OLD-UUID", displayName: "Example Monitor 27")
expect("two displays with one name are not told apart by it", P.home(of: twins, among: all) == nil)
let twinOfTheGone = P.Wanted(displayID: "LEFT", displayName: "Example Monitor 27", nameCount: 2)
expect("a name that two monitors had is no home once one is gone, though one now has it", P.home(of: twinOfTheGone, among: [main, right]) == nil)
let aloneThen = P.Wanted(displayID: "OLD-UUID", displayName: "Example Monitor 27", nameCount: 1)
expect("a name that one monitor had and one has is its home", P.home(of: aloneThen, among: [main, right])?.id == "RIGHT")
expect("but a UUID tells them apart", P.home(of: P.Wanted(displayID: "RIGHT", displayName: "Example Monitor 27"), among: all)?.id == "RIGHT")
expect("no display at all places nothing", P.place(fill, among: []) == nil)
let onlyOne = P.place(fill, among: [left])
expect("with no main display flagged the first stands in", onlyOne?.displayID == "LEFT")

// MARK: A frame on screen is a wish again

let dragged = WindowRect(x: 1400 + 100, y: 50, width: 1000, height: 600)
let wish = P.wanted(for: dragged, among: all)
expect("a frame is a wish on the display it overlaps most", wish?.displayID == "RIGHT", "\(String(describing: wish))")
expect("and placing the wish gives the frame back", wish.flatMap { P.place($0, among: all) }.map { near($0.frame, dragged) } == true, "\(String(describing: wish.flatMap { P.place($0, among: all) }))")
let straddling = WindowRect(x: 1400 - 200, y: 100, width: 1000, height: 500)
expect("a window half on two displays belongs to the one with more of it", P.wanted(for: straddling, among: all)?.displayID == "RIGHT")
expect("and the other way", P.wanted(for: WindowRect(x: 1400 - 800, y: 100, width: 1000, height: 500), among: all)?.displayID == "MAIN")

// MARK: Which tabs a strip lists

let w1 = UUID(), w2 = UUID(), gone = UUID()
let tabs: [(id: Int, window: UUID?)] = [(1, nil), (2, w1), (3, w2), (4, w1), (5, gone), (6, nil)]
let known: Set<UUID> = [w1, w2]
expect("the panel's strip lists the tabs in no window, in the one order", WindowTabs.listed(tabs, in: nil, windows: known) == [1, 5, 6])
expect("a tab whose window is gone is the panel's", WindowTabs.listed(tabs, in: nil, windows: known).contains(5))
expect("a window's strip lists its own tabs", WindowTabs.listed(tabs, in: w1, windows: known) == [2, 4] && WindowTabs.listed(tabs, in: w2, windows: known) == [3])
expect("no tab is in two strips", (WindowTabs.listed(tabs, in: nil, windows: known) + WindowTabs.listed(tabs, in: w1, windows: known) + WindowTabs.listed(tabs, in: w2, windows: known)).sorted() == [1, 2, 3, 4, 5, 6])
expect("with no windows every tab is the panel's", WindowTabs.listed(tabs, in: nil, windows: []) == [1, 2, 3, 4, 5, 6])

// MARK: Where a new tab lands

expect("a tab for a window that exists lands there", WindowTabs.landing(w1, windows: known) == w1)
expect("a tab for no window lands in none", WindowTabs.landing(nil, windows: known) == nil)
expect("a tab for a window that is gone lands in none", WindowTabs.landing(gone, windows: known) == nil)

// MARK: What a window shows after a tab goes

expect("the tab that takes its place is shown", WindowTabs.shown(afterRemoving: 1, from: ["a", "b", "c"]) == "c")
expect("the last tab going leaves the one before", WindowTabs.shown(afterRemoving: 2, from: ["a", "b", "c"]) == "b")
expect("the only tab going leaves none", WindowTabs.shown(afterRemoving: 0, from: ["a"]) == nil)
expect("a tab not in the listing changes nothing", WindowTabs.shown(afterRemoving: 5, from: ["a", "b"]) == "b")

// MARK: A tab dragged out of a strip

let ownStrip = WindowRect(x: 100, y: 700, width: 800, height: 24)
let otherStrip = WindowRect(x: 1500, y: 600, width: 600, height: 24)
let strips: [(id: String, rect: WindowRect)] = [(id: "panel", rect: ownStrip), (id: "win", rect: otherStrip)]
let panelWindow = WindowRect(x: 50, y: 100, width: 900, height: 640)
let otherWindow = WindowRect(x: 1450, y: 300, width: 800, height: 400)
func drop(_ x: Double, _ y: Double, from own: String = "panel", strips list: [(id: String, rect: WindowRect)] = strips) -> TabDrop<String> {
    TabDrop.at((x: x, y: y), strips: list, own: own, ownWindow: own == "win" ? otherWindow : panelWindow)
}
expect("a drop over its own strip reorders", drop(400, 710) == .ownStrip)
expect("a pointer a little off its own strip still reorders", drop(400, 700 - 10) == .ownStrip && drop(400, 724 + 10) == .ownStrip && drop(95, 710) == .ownStrip)
expect("a pointer well off its strip but in its window still reorders (one display has nowhere else)", drop(400, 500) == .ownStrip && drop(400, 120) == .ownStrip)
expect("a pointer outside its window makes a window", drop(400, 60) == .newWindow && drop(990, 400) == .newWindow, "\(drop(400, 60))")
expect("a drop over another strip moves the tab there", drop(1700, 612) == .strip("win"))
expect("another strip has no slop: a drop beside it, outside the window, makes a window", drop(1700, 600 - 5) == .newWindow)
expect("from the other strip, the first is the target", drop(400, 710, from: "win") == .strip("panel") && drop(1700, 612, from: "win") == .ownStrip)
expect("with the one strip, any drop outside the window makes a window", drop(5000, 5000, strips: [(id: "panel", rect: ownStrip)]) == .newWindow)
expect("a drop over two strips goes to the front window's", drop(500, 710, from: "c", strips: [(id: "a", rect: ownStrip), (id: "b", rect: ownStrip), (id: "c", rect: otherStrip)]) == .strip("a"))

let dropOnRight = P.dropped(at: (x: 2400, y: 300), among: all)
let droppedFrame = dropOnRight.flatMap { P.place($0, among: all) }
expect("a window made by a drop is on the display it was dropped on", droppedFrame?.displayID == "RIGHT" && droppedFrame?.onHome == true, "\(String(describing: droppedFrame))")
expect("it has the default size", droppedFrame.map { near($0.frame, WindowRect(x: 2400 - 450, y: -100, width: 900, height: 640)) } == true, "\(String(describing: droppedFrame))")
expect("it lies inside the display", inside(droppedFrame?.frame, right), "\(String(describing: droppedFrame))")
let atEdge = P.dropped(at: (x: 1410, y: -95), among: all).flatMap { P.place($0, among: all) }
expect("a drop at a display's corner is pulled inside it", inside(atEdge?.frame, right) && atEdge?.displayID == "RIGHT", "\(String(describing: atEdge))")
let offScreen = P.dropped(at: (x: 9000, y: 9000), among: all).flatMap { P.place($0, among: all) }
expect("a drop past every display lands on the nearest", offScreen?.displayID == "RIGHT" && inside(offScreen?.frame, right), "\(String(describing: offScreen))")
let tiny = P.Display(id: "TINY", name: "Tiny", visible: WindowRect(x: 0, y: 0, width: 600, height: 400), isMain: true)
let onTiny = P.dropped(at: (x: 300, y: 200), among: [tiny]).flatMap { P.place($0, among: [tiny]) }
expect("on a small display the window is four fifths of it, and inside it", onTiny.map { near($0.frame, WindowRect(x: 60, y: 0, width: 480, height: 320)) } == true && inside(onTiny?.frame, tiny), "\(String(describing: onTiny))")
expect("with no display there is no wish", P.dropped(at: (x: 0, y: 0), among: []) == nil)

// MARK: The launcher as an overlay

let overWindow = WindowRect(x: 1500, y: 200, width: 900, height: 640)
let overlayAt = SearchOverlay.topLeft(over: overWindow, width: 760, field: 56, reserve: 484, within: right.visible)
expect("the overlay is centred across the window", abs(overlayAt.x - (1500 + (900 - 760) / 2)) < 1e-6, "\(overlayAt)")
expect("its search field is centred down the window", abs(overlayAt.top - (200 + 320 + 28)) < 1e-6, "\(overlayAt)")
let overNarrow = SearchOverlay.topLeft(over: WindowRect(x: 1500, y: 200, width: 480, height: 640), width: 760, field: 56, reserve: 484, within: right.visible)
expect("over a window narrower than it, it spills over both sides but not off the display", abs(overNarrow.x - right.visible.x) < 1e-6, "\(overNarrow)")
let overNarrowInside = SearchOverlay.topLeft(over: WindowRect(x: 2000, y: 200, width: 480, height: 640), width: 760, field: 56, reserve: 484, within: right.visible)
expect("with room beside it, it spills evenly", abs(overNarrowInside.x - (2000 - 140)) < 1e-6, "\(overNarrowInside)")
let overLow = SearchOverlay.topLeft(over: WindowRect(x: 1500, y: -100, width: 900, height: 300), width: 760, field: 56, reserve: 484, within: right.visible)
expect("over a low window its room is kept on the display: moved up", abs(overLow.top - (-100 + 484)) < 1e-6, "\(overLow)")
let overHigh = SearchOverlay.topLeft(over: WindowRect(x: 1500, y: 600, width: 900, height: 600), width: 760, field: 56, reserve: 484, within: right.visible)
expect("over a high window it stays under the display's top", abs(overHigh.top - right.visible.maxY) < 1e-6, "\(overHigh)")
let overEdge = SearchOverlay.topLeft(over: WindowRect(x: 3000, y: 200, width: 300, height: 300), width: 760, field: 56, reserve: 484, within: right.visible)
expect("over a window at the display's edge it stays on the display", abs(overEdge.x - (right.visible.maxX - 760)) < 1e-6, "\(overEdge)")
let overFar = SearchOverlay.topLeft(over: WindowRect(x: 1400, y: 0, width: 300, height: 300), width: 760, field: 56, reserve: 484, within: right.visible)
expect("or at its other edge", abs(overFar.x - right.visible.x) < 1e-6, "\(overFar)")
let overTiny = SearchOverlay.topLeft(over: WindowRect(x: 0, y: 0, width: 300, height: 200), width: 760, field: 56, reserve: 484, within: tiny.visible)
expect("on a display smaller than the launcher, the top-left corner wins", abs(overTiny.x) < 1e-6 && abs(overTiny.top - 400) < 1e-6, "\(overTiny)")

let tallList = SearchOverlay.topLeft(over: WindowRect(x: 1500, y: -100, width: 900, height: 300), width: 760, field: 56, reserve: 609, within: right.visible)
expect("room is kept for a tab list taller than a search's results", abs(tallList.top - (-100 + 609)) < 1e-6, "\(tallList)")
expect("a list that fits keeps the height it wants", SearchOverlay.height(wanted: 609, top: 509, within: right.visible) == 609)
expect("a list that would pass the display's bottom edge is cut at it", SearchOverlay.height(wanted: 800, top: 509, within: right.visible) == 609)
// MARK: The keyboard between windows

expect("the next window follows in order", WindowFocus.cycle(from: "a", by: 1, in: ["a", "b", "c"]) == "b")
expect("the last wraps to the first", WindowFocus.cycle(from: "c", by: 1, in: ["a", "b", "c"]) == "a")
expect("the previous of the first wraps to the last", WindowFocus.cycle(from: "a", by: -1, in: ["a", "b", "c"]) == "c")
expect("the previous steps back", WindowFocus.cycle(from: "c", by: -1, in: ["a", "b", "c"]) == "b")
expect("with one window there is nowhere to go", WindowFocus.cycle(from: "a", by: 1, in: ["a"]) == nil && WindowFocus.cycle(from: "a", by: 1, in: [String]()) == nil)
expect("a window not in the order goes to the first forward and the last back", WindowFocus.cycle(from: "x", by: 1, in: ["a", "b"]) == "a" && WindowFocus.cycle(from: "x", by: -1, in: ["a", "b"]) == "b")

// ⌘1 to ⌘9 on a strip.
expect("⌘1 to ⌘8 are the 1st to 8th tab", (1...8).allSatisfy { TabNumber.index(of: $0, count: 12) == $0 - 1 })
expect("⌘9 is the last tab, with twelve tabs, with nine and with one", TabNumber.index(of: 9, count: 12) == 11 && TabNumber.index(of: 9, count: 9) == 8 && TabNumber.index(of: 9, count: 1) == 0)
expect("a number past the count has no tab", TabNumber.index(of: 4, count: 3) == nil && TabNumber.index(of: 2, count: 1) == nil && TabNumber.index(of: 3, count: 3) == 2 && TabNumber.index(of: 8, count: 7) == nil)
expect("an empty strip has no tab for any number", (1...9).allSatisfy { TabNumber.index(of: $0, count: 0) == nil })
expect("a number outside 1 to 9 is no tab", TabNumber.index(of: 0, count: 5) == nil && TabNumber.index(of: 10, count: 5) == nil && TabNumber.index(of: -1, count: 5) == nil)

let fp = WindowRect(x: 100, y: 100, width: 760, height: 600)       // the panel, on the main display
let fa = WindowRect(x: 1500, y: 200, width: 900, height: 640)      // a window on the right display
let fb = WindowRect(x: -1800, y: 100, width: 900, height: 640)     // a window on the left display
let fc = WindowRect(x: 1500, y: -100, width: 400, height: 150)     // a small window under it, past the panel's right edge
let space: [(id: String, frame: WindowRect)] = [(id: "P", frame: fp), (id: "A", frame: fa), (id: "B", frame: fb), (id: "C", frame: fc)]
func focusWindow(_ from: String, _ direction: WindowFocus.Direction, among list: [(id: String, frame: WindowRect)] = space) -> String? {
    WindowFocus.window(from: from, direction, among: list)
}
expect("right of the panel is the window across the displays nearest in height", focusWindow("P", .right) == "A", "\(String(describing: focusWindow("P", .right)))")
expect("left of the panel is the window on the left display", focusWindow("P", .left) == "B")
expect("down from the panel is the window under it", focusWindow("P", .down) == "C")
expect("a window that overlaps the panel in height is not above it, even off to the side", focusWindow("P", .up) == nil, "\(String(describing: focusWindow("P", .up)))")
expect("down from a window is the one in line under it", focusWindow("A", .down) == "C")
let fd = WindowRect(x: 1000, y: -100, width: 300, height: 150)     // nearer to A's left, but under A's height
expect("left from a window prefers one in line to a nearer one off to the side", focusWindow("A", .left, among: [(id: "A", frame: fa), (id: "P", frame: fp), (id: "D", frame: fd)]) == "P")
expect("left from a window skips one that overlaps it across", focusWindow("A", .left) == "P" && focusWindow("A", .left, among: [(id: "A", frame: fa), (id: "C", frame: fc)]) == nil)
expect("with no window that way there is none", focusWindow("A", .right) == nil && focusWindow("B", .left) == nil && focusWindow("C", .down) == nil)
expect("a window not in the Space has none", focusWindow("Z", .right) == nil)
expect("a window on top of another is in no direction from it", focusWindow("P", .right, among: [(id: "P", frame: fp), (id: "Q", frame: fp)]) == nil)
expect("a window beyond is found when it is the only one that way", focusWindow("B", .right, among: [(id: "B", frame: fb), (id: "A", frame: fa)]) == "A")

// A window above the panel, a few points off to one side, is up and not left or right; one the panel lies inside is in no direction from it, nor it from the panel.
let fr = WindowRect(x: 340, y: 120, width: 760, height: 600)
let fu = WindowRect(x: 100, y: 900, width: 1400, height: 800)
let above: [(id: String, frame: WindowRect)] = [(id: "R", frame: fr), (id: "U", frame: fu)]
expect("a window above is up from the panel", focusWindow("R", .up, among: above) == "U")
expect("and not right or left of it, though its middle is off to the side", focusWindow("R", .right, among: above) == nil && focusWindow("R", .left, among: above) == nil, "\(String(describing: focusWindow("R", .right, among: above)))")
expect("the panel is down from it, and not to its sides", focusWindow("U", .down, among: above) == "R" && focusWindow("U", .left, among: above) == nil && focusWindow("U", .right, among: above) == nil)
let ft = WindowRect(x: 0, y: 0, width: 1440, height: 875)
let inside: [(id: String, frame: WindowRect)] = [(id: "R", frame: fr), (id: "T", frame: ft)]
expect("a panel inside a window is in no direction from it", WindowFocus.Direction.allCases.allSatisfy { focusWindow("R", $0, among: inside) == nil })
expect("nor is the window in any direction from the panel", WindowFocus.Direction.allCases.allSatisfy { focusWindow("T", $0, among: inside) == nil })
expect("windows that only touch edge to edge are in that direction", focusWindow("R", .right, among: [(id: "R", frame: fr), (id: "N", frame: WindowRect(x: 1100, y: 120, width: 300, height: 600))]) == "N")

// A tab window's panes in its unit square (y down): one on the left, two stacked on the right.
let paneL = WindowRect(x: 0, y: 0, width: 0.5, height: 1)
let paneRT = WindowRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
let paneRB = WindowRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
let panes: [(id: String, rect: WindowRect)] = [(id: "L", rect: paneL), (id: "RT", rect: paneRT), (id: "RB", rect: paneRB)]
func landing(_ direction: WindowFocus.Direction, _ along: Double) -> String? { WindowFocus.pane(entering: direction, near: along, in: fa, panes: panes) }
expect("moving right lands on the pane at the left edge", landing(.right, 700) == "L" && landing(.right, 100) == "L")
expect("moving left lands on the upper right pane when the pane left was high", landing(.left, 700) == "RT")
expect("moving left lands on the lower right pane when the pane left was low", landing(.left, 300) == "RB")
expect("moving left from the middle ties to the first", landing(.left, 520) == "RT")
expect("moving down lands on the pane at the top edge nearest in x", landing(.down, 1800) == "L" && landing(.down, 2100) == "RT")
expect("moving up lands on the pane at the bottom edge nearest in x", landing(.up, 2200) == "RB" && landing(.up, 1600) == "L")
expect("a window with no panes has none to land on", WindowFocus.pane(entering: .right, near: 0, in: fa, panes: [(id: String, rect: WindowRect)]()) == nil)
expect("a single pane is landed on from every side", WindowFocus.pane(entering: .down, near: 0, in: fa, panes: [(id: "only", rect: WindowRect(x: 0, y: 0, width: 1, height: 1))]) == "only")

// ⌘⇧N: a new window opens on the first display other than the one the person is on, else the only one; the move picker preselects the same.
expect("a new window opens on another display than the current one", P.displayForNewWindow(avoiding: "MAIN", among: all)?.id == "LEFT")
expect("from the first listed it is the next, from another the first", P.displayForNewWindow(avoiding: "LEFT", among: all)?.id == "MAIN" && P.displayForNewWindow(avoiding: "RIGHT", among: all)?.id == "MAIN")
expect("with one display it is that one", P.displayForNewWindow(avoiding: "MAIN", among: [main])?.id == "MAIN")
expect("with an unknown current it is the first", P.displayForNewWindow(avoiding: nil, among: all)?.id == "MAIN" && P.displayForNewWindow(avoiding: "GONE", among: all)?.id == "MAIN")
expect("with no display there is none", P.displayForNewWindow(avoiding: "MAIN", among: []) == nil)

// A window made by ⌘⇧N is pending (closed with the launcher, never saved) only while it holds no tab.
expect("a new window with no tab is pending", WindowTabs.isPendingNew(made: true, tabs: 0))
expect("a new window with a tab is an ordinary window", !WindowTabs.isPendingNew(made: true, tabs: 1))
expect("an ordinary window left empty is not pending", !WindowTabs.isPendingNew(made: false, tabs: 0))

// A window with no pane is a window like another to cross to and from: the whole window stands for the pane left, and none is landed on in it.
let emptyFrame = WindowRect(x: 100, y: 200, width: 800, height: 600)
expect("leaving a window with no pane, the middle of the window across the way is where the key leaves from",
       WindowFocus.along(.right, leaving: emptyFrame, pane: nil) == 500 && WindowFocus.along(.left, leaving: emptyFrame, pane: nil) == 500
       && WindowFocus.along(.up, leaving: emptyFrame, pane: nil) == 500 && WindowFocus.along(.down, leaving: emptyFrame, pane: nil) == 500)
expect("it is the same as a pane that fills the window", WindowFocus.along(.right, leaving: emptyFrame, pane: WindowRect(x: 0, y: 0, width: 1, height: 1)) == 500)
expect("a pane of a window is the middle of that pane", WindowFocus.along(.right, leaving: emptyFrame, pane: paneRT) == 650 && WindowFocus.along(.down, leaving: emptyFrame, pane: paneRT) == 700)
expect("entering a window with panes from a window with none lands on the pane at the facing edge nearest the middle",
       WindowFocus.pane(entering: .left, near: WindowFocus.along(.left, leaving: emptyFrame, pane: nil), in: fa, panes: panes) == "RB")
expect("a window with no panes has none to land on, and is still found as the window that way",
       WindowFocus.pane(entering: .right, near: 0, in: fb, panes: [(id: String, rect: WindowRect)]()) == nil
       && focusWindow("A", .right, among: [(id: "A", frame: fa), (id: "E", frame: WindowRect(x: 3000, y: 100, width: 500, height: 500))]) == "E")

// The board's overlay: centred on the window it was asked in, cut down to its display, and kept on it.
let boardSize = (width: 760.0, height: 600.0)
let boardOver = BoardOverlay.frame(over: WindowRect(x: 1500, y: 200, width: 900, height: 640), size: boardSize, within: right.visible)
expect("the board is centred on the window it was asked in", boardOver == WindowRect(x: 1570, y: 220, width: 760, height: 600), "\(boardOver)")
let boardNarrow = BoardOverlay.frame(over: WindowRect(x: 1400, y: 300, width: 480, height: 300), size: boardSize, within: right.visible)
expect("a window narrower than it centres it, and the display's edge holds it in", boardNarrow.x >= right.visible.x && boardNarrow.maxX <= right.visible.maxX && boardNarrow.y >= right.visible.y && boardNarrow.maxY <= right.visible.maxY, "\(boardNarrow)")
let boardSmall = BoardOverlay.frame(over: WindowRect(x: 0, y: 0, width: 600, height: 400), size: boardSize, within: tiny.visible)
expect("on a display smaller than it, it is cut down to the display", boardSmall == tiny.visible, "\(boardSmall)")
let boardCorner = BoardOverlay.frame(over: WindowRect(x: 3000, y: -100, width: 400, height: 300), size: boardSize, within: right.visible)
expect("a window at the display's corner leaves it inside the display", boardCorner.maxX == right.visible.maxX && boardCorner.y == right.visible.y, "\(boardCorner)")

// The board's remembered size: never below today's, never past the display it opens on, and what is remembered is not rewritten by either cut.
let boardBase = (width: 760.0, height: 600.0)
let boardLarge = right.visible
func sameSize(_ a: (width: Double, height: Double), _ b: (width: Double, height: Double)) -> Bool { a.width == b.width && a.height == b.height }
expect("with nothing remembered the board is today's size", sameSize(Overlays.boardSize(remembered: nil, smallest: boardBase, within: boardLarge), boardBase))
expect("a remembered size within the display is kept", sameSize(Overlays.boardSize(remembered: (1100, 800), smallest: boardBase, within: boardLarge), (1100, 800)))
expect("a remembered size below today's is raised to it on each side", sameSize(Overlays.boardSize(remembered: (500, 900), smallest: boardBase, within: boardLarge), (760, 900))
       && sameSize(Overlays.boardSize(remembered: (900, 300), smallest: boardBase, within: boardLarge), (900, 600)))
let tall = (width: boardLarge.width + 500, height: boardLarge.height + 500)
expect("a remembered size past the display is cut to its visible area", sameSize(Overlays.boardSize(remembered: tall, smallest: boardBase, within: boardLarge), (boardLarge.width, boardLarge.height)))
expect("the cut is of the size opened, not of the remembered one, which the next, larger display gets whole", tall.width > boardLarge.width
       && sameSize(Overlays.boardSize(remembered: tall, smallest: boardBase, within: WindowRect(x: 0, y: 0, width: tall.width + 1, height: tall.height + 1)), tall))
expect("a display smaller than today's size wins over it", sameSize(Overlays.boardSize(remembered: (900, 700), smallest: boardBase, within: tiny.visible), (tiny.visible.width, tiny.visible.height))
       && sameSize(Overlays.boardSize(remembered: nil, smallest: boardBase, within: tiny.visible), (tiny.visible.width, tiny.visible.height)))
expect("a remembered size that is not a size (zero, negative, not a number) is today's", sameSize(Overlays.boardSize(remembered: (0, -5), smallest: boardBase, within: boardLarge), boardBase)
       && sameSize(Overlays.boardSize(remembered: (.nan, .infinity), smallest: boardBase, within: boardLarge), boardBase))
expect("with no display only the least cuts", sameSize(Overlays.boardSize(remembered: (5000, 4000), smallest: boardBase, within: nil), (5000, 4000))
       && sameSize(Overlays.boardSize(remembered: (10, 10), smallest: boardBase, within: nil), boardBase))
let boardOpened = Overlays.boardSize(remembered: (1200, 900), smallest: boardBase, within: boardLarge)
let boardBig = BoardOverlay.frame(over: WindowRect(x: 1500, y: 200, width: 900, height: 640), size: boardOpened, within: right.visible)
expect("the frame over a window takes the remembered size, centred and kept on the display", boardBig.width == 1200 && boardBig.height == 900
       && boardBig.x >= right.visible.x && boardBig.maxX <= right.visible.maxX && boardBig.y >= right.visible.y && boardBig.maxY <= right.visible.maxY, "\(boardBig)")

// The board's edges: one band where the cursor and the drag agree. A window 800 by 600 (y up) with corners rounded by 12: 6 pt along each edge, a 14 pt square at each corner, nothing elsewhere.
func edgeHit(_ x: Double, _ y: Double) -> BoardEdges.Edge? { BoardEdges.hit(at: (x, y), width: 800, height: 600, radius: 12) }
expect("the middle of the board takes no drag", edgeHit(400, 300) == nil && edgeHit(7, 300) == nil && edgeHit(793, 300) == nil && edgeHit(400, 7) == nil && edgeHit(400, 593) == nil)
expect("a band 6 pt deep along each edge holds the pointer", edgeHit(0, 300) == .left && edgeHit(5.9, 300) == .left && edgeHit(794, 300) == .right && edgeHit(799.9, 300) == .right
       && edgeHit(400, 0) == .bottom && edgeHit(400, 5.9) == .bottom && edgeHit(400, 594) == .top && edgeHit(400, 599.9) == .top)
expect("the band stops at 6 pt, so the content just inside it is clear", edgeHit(6, 300) == nil && edgeHit(793.9, 300) == nil && edgeHit(400, 6) == nil && edgeHit(400, 593.9) == nil)
expect("a 14 pt square at each corner takes both edges", edgeHit(13.9, 13.9) == [.left, .bottom] && edgeHit(790, 3) == [.right, .bottom]
       && edgeHit(4, 595) == [.left, .top] && edgeHit(786, 586) == [.right, .top])
expect("past the square an edge is the edge alone", edgeHit(2, 14) == .left && edgeHit(14, 2) == .bottom && edgeHit(798, 585.9) == .right && edgeHit(785.9, 598) == .top && edgeHit(786, 598) == [.right, .top])
expect("the corner square is 14 pt: diagonally inside it a corner is grabbed, at 14 pt on both axes it is not", edgeHit(10, 10) == [.left, .bottom] && edgeHit(14, 14) == nil)
expect("outside the window nothing is grabbed", edgeHit(-1, 300) == nil && edgeHit(400, -0.5) == nil && edgeHit(800, 300) == nil && edgeHit(400, 600) == nil)
expect("outside the rounded corners nothing is grabbed, where no window is to take the press", edgeHit(0, 0) == nil && edgeHit(1, 1) == nil && edgeHit(799, 0) == nil
       && edgeHit(0, 599) == nil && edgeHit(799, 599) == nil && edgeHit(2, 2) == nil)
expect("the rounded corner's own edge is inside it", edgeHit(3.6, 3.6) == [.left, .bottom] && edgeHit(0, 14) == .left && edgeHit(14, 0) == .bottom && edgeHit(0, 12) == [.left, .bottom])
expect("a square corner (radius 0) is grabbed to its tip", BoardEdges.hit(at: (0, 0), width: 800, height: 600, radius: 0) == [.left, .bottom])

let dragStart = WindowRect(x: 500, y: 300, width: 900, height: 700)
let dragLeast = (width: 760.0, height: 600.0)
let dragDisplay = WindowRect(x: 0, y: 0, width: 1920, height: 1080)
func dragged(_ edges: BoardEdges.Edge, _ dx: Double, _ dy: Double, from start: WindowRect = dragStart, within: WindowRect? = dragDisplay) -> WindowRect {
    BoardEdges.frame(dragging: edges, from: start, by: (dx, dy), least: dragLeast, within: within)
}
expect("the right edge grows the width and keeps the left and the height", dragged(.right, 100, 40) == WindowRect(x: 500, y: 300, width: 1000, height: 700))
expect("the left edge keeps the right: dragged left it grows, the window's left moving with the pointer", dragged(.left, -100, 40) == WindowRect(x: 400, y: 300, width: 1000, height: 700))
expect("the top edge (y up) grows the height and keeps the bottom", dragged(.top, 40, 80) == WindowRect(x: 500, y: 300, width: 900, height: 780))
expect("the bottom edge keeps the top: dragged down it grows", dragged(.bottom, 40, -80) == WindowRect(x: 500, y: 220, width: 900, height: 780))
expect("a corner moves both its edges and keeps the opposite corner", dragged([.left, .top], -50, 30) == WindowRect(x: 450, y: 300, width: 950, height: 730)
       && dragged([.right, .bottom], 50, -30) == WindowRect(x: 500, y: 270, width: 950, height: 730))
expect("it is never smaller than the least, the opposite edge staying put",
       dragged(.left, 400, 0) == WindowRect(x: 640, y: 300, width: 760, height: 700) && dragged(.top, 0, -500) == WindowRect(x: 500, y: 300, width: 900, height: 600)
       && dragged([.right, .bottom], -900, 900) == WindowRect(x: 500, y: 400, width: 760, height: 600))
expect("a dragged edge stops at the display's edge: the right at its right, the top under the menu bar, the left and the bottom at theirs",
       dragged(.right, 5000, 0) == WindowRect(x: 500, y: 300, width: 1420, height: 700) && dragged(.top, 0, 5000) == WindowRect(x: 500, y: 300, width: 900, height: 780)
       && dragged(.left, -5000, 0) == WindowRect(x: 0, y: 300, width: 1400, height: 700) && dragged(.bottom, 0, -5000) == WindowRect(x: 500, y: 0, width: 900, height: 1000))
expect("it is never larger than the display, whatever the edge", dragged(.right, 5000, 0, from: WindowRect(x: 0, y: 0, width: 900, height: 700)).width == 1920
       && dragged(.top, 0, 5000, from: WindowRect(x: 500, y: 0, width: 900, height: 700)).height == 1080)
expect("an edge already past the display is held where it was, not pulled in, and goes no further out",
       dragged(.right, 100, 0, from: WindowRect(x: 1500, y: 300, width: 900, height: 700)) == WindowRect(x: 1500, y: 300, width: 900, height: 700)
       && dragged(.right, -100, 0, from: WindowRect(x: 1500, y: 300, width: 900, height: 700)) == WindowRect(x: 1500, y: 300, width: 800, height: 700)
       && dragged(.left, -100, 0, from: WindowRect(x: -200, y: 300, width: 900, height: 700)) == WindowRect(x: -200, y: 300, width: 900, height: 700))
expect("with no display only the least cuts", dragged(.right, 5000, 0, within: nil).width == 5900 && dragged(.left, -5000, 0, within: nil).x == -4500
       && dragged(.left, 5000, 0, within: nil).width == 760)
expect("a display smaller than the least gives the least", BoardEdges.frame(dragging: .right, from: dragStart, by: (500, 0), least: dragLeast, within: WindowRect(x: 0, y: 0, width: 500, height: 400)).width == 760)
expect("a drag that has not moved gives the frame it started with", dragged([.left, .bottom], 0, 0) == dragStart)

// The pointer shield: while an overlay is up, a window beneath it hears no move, enter or cursor update at a point the overlay covers (ADR 0055, amendment of 2026-12-10, third).
// The overlay is 800 by 600 at (100, 200) on a display 1440 by 900 at the origin, corners rounded by 12.
let shieldFrame = WindowRect(x: 100, y: 200, width: 800, height: 600)
let shieldDisplay = WindowRect(x: 0, y: 0, width: 1440, height: 900)
func shielded(_ event: PointerShield.Event, _ x: Double, _ y: Double, place: PointerShield.Place = .beneath, overlay: WindowRect? = shieldFrame, display: WindowRect? = shieldDisplay) -> Bool {
    PointerShield.drops(event, place: place, overlay: overlay, display: display, radius: 12, pointer: (x, y))
}
expect("a move, an enter and a cursor update for a window beneath are dropped where the overlay covers the pointer",
       shielded(.moved, 500, 500) && shielded(.entered, 500, 500) && shielded(.cursorUpdate, 500, 500))
expect("they are not dropped outside the overlay's frame, so the window beneath behaves as it did",
       !shielded(.moved, 99, 500) && !shielded(.moved, 900, 500) && !shielded(.moved, 500, 199) && !shielded(.moved, 500, 800) && !shielded(.cursorUpdate, 50, 50))
expect("the frame's own edge is covered on its low sides and not past its high ones, as a window's is", shielded(.moved, 100, 500) && shielded(.moved, 500, 200) && !shielded(.moved, 900, 500) && !shielded(.moved, 500, 800))
expect("the transparent corners are no window's: a move there is the window beneath's", !shielded(.moved, 100, 200) && !shielded(.moved, 101, 201) && shielded(.moved, 112, 212) && shielded(.moved, 899, 700))
expect("an exit that ends a hover is never dropped, or a hover could be left on where the overlay holds the pointer past the window's edge",
       !shielded(.exited(endsHover: true), 500, 500) && !shielded(.exited(endsHover: true), 100, 500) && !shielded(.exited(endsHover: true), 50, 50))
expect("an exit that only ends a cursor update is dropped under the overlay, where it would set a cursor, and not outside it",
       shielded(.exited(endsHover: false), 500, 500) && !shielded(.exited(endsHover: false), 50, 50) && !shielded(.exited(endsHover: false), 101, 201))
expect("a click, a drag, a scroll or a key is never the shield's", !shielded(.other, 500, 500) && !shielded(.other, 100, 500))
expect("the overlay's own events are never dropped, nor those of a window at its level or above it",
       !shielded(.moved, 500, 500, place: .overlay) && !shielded(.cursorUpdate, 500, 500, place: .overlay) && !shielded(.moved, 500, 500, place: .levelOrAbove) && !shielded(.entered, 500, 500, place: .levelOrAbove))
expect("with no overlay shown nothing is dropped", !shielded(.moved, 500, 500, overlay: nil) && !shielded(.entered, 500, 500, overlay: nil) && !shielded(.cursorUpdate, 500, 500, overlay: nil))
expect("the frame is in screen coordinates: an overlay on a display left of the origin shields there",
       shielded(.moved, -1000, 0, overlay: WindowRect(x: -1500, y: -300, width: 800, height: 600), display: WindowRect(x: -1920, y: -200, width: 1920, height: 1080))
       && !shielded(.moved, 100, 0, overlay: WindowRect(x: -1500, y: -300, width: 800, height: 600), display: WindowRect(x: -1920, y: -200, width: 1920, height: 1080)))
expect("an overlay dragged partly onto another display shields only the part on its own display",
       shielded(.moved, 1400, 500, overlay: WindowRect(x: 1200, y: 200, width: 800, height: 600)) && !shielded(.moved, 1600, 500, overlay: WindowRect(x: 1200, y: 200, width: 800, height: 600))
       && shielded(.moved, 1600, 500, overlay: WindowRect(x: 1200, y: 200, width: 800, height: 600), display: nil))

// MARK: Spaces (option 06, slice (a))

func sid(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))! }
let writing = Space(id: sid(1), name: "Writing")
let ops = Space(id: sid(2), name: "Ops")
let opsReview = Space(id: sid(3), name: "Ops review")
let research = Space(id: sid(4), name: "Research")
let spaces = [writing, ops, opsReview, research]
typealias Place = Spaces.Place<String>
// Windows in creation order, each with its Space.
let spaceWindows: [(id: String, space: UUID)] = [("w1", sid(1)), ("w2", sid(2)), ("w3", sid(1)), ("w4", sid(2)), ("w5", sid(2))]

let toOps = Spaces.switching(to: sid(2), windows: spaceWindows, lastKeyed: Place.window("w4"))
expect("a switch orders out every window of the other Spaces and in the windows of the new one, in creation order", toOps.out == ["w1", "w3"] && toOps.in == ["w2", "w4", "w5"], "\(toOps)")
expect("the keyboard goes to the window last keyed there", toOps.keyboard == .window("w4"), "\(toOps)")
let noLast = Spaces.switching(to: sid(2), windows: spaceWindows, lastKeyed: nil)
expect("with none last keyed it goes to the Space's first window", noLast.keyboard == .window("w2"), "\(noLast)")
let staleLast = Spaces.switching(to: sid(2), windows: spaceWindows, lastKeyed: Place.window("w1"))
expect("a last-keyed window of another Space, or one that is gone, is not taken", staleLast.keyboard == .window("w2") && Spaces.switching(to: sid(2), windows: spaceWindows, lastKeyed: Place.window("gone")).keyboard == .window("w2"))
let panelLast = Spaces.switching(to: sid(2), windows: spaceWindows, lastKeyed: Place.panel)
expect("the panel, last keyed there, has the keyboard back", panelLast.keyboard == .panel, "\(panelLast)")
let emptySpace = Spaces.switching(to: sid(3), windows: spaceWindows, lastKeyed: nil)
expect("a Space with no window has everything ordered out and the keyboard in the panel", emptySpace.out == ["w1", "w2", "w3", "w4", "w5"] && emptySpace.in.isEmpty && emptySpace.keyboard == .panel, "\(emptySpace)")
let noPanel = Spaces.switching(to: sid(3), windows: spaceWindows, lastKeyed: Place.panel, panelExists: false)
expect("with no panel (slice (d)) an empty Space leaves no one the keyboard, and a last-keyed panel is not taken", noPanel.keyboard == nil && Spaces.switching(to: sid(2), windows: spaceWindows, lastKeyed: Place.panel, panelExists: false).keyboard == .window("w2"))

// A closed window's heir.
let order = ["w2", "w4", "w5"]
expect("a closed window's tabs go to the window before it", Spaces.heir(closing: "w4", order: order, holdsTabs: true) == .window("w2") && Spaces.heir(closing: "w5", order: order, holdsTabs: true) == .window("w4"))
expect("the first window's go to the next", Spaces.heir(closing: "w2", order: order, holdsTabs: true) == .window("w4"))
expect("the last window of a Space sends its tabs to the panel through slice (c), and an empty one does too", Spaces.heir(closing: "w1", order: ["w1"], holdsTabs: true) == .panel && Spaces.heir(closing: "w1", order: ["w1"], holdsTabs: false) == .panel)
expect("with no panel (slice (d)) closing the last window that holds tabs is refused", Spaces.heir(closing: "w1", order: ["w1"], holdsTabs: true, panelExists: false) == .refused)
expect("and an empty last window may close, to a blank stage", Spaces.heir(closing: "w1", order: ["w1"], holdsTabs: false, panelExists: false) == .stage)
expect("a window not in the order is still given a heir", Spaces.heir(closing: "x", order: order, holdsTabs: true) == .window("w2"))

// The `:` list.
func names(_ typed: String, _ among: [Space] = spaces) -> [String] {
    Spaces.rows(for: typed, among: among).map { row in
        switch row {
        case .space(let id): among.first { $0.id == id }?.name ?? "?"
        case .new(let name): "New " + name
        }
    }
}
expect("nothing typed lists every Space in order and no New row", names("") == ["Writing", "Ops", "Ops review", "Research"] && names("  ") == names(""))
expect("the exact name, ignoring case, comes first, then names that start with it, then names that contain it", names("ops") == ["Ops", "Ops review"], "\(names("ops"))")
expect("a name that contains the text, and does not start with it, comes after the starts-with names", names("re") == ["Research", "Ops review", "New re"], "\(names("re"))")
expect("an exact match, in any case, leaves no New row", !names("OPS").contains { $0.hasPrefix("New") } && !names("research").contains { $0.hasPrefix("New") })
expect("a name that is only the start of another has the New row, since no name equals it", names("res").last == "New res" && names("wri") == ["Writing", "New wri"], "\(names("res"))")
expect("text that matches nothing is only the New row", names("travel") == ["New travel"])
expect("the New row's name is cut to 20 characters", names("a very long name for a space") == ["New a very long name for"], "\(names("a very long name for a space"))")
let cutTwin = [Space(id: sid(9), name: "abcdefghijklmnopqrst")]
expect("a long text that cuts to an existing name gets no New row", names("abcdefghijklmnopqrstuvwxyz", cutTwin).isEmpty, "\(names("abcdefghijklmnopqrstuvwxyz", cutTwin))")
expect("text is trimmed, and the cut does not end on a space", names("  Travel  ") == ["New Travel"] && Spaces.normalized("abcdefghijklmnopqrs tuvwxyz") == "abcdefghijklmnopqrs", "\(Spaces.normalized("abcdefghijklmnopqrs tuvwxyz"))")
expect("⇥ completes to a colon and the name", Spaces.completion(of: ops) == ":Ops")
expect("⇥ completes no name the list would not take", Spaces.completion(of: Space(id: sid(8), name: "#ops")) == nil && Spaces.completion(of: Space(id: sid(8), name: "(home)")) == nil && Spaces.completion(of: Space(id: sid(8), name: "🙂 fun")) == nil)

// Names.
expect("no two names are equal ignoring case", Spaces.isTaken("WRITING", among: spaces) && !Spaces.isTaken("Writing", among: spaces, except: sid(1)) && !Spaces.isTaken("Travel", among: spaces))
expect("a new Space from the menu is Space n, with the lowest n not taken", Spaces.nextName(among: [writing]) == "Space 1" && Spaces.nextName(among: [Space(id: sid(5), name: "Space 1"), Space(id: sid(6), name: "space 3")]) == "Space 2"
       && Spaces.nextName(among: [Space(id: sid(5), name: "Space 1"), Space(id: sid(6), name: "Space 2")]) == "Space 3")

// The ⌃⌥ digits.
expect("a digit past the last Space reaches none, and one in range reaches that Space in creation order", Spaces.space(forDigit: 5, among: spaces) == nil && Spaces.space(forDigit: 1, among: spaces) == sid(1)
       && Spaces.space(forDigit: 4, among: spaces) == sid(4) && Spaces.space(forDigit: 0, among: spaces) == nil && Spaces.space(forDigit: 10, among: spaces) == nil)
// Reordering the Spaces from the board's list.
func order(_ list: [Space]) -> [UUID] { list.map(\.id) }
let movedDown = Spaces.moving(sid(1), onto: sid(3), among: spaces)
expect("a Space dragged down takes the target's place and the ones between shift up", order(movedDown) == [sid(2), sid(3), sid(1), sid(4)], "\(order(movedDown))")
let movedUp = Spaces.moving(sid(4), onto: sid(2), among: spaces)
expect("a Space dragged up takes the target's place and the ones between shift down", order(movedUp) == [sid(1), sid(4), sid(2), sid(3)], "\(order(movedUp))")
expect("moving to the first and the last place", order(Spaces.moving(sid(3), onto: sid(1), among: spaces)) == [sid(3), sid(1), sid(2), sid(4)] && order(Spaces.moving(sid(1), onto: sid(4), among: spaces)) == [sid(2), sid(3), sid(4), sid(1)])
expect("a Space dropped on itself changes nothing", Spaces.moving(sid(2), onto: sid(2), among: spaces) == spaces)
expect("an unknown Space, or an unknown target, changes nothing", Spaces.moving(sid(99), onto: sid(2), among: spaces) == spaces && Spaces.moving(sid(2), onto: sid(99), among: spaces) == spaces && Spaces.moving(sid(1), onto: sid(2), among: []).isEmpty)
expect("with two Spaces a move swaps them, and onto the other again swaps back", order(Spaces.moving(sid(1), onto: sid(2), among: [writing, ops])) == [sid(2), sid(1)] && Spaces.moving(sid(2), onto: sid(1), among: Spaces.moving(sid(1), onto: sid(2), among: [writing, ops])) == [writing, ops])
expect("a move keeps every Space with its name", Set(movedDown.map(\.name)) == Set(spaces.map(\.name)) && movedDown.count == spaces.count)
expect("the digits follow the new order", Spaces.space(forDigit: 1, among: movedDown) == sid(2) && Spaces.space(forDigit: 3, among: movedDown) == sid(1) && Spaces.space(forDigit: 4, among: movedDown) == sid(4) && Spaces.space(forDigit: 5, among: movedDown) == nil)
expect("⌘] and ⌘[ follow the new order too", Spaces.neighbour(of: sid(2), by: 1, among: movedDown) == sid(3) && Spaces.neighbour(of: sid(2), by: -1, among: movedDown) == sid(4))
expect("a dragged Space's payload reads back as that Space", Spaces.draggedSpace(from: Spaces.dragPayload(of: sid(3))) == sid(3))
expect("a card's bare id is not a Space, and a Space's payload is not a card's id", Spaces.draggedSpace(from: sid(3).uuidString) == nil && UUID(uuidString: Spaces.dragPayload(of: sid(3))) == nil
       && Spaces.draggedSpace(from: "space:") == nil && Spaces.draggedSpace(from: "space:nope") == nil && Spaces.draggedSpace(from: "") == nil)
expect("only the digits with a Space behind them are registered, up to nine", Spaces.registeredKeys(spaceCount: 2) == [1, 2] && Spaces.registeredKeys(spaceCount: 3) == [1, 2, 3] && Spaces.registeredKeys(spaceCount: 12) == Array(1...9))
expect("with one Space (or none) no digit is registered, so the keys stay with the apps that have them", Spaces.registeredKeys(spaceCount: 1).isEmpty && Spaces.registeredKeys(spaceCount: 0).isEmpty)

// The Space word on a tab window's strip.
expect("a window's strip says its Space as `:` and the name, once there are two or more Spaces", Spaces.stripWord(of: sid(2), among: spaces) == ":Ops" && Spaces.stripWord(of: sid(3), among: spaces) == ":Ops review"
       && Spaces.stripWord(of: sid(1), among: [writing, ops]) == ":Writing")
expect("with one Space, or for a window in no Space or an unknown one, the strip says nothing", Spaces.stripWord(of: sid(1), among: [writing]) == nil && Spaces.stripWord(of: sid(1), among: []) == nil
       && Spaces.stripWord(of: nil, among: spaces) == nil && Spaces.stripWord(of: sid(99), among: spaces) == nil)

// ⌘[ and ⌘]: the Space before or after the current one, wrapping.
expect("⌘] goes to the next Space in order and ⌘[ to the one before", Spaces.neighbour(of: sid(1), by: 1, among: spaces) == sid(2) && Spaces.neighbour(of: sid(3), by: -1, among: spaces) == sid(2)
       && Spaces.neighbour(of: sid(2), by: 1, among: spaces) == sid(3))
expect("⌘] on the last Space wraps to the first, and ⌘[ on the first to the last", Spaces.neighbour(of: spaces[spaces.count - 1].id, by: 1, among: spaces) == sid(1)
       && Spaces.neighbour(of: sid(1), by: -1, among: spaces) == spaces[spaces.count - 1].id)
expect("two Spaces: each key goes to the other", Spaces.neighbour(of: sid(1), by: 1, among: [spaces[0], spaces[1]]) == sid(2) && Spaces.neighbour(of: sid(1), by: -1, among: [spaces[0], spaces[1]]) == sid(2))
expect("one Space, or none: the keys go nowhere and are not taken", Spaces.neighbour(of: sid(1), by: 1, among: [spaces[0]]) == nil && Spaces.neighbour(of: sid(1), by: -1, among: [spaces[0]]) == nil
       && Spaces.neighbour(of: sid(1), by: 1, among: []) == nil)
expect("a current Space not in the list goes to the first forward and the last back", Spaces.neighbour(of: sid(99), by: 1, among: spaces) == sid(1) && Spaces.neighbour(of: sid(99), by: -1, among: spaces) == spaces[spaces.count - 1].id)

// What is the `:` list and what is a prompt.
for typed in [":", ":w", ":Writing", ":Ops review", ":Space 1", ":a very long name for", ":é", ":日本語", ":2"] {
    expect("\(typed) is the Spaces list", Spaces.isQuery(typed))
}
for typed in ["", "w", "Writing:", " :Writing", ": foo", ": ", ":)", ":-)", "::before", ":root {\n  color: red;\n}", ":one\ntwo", ":a very long name for a space", ":.hidden", ":,", ":+1:", ":🙂", ":\tx"] {
    expect("\(typed.debugDescription) is a prompt", !Spaces.isQuery(typed))
}
expect("the limit is on the text after the colon, in characters", Spaces.isQuery(":" + String(repeating: "x", count: 20)) && !Spaces.isQuery(":" + String(repeating: "x", count: 21)))

// The saved list is read lossily.
let goodSpace = #"{"id":"00000000-0000-0000-0000-000000000001","name":"Writing"}"#
let mixed = try JSONDecoder().decode(SpaceList.self, from: Data("[\(goodSpace),{\"id\":\"nope\",\"name\":\"X\"},{\"name\":\"no id\"},7,\(goodSpace.replacingOccurrences(of: "01", with: "02").replacingOccurrences(of: "Writing", with: "Ops"))]".utf8))
expect("a Space that doesn't decode is skipped and the rest are kept", mixed.spaces.map(\.name) == ["Writing", "Ops"], "\(mixed)")
let notAList = try JSONDecoder().decode(SpaceList.self, from: Data(#"{"id":"x"}"#.utf8))
expect("a saved value that is not a list is no Spaces", notAList.spaces.isEmpty)
struct Holder: Codable { var spaces: SpaceList?; var other: Int? }
let held = try JSONDecoder().decode(Holder.self, from: Data(#"{"spaces":[{"id":"bad"}],"other":3}"#.utf8))
expect("a bad Space never fails the state it is in", held.other == 3 && held.spaces?.spaces.isEmpty == true)
let round = try JSONDecoder().decode(SpaceList.self, from: JSONEncoder().encode(SpaceList(spaces)))
expect("the list is written as a plain list and reads back", round.spaces == spaces)

// A new Space's display.
expect("a new Space's window fills the display of the window the launcher was asked from", Spaces.displayForNewSpace(askedFrom: "LEFT", key: "RIGHT", among: all)?.id == "LEFT")
expect("else the key window's display", Spaces.displayForNewSpace(askedFrom: nil, key: "RIGHT", among: all)?.id == "RIGHT" && Spaces.displayForNewSpace(askedFrom: "GONE", key: "RIGHT", among: all)?.id == "RIGHT")
expect("else the main display", Spaces.displayForNewSpace(askedFrom: nil, key: nil, among: all)?.id == "MAIN" && Spaces.displayForNewSpace(askedFrom: "GONE", key: "GONE", among: all)?.id == "MAIN")
expect("with no main display listed, the first; with none, none", Spaces.displayForNewSpace(askedFrom: nil, key: nil, among: [left, right])?.id == "LEFT" && Spaces.displayForNewSpace(askedFrom: nil, key: nil, among: []) == nil)

// Decoding the saved Spaces.
let saved: [(id: String, space: UUID?)] = [("a", sid(2)), ("b", nil), ("c", sid(99))]
let plain = Spaces.resolve(spaces: spaces, current: sid(2), windows: saved)
expect("a window keeps its Space, and one with none or an unknown one takes the current Space", plain.windowSpace == ["a": sid(2), "b": sid(2), "c": sid(2)] && plain.current == sid(2) && plain.spaces == spaces, "\(plain)")
let unknownCurrent = Spaces.resolve(spaces: spaces, current: sid(99), windows: saved)
expect("an unknown current Space is the first, and the windows with none follow it", unknownCurrent.current == sid(1) && unknownCurrent.windowSpace["b"] == sid(1) && unknownCurrent.windowSpace["a"] == sid(2) && unknownCurrent.windowSpace["c"] == sid(1), "\(unknownCurrent)")
expect("no current Space saved is the first", Spaces.resolve(spaces: spaces, current: nil, windows: [(id: String, space: UUID?)]()).current == sid(1))
let older = Spaces.resolve(spaces: nil, current: nil, windows: saved, newID: { sid(50) })
expect("with no Spaces saved there is one, Space 1, current, holding every window", older.spaces == [Space(id: sid(50), name: "Space 1")] && older.current == sid(50) && older.windowSpace == ["a": sid(50), "b": sid(50), "c": sid(50)], "\(older)")
expect("an empty saved list is the same as none, and a repeated id is kept once", Spaces.resolve(spaces: [], current: nil, windows: saved, newID: { sid(50) }).spaces.count == 1 && Spaces.resolve(spaces: [writing, writing, ops], current: nil, windows: saved).spaces == [writing, ops])

// Editing a Space from the `:` list (slice (b)).
expect("a rename saves a trimmed name cut to the limit", Spaces.rename(sid(1), to: "  Drafts  ", among: spaces) == .ok("Drafts") && Spaces.rename(sid(1), to: String(repeating: "x", count: 30), among: spaces) == .ok(String(repeating: "x", count: 20)))
expect("a rename to nothing is refused", { if case .refused = Spaces.rename(sid(1), to: "   ", among: spaces) { return true } else { return false } }())
expect("a rename to another Space's name is refused whatever the case", { if case .refused = Spaces.rename(sid(1), to: "ops", among: spaces) { return true } else { return false } }())
for name in ["#ops", "(home)", "🙂 fun", "-draft", "a\nb"] {
    expect("a rename to \(name.debugDescription) is refused: the list could not complete it", { if case .refused = Spaces.rename(sid(1), to: name, among: spaces) { return true } else { return false } }())
}
expect("a rename to a name with digits, accents or inner punctuation is taken", Spaces.rename(sid(1), to: "2027 plans", among: spaces) == .ok("2027 plans") && Spaces.rename(sid(1), to: "Café-9", among: spaces) == .ok("Café-9"))
expect("a rename may change only the case of the Space's own name, or keep it", Spaces.rename(sid(2), to: "OPS", among: spaces) == .ok("OPS") && Spaces.rename(sid(2), to: "Ops", among: spaces) == .ok("Ops"))
expect("two names that are equal only after the cut are refused", { if case .refused = Spaces.rename(sid(1), to: "Ops review and then some more", among: [writing, Space(id: sid(9), name: "Ops review and then")]) { return true } else { return false } }())

expect("an empty Space may be deleted, with nowhere to go when it is not the current one", Spaces.deletion(of: sid(3), among: spaces, current: sid(1)) == .allowed(switchTo: nil))
expect("deleting the current Space goes to the one before it", Spaces.deletion(of: sid(3), among: spaces, current: sid(3)) == .allowed(switchTo: sid(2)))
expect("deleting the first Space, when current, goes to the one after it", Spaces.deletion(of: sid(1), among: spaces, current: sid(1)) == .allowed(switchTo: sid(2)))
expect("the last Space stays", Spaces.deletion(of: sid(1), among: [writing], current: sid(1)) == .refused("The last Space stays"))
expect("a Space that is not there is refused", Spaces.deletion(of: sid(9), among: spaces, current: sid(1)) == .refused("There is no such Space"))
expect("deleting down to one Space unregisters the digit keys, and to two keeps two", Spaces.registeredKeys(spaceCount: spaces.count - 3).isEmpty && Spaces.registeredKeys(spaceCount: spaces.count - 2) == [1, 2])

// A Space with no window goes by itself (2026-12-09).
let lastWindowLeft = Spaces.pruning(spaces, current: sid(1), occupied: [sid(1), sid(2), sid(4)], considering: [sid(3)])
expect("a Space whose last window left goes, and the current Space stays", lastWindowLeft.removed == [sid(3)] && lastWindowLeft.spaces == [writing, ops, research] && lastWindowLeft.current == sid(1), "\(lastWindowLeft)")
expect("the current Space going falls to the one before it, as a delete does", Spaces.pruning(spaces, current: sid(3), occupied: [sid(1), sid(2), sid(4)], considering: [sid(3)]).current == sid(2))
expect("the first Space going, when current, falls to the one after it", Spaces.pruning(spaces, current: sid(1), occupied: [sid(2), sid(3), sid(4)], considering: [sid(1)]).current == sid(2))
expect("the same single removal as `deletion` says", Spaces.deletion(of: sid(3), among: spaces, current: sid(3)) == .allowed(switchTo: Spaces.pruning(spaces, current: sid(3), occupied: [sid(1), sid(2), sid(4)], considering: [sid(3)]).current))
expect("the only Space is never removed, with a window or none", Spaces.pruning([writing], current: sid(1), occupied: [], considering: [sid(1)]) == Spaces.Pruned(spaces: [writing], removed: [], current: sid(1)))
expect("a Space that still has a window stays, even when asked about", Spaces.pruning(spaces, current: sid(1), occupied: [sid(1), sid(2), sid(3), sid(4)], considering: [sid(2)]).removed.isEmpty)
expect("a Space nothing is asked about stays even with no window: one made a moment ago, its blank window not made yet", Spaces.pruning(spaces, current: sid(1), occupied: [sid(1), sid(2)], considering: [sid(3)]) == Spaces.Pruned(spaces: [writing, ops, research], removed: [sid(3)], current: sid(1)))
// A switch leaves a Space: the one left goes when it has no window, and the one entered, with no window yet (a new Space's), is never looked at.
let leftEmpty = Spaces.pruning([writing, ops], current: sid(2), occupied: [], considering: [sid(1)])
expect("an empty Space left by a switch goes, and the Space entered stays though it has no window yet", leftEmpty == Spaces.Pruned(spaces: [ops], removed: [sid(1)], current: sid(2)), "\(leftEmpty)")
expect("a Space left by a switch that still has a window stays", Spaces.pruning([writing, ops], current: sid(2), occupied: [sid(1)], considering: [sid(1)]).removed.isEmpty)
expect("the only Space has no switch to leave it, and with no window stays", Spaces.pruning([writing], current: sid(1), occupied: [], considering: [sid(1)]).removed.isEmpty)
let manyEmpty = Spaces.pruning(spaces, current: sid(3), occupied: [sid(4)])
expect("several empty Spaces go at once, the current one last, and it falls to the Space that stays", manyEmpty.removed == [sid(1), sid(2), sid(3)] && manyEmpty.spaces == [research] && manyEmpty.current == sid(4), "\(manyEmpty)")
let pairGone = Spaces.pruning(spaces, current: sid(3), occupied: [sid(1), sid(4)], considering: [sid(2), sid(3)])
expect("the current falls past a Space that goes with it, to the nearest before it that stays", pairGone.removed == [sid(2), sid(3)] && pairGone.current == sid(1) && pairGone.spaces == [writing, research], "\(pairGone)")
let allEmpty = Spaces.pruning(spaces, current: sid(2), occupied: [])
expect("with every Space empty the current one is the one that stays", allEmpty.spaces == [ops] && allEmpty.current == sid(2) && allEmpty.removed == [sid(1), sid(3), sid(4)], "\(allEmpty)")
expect("pruning to one Space unregisters the digit keys, and to three keeps three", Spaces.registeredKeys(spaceCount: lastWindowLeft.spaces.count) == [1, 2, 3] && Spaces.registeredKeys(spaceCount: manyEmpty.spaces.count).isEmpty)
let launched = Spaces.prunedAtLaunch(Spaces.resolve(spaces: spaces, current: sid(4), windows: [(id: "a", space: sid(2)), (id: "b", space: sid(4))]))
expect("at launch Spaces with no window are pruned and the windows keep theirs", launched.spaces == [ops, research] && launched.current == sid(4) && launched.windowSpace == ["a": sid(2), "b": sid(4)], "\(launched)")
let launchedEmptyCurrent = Spaces.prunedAtLaunch(Spaces.resolve(spaces: spaces, current: sid(3), windows: [(id: "a", space: sid(2)), (id: "b", space: sid(4))]))
expect("at launch an empty current Space falls to the first that stays, as an unknown one does", launchedEmptyCurrent.spaces == [ops, research] && launchedEmptyCurrent.current == sid(2), "\(launchedEmptyCurrent)")
let launchedNoWindows = Spaces.prunedAtLaunch(Spaces.resolve(spaces: spaces, current: sid(3), windows: [(id: String, space: UUID?)]()))
expect("at launch with no window anywhere the current Space is the one kept", launchedNoWindows.spaces == [opsReview] && launchedNoWindows.current == sid(3), "\(launchedNoWindows)")
let launchedAfterOlder = Spaces.prunedAtLaunch(Spaces.resolve(spaces: nil, current: nil, windows: saved, newID: { sid(50) }))
expect("at launch an older file's one Space, with every window in it, is untouched", launchedAfterOlder.spaces == [Space(id: sid(50), name: "Space 1")] && launchedAfterOlder.current == sid(50))
expect("a window of no known Space counts for the current one before pruning", Spaces.prunedAtLaunch(Spaces.resolve(spaces: spaces, current: sid(2), windows: [(id: "a", space: nil), (id: "b", space: sid(99))])).spaces == [ops])

expect("a window can be moved into another Space", Spaces.moveRefusal(windowSpace: sid(1), pendingNew: false, to: sid(2)) == nil)
expect("a window already in the Space is refused", Spaces.moveRefusal(windowSpace: sid(2), pendingNew: false, to: sid(2)) != nil)
expect("a window ⌘⇧N just made with no tab is refused", Spaces.moveRefusal(windowSpace: sid(1), pendingNew: true, to: sid(2)) != nil)
expect("the panel is in no Space and is refused", Spaces.moveRefusal(windowSpace: nil, pendingNew: false, to: sid(2)) != nil)

// Overlays over a window: Settings, Resources and the cards (slice (c)).
for content in Overlays.Content.allCases {
    expect("\(content) may open and close when no card is asked", Overlays.mayOpen(content, whileCardUp: false) && Overlays.mayClose(content, whileCardUp: false))
    expect("\(content) opens only if it is a card while a card is asked", Overlays.mayOpen(content, whileCardUp: true) == (content == .card))
    expect("\(content) closes unless it is the card that is asked", Overlays.mayClose(content, whileCardUp: true) == (content != .card))
}
for content in Overlays.Content.allCases where content != .card {
    expect("a Quit card asked over \(content) survives that overlay losing the keyboard: only the card's own resigning cancels", !Overlays.resignCancels(content, quitAsked: true))
}
expect("the Quit card's overlay losing the keyboard cancels it, and the Restart card's or none asked does not", Overlays.resignCancels(.card, quitAsked: true) && !Overlays.resignCancels(.card, quitAsked: false))
expect("a card overlay with no card asked is empty and closes; with one asked, or over another content, it is not", Overlays.isEmptyCard(.card, restartAsked: false, quitAsked: false) && !Overlays.isEmptyCard(.card, restartAsked: true, quitAsked: false) && !Overlays.isEmptyCard(.card, restartAsked: false, quitAsked: true) && !Overlays.isEmptyCard(.settings, restartAsked: false, quitAsked: false))
expect("a card answered no with the keyboard's window still in the Space puts it back there", Overlays.keyboardAfterNo(cameFrom: Spaces.Place.window("a"), inCurrentSpace: true) == .window("a"))
expect("a card answered no, the window since switched away from, puts it in the panel", Overlays.keyboardAfterNo(cameFrom: Spaces.Place.window("a"), inCurrentSpace: false) == .panel)
expect("a card answered no with the keyboard in the panel, or nowhere, puts it in the panel", Overlays.keyboardAfterNo(cameFrom: Spaces.Place<String>.panel, inCurrentSpace: true) == .panel && Overlays.keyboardAfterNo(cameFrom: nil as Spaces.Place<String>?, inCurrentSpace: false) == .panel)

// The panel retired (slice (d)): where tabs land, which tabs an older file leaves in no window, and what the show brings up.
expect("a tab aimed at a window that exists lands there, even in a hidden Space", Stage.landing(wanted: "h", all: ["a", "h"], key: "a", inSpace: ["a"]) == .window("h"))
expect("a tab nobody aimed lands in the current Space's key window", Stage.landing(wanted: nil, all: ["a", "b", "h"], key: "b", inSpace: ["a", "b"]) == .window("b"))
expect("a tab aimed at a window that is gone lands as one nobody aimed", Stage.landing(wanted: "gone", all: ["a", "b"], key: "b", inSpace: ["a", "b"]) == .window("b"))
expect("with no key window in the Space it lands in the Space's first window", Stage.landing(wanted: nil, all: ["a", "b", "h"], key: "h", inSpace: ["a", "b"]) == .window("a") && Stage.landing(wanted: nil, all: ["a", "b"], key: nil, inSpace: ["b", "a"]) == .window("b"))
expect("a window ⌘⇧N made and left empty takes only a tab aimed at it", Stage.landing(wanted: "n", all: ["a", "n"], key: "n", inSpace: ["a", "n"], pending: ["n"]) == .window("n")
    && Stage.landing(wanted: nil, all: ["a", "n"], key: "n", inSpace: ["a", "n"], pending: ["n"]) == .window("a")
    && Stage.landing(wanted: nil, all: ["n", "a"], key: nil, inSpace: ["n", "a"], pending: ["n"]) == .window("a")
    && Stage.landing(wanted: nil, all: ["n"], key: "n", inSpace: ["n"], pending: ["n"]) == .newWindow)
expect("with no window in the Space a window is made, though other Spaces have some", Stage.landing(wanted: nil, all: ["h"], key: nil, inSpace: [String]()) == .newWindow && Stage.landing(wanted: nil as String?, all: [String](), key: nil, inSpace: [String]()) == .newWindow)

let windowA = sid(70), windowB = sid(71)
let olderFile: [(id: String, window: UUID?)] = [("t1", nil), ("t2", windowA), ("t3", sid(99)), ("t4", windowB)]
expect("an older file's tabs in no window, and those naming a window that is not saved, are the strays: none is dropped or doubled", Stage.strays(tabs: olderFile, windows: [windowA, windowB]) == ["t1", "t3"])
expect("a file whose tabs are all in saved windows has no strays, and one with no windows at all has every tab", Stage.strays(tabs: olderFile.filter { $0.window == windowA }, windows: [windowA, windowB]).isEmpty && Stage.strays(tabs: olderFile, windows: []) == ["t1", "t2", "t3", "t4"])
expect("the show brings up the windows, or the launcher over the main display when the Space has none", Stage.showBrings(windowsInSpace: 2) == .windows && Stage.showBrings(windowsInSpace: 1) == .windows && Stage.showBrings(windowsInSpace: 0) == .launcher)
expect("closing the launcher over the stage hides Varnick, and over a window does not", Stage.hidesWhenClosed(windowsInSpace: 0) && !Stage.hidesWhenClosed(windowsInSpace: 1))
expect("the last window of a Space is closed when empty and refused with the reason when it holds tabs", Stage.closeRefusal(order: [windowA], closing: windowA, holdsTabs: false) == nil && Stage.closeRefusal(order: [windowA], closing: windowA, holdsTabs: true) != nil)
expect("a window that is not the Space's last closes whatever it holds", Stage.closeRefusal(order: [windowA, windowB], closing: windowA, holdsTabs: true) == nil)
expect("with no panel, the last window closed empty leaves a blank stage and holding tabs is refused", Spaces.heir(closing: windowA, order: [windowA], holdsTabs: false, panelExists: false) == .stage && Spaces.heir(closing: windowA, order: [windowA], holdsTabs: true, panelExists: false) == .refused)
expect("a switch to a Space with no window gives the keyboard to nobody once the panel is gone", Spaces.switching(to: sid(1), windows: [(id: "h", space: sid(2))], lastKeyed: nil, panelExists: false).keyboard == nil)

// The session board's quick view (ADR 0055's amendments of 2026-12-10, fourth and sixth).
typealias Q = BoardQuickView
let quickA = sid(201), quickB = sid(202)
let firstTap = Q.tap(quickA, in: Q.State())
expect("a first tap selects the card at once and leaves the view as it was, waiting for a second tap", firstTap.tap == .waitForSecondTap
       && firstTap.state == Q.State(selection: quickA, open: false, pending: quickA, tapped: quickA))
let closedOnA = Q.State(selection: quickA, open: false)
expect("one click settles to the view open on that card, whether another card was selected, the same one, or none", Q.settle(quickA, in: Q.tap(quickA, in: closedOnA).state) == Q.State(selection: quickA, open: true, tapped: quickA)
       && Q.settle(quickB, in: Q.tap(quickB, in: closedOnA).state) == Q.State(selection: quickB, open: true, tapped: quickB) && Q.settle(quickA, in: firstTap.state) == Q.State(selection: quickA, open: true, tapped: quickA))
expect("a second tap in time is a double tap: the view is as it was, and nothing is left waiting", Q.tap(quickA, in: firstTap.state).tap == .doubleTap && Q.tap(quickA, in: firstTap.state).state == Q.State(selection: quickA, open: false)
       && Q.settle(quickA, in: Q.tap(quickA, in: firstTap.state).state) == Q.State(selection: quickA, open: false))
let settledA = Q.settle(quickA, in: firstTap.state)
expect("once the interval is over a tap is a first tap again", Q.forget(settledA) == Q.State(selection: quickA, open: true) && Q.tap(quickA, in: Q.forget(closedOnA)).tap == .waitForSecondTap)
// The cards are under the dim while the view is open, so a slow double click's second click lands on the dim.
let tapPoint = (x: 400.0, y: 300.0)
expect("two points within 5 pt are a double click in place, farther apart are not", Q.near(tapPoint, (x: 400, y: 300)) && Q.near(tapPoint, (x: 403, y: 304)) && Q.near(tapPoint, (x: 405, y: 300))
       && !Q.near(tapPoint, (x: 406, y: 300)) && !Q.near(tapPoint, (x: 404, y: 304)) && !Q.near(tapPoint, (x: 100, y: 300)))
expect("a click on the dim at the place of a tap on the selected card, inside its interval, is the second click: it opens the session", Q.dimClicked(settledA, nearTap: true).click == .openSession && Q.dimClicked(settledA, nearTap: true).state == Q.State(selection: quickA))
expect("a click on the dim elsewhere, inside the interval, only closes the view", Q.dimClicked(settledA, nearTap: false) == (Q.State(selection: quickA), .closeView))
expect("a click on the dim at the same place after the interval (or with the interval equal to the wait, over as the view settles) closes the view", Q.dimClicked(Q.forget(settledA), nearTap: true) == (Q.State(selection: quickA), .closeView))
expect("with the interval longer than the wait the tap is kept once the view has settled", Q.settle(quickA, in: firstTap.state).tapped == quickA && Q.forget(Q.settle(quickA, in: firstTap.state)).tapped == nil)
expect("a click on the dim in place after a tap on another card, or with nothing tapped or selected, only closes the view", Q.dimClicked(Q.State(selection: quickB, open: true, tapped: quickA), nearTap: true).click == .closeView
       && Q.dimClicked(Q.State(selection: quickA, open: true), nearTap: true).click == .closeView && Q.dimClicked(Q.State(selection: nil, open: true), nearTap: true).click == .closeView)
expect("the selection moving before the wait ends drops the click: the timer finds nothing to do", Q.settle(quickA, in: Q.selecting(quickB, in: firstTap.state)) == Q.State(selection: quickB, open: false))
expect("space before the wait ends shows the view at once and the timer then does nothing", Q.space(firstTap.state) == Q.State(selection: quickA, open: true) && Q.settle(quickA, in: Q.space(firstTap.state)) == Q.State(selection: quickA, open: true))
expect("a tap on another card replaces the click waiting, so the first card's timer does nothing", Q.settle(quickA, in: Q.tap(quickB, in: firstTap.state).state) == Q.tap(quickB, in: firstTap.state).state
       && Q.tap(quickB, in: firstTap.state).tap == .waitForSecondTap)
expect("the wait for a second tap is cut to half a second", Q.settleDelay == 0.5)
expect("space opens the view on the selected card and closes it again", Q.space(Q.State(selection: quickA, open: false)) == Q.State(selection: quickA, open: true) && Q.space(Q.State(selection: quickA, open: true)) == Q.State(selection: quickA, open: false))
expect("space with no card selected opens nothing", Q.space(Q.State()) == Q.State() && !Q.space(Q.State()).shows)
expect("closing keeps the selection and drops a click waiting", Q.closed(Q.State(selection: quickA, open: true, pending: quickA, tapped: quickA)) == Q.State(selection: quickA))
expect("a question asked on a card closes the view that would cover it, keeping the selection", Q.asked(Q.State(selection: quickA, open: true)) == Q.State(selection: quickA) && !Q.asked(Q.State(selection: quickA, open: true)).shows)
expect("a move of the selection keeps the view open and follows it", Q.selecting(quickB, in: Q.State(selection: quickA, open: true)) == Q.State(selection: quickB, open: true))
expect("a move of the selection does not open a closed view", Q.selecting(quickB, in: Q.State(selection: quickA, open: false)) == Q.State(selection: quickB, open: false))
expect("no card selected (an empty Space, the board closing) closes the view, so a later selection does not bring it back", Q.selecting(nil, in: Q.State(selection: quickA, open: true)) == Q.State() && !Q.selecting(quickA, in: Q.selecting(nil, in: Q.State(selection: quickA, open: true))).open)
expect("the view shows only while open with a card selected", Q.State(selection: quickA, open: true).shows && !Q.State(selection: quickA, open: false).shows && !Q.State(selection: nil, open: true).shows)
expect("esc answers a question first, then closes the view, then the board", Q.escape(questionAsked: true, viewOpen: true) == .cancelQuestion && Q.escape(questionAsked: false, viewOpen: true) == .closeView
       && Q.escape(questionAsked: false, viewOpen: false) == .closeBoard && Q.escape(questionAsked: true, viewOpen: false) == .cancelQuestion)
// The popup's frame, in the board below its 57-point header: the board opens at 760 x 600 (`LauncherModel.panelWidth`, `boardHeight`), so 760 x 543 there, and 1220 x 650 makes 1220 x 593.
let popupSmall = Q.frame(boardWidth: 760, areaHeight: 543), popupLarge = Q.frame(boardWidth: 1220, areaHeight: 593)
expect("on a wide board the popup is inset 12% from each side, centred", abs(popupLarge.left - 146.4) < 1e-9 && abs(popupLarge.width - 927.2) < 1e-9 && abs(popupLarge.left * 2 + popupLarge.width - 1220) < 1e-9)
expect("on the smallest board it is 600 wide, so the screen keeps an 80-column width, and is centred with smaller insets", popupSmall.width == 600 && popupSmall.left == 80 && popupSmall.left < 0.12 * 760 && popupSmall.left * 2 + popupSmall.width == 760)
expect("it begins 12 below the header and ends 24 above the bottom", popupSmall.top == 12 && popupSmall.height == 507 && popupLarge.top == 12 && popupLarge.height == 557)
expect("it stays clear of the resize band at the sides and bottom, at every size", [(760.0, 543.0), (800.0, 560.0), (1000.0, 700.0), (1220.0, 593.0), (2400.0, 1300.0)].allSatisfy { size in
    let f = Q.frame(boardWidth: size.0, areaHeight: size.1)
    return f.left >= BoardEdges.cornerSize && size.0 - (f.left + f.width) >= BoardEdges.cornerSize && size.1 - (f.top + f.height) >= BoardEdges.cornerSize })
expect("the insets are 12% from the width where that leaves 600, and 600 wide below it", Q.frame(boardWidth: 780, areaHeight: 500).width == 600 && Q.frame(boardWidth: 1000, areaHeight: 500).width == 760)
expect("a board too narrow for 600 keeps the clearance at each side, and one too short for it has no height", Q.frame(boardWidth: 500, areaHeight: 500).width == 452 && Q.frame(boardWidth: 500, areaHeight: 500).left == 24
       && Q.frame(boardWidth: 760, areaHeight: 30).height == 0 && Q.frame(boardWidth: 20, areaHeight: 500).width == 0)
expect("a click on the dimmed board closes the view, keeps the selection and drops a click waiting, so nothing under it is selected or opened",
       Q.dimClicked(Q.State(selection: quickA, open: true), nearTap: false) == (Q.State(selection: quickA), .closeView) && !Q.dimClicked(Q.State(selection: quickA, open: true), nearTap: false).state.shows
       && Q.dimClicked(Q.State(selection: quickA, open: true, pending: quickA), nearTap: false) == (Q.State(selection: quickA), .closeView))
// The screen's scroll: a new height is the screen changing; the same height says where the user is.
expect("a new screen height follows the bottom while the user is there, and scrolls to the end", Q.follow(following: true, height: 400, lastHeight: 300, maxY: 400, viewport: 300) == (true, true))
expect("the first measure follows and scrolls to the end", Q.follow(following: true, height: 400, lastHeight: nil, maxY: 400, viewport: 300) == (true, true))
expect("a new screen height does not move a user who has scrolled up, and does not make them follow", Q.follow(following: false, height: 400, lastHeight: 300, maxY: 400, viewport: 300) == (false, false))
expect("the same height with the bottom above the view's: the user has scrolled up, and nothing scrolls", Q.follow(following: true, height: 400, lastHeight: 400, maxY: 520, viewport: 300) == (false, false))
expect("the same height with the bottom in view: the user is back at the bottom and follows again", Q.follow(following: false, height: 400, lastHeight: 400, maxY: 301, viewport: 300) == (true, false))
// A restored pane with no terminal attached yet (ADR 0055's amendment of 2026-12-10, fifth): its screen is read from zmx while its session is live.
expect("a restored pane whose zmx session is live on this Mac has its screen read from zmx", Q.unopened(onPeer: false, zmxHasSession: true) == .reads)
expect("a restored pane whose zmx session is gone resumes when its tab is opened, and keeps that line", Q.unopened(onPeer: false, zmxHasSession: false) == .resumes && Q.resumesLine == "This session resumes when its tab is opened.")
expect("a pane on another machine's session is never read from this Mac's zmx, whatever zmx lists, and keeps the line it had",
       Q.unopened(onPeer: true, zmxHasSession: true) == .opensFirst && Q.unopened(onPeer: true, zmxHasSession: false) == .opensFirst
       && Q.opensFirstLine == "This session is running. Its screen shows once its tab has been opened.")
expect("nothing read yet draws the muted Reading… line, and a first failure the unreadable one", Q.drawn(Q.Read()) == .reading && Q.drawn(Q.Read().after(nil, at: Date())) == .unreadable && Q.readingLine == "Reading…")
let readAt = Date(timeIntervalSince1970: 1_000)
let readOnce = Q.Read().after("claude\n> hi", at: readAt)
expect("a good read draws the screen with the time it was read, and clears the failures", Q.drawn(readOnce) == .screen("claude\n> hi", stale: false) && readOnce.readAt == readAt && readOnce.failures == 0)
let failedAfter = readOnce.after(nil, at: readAt.addingTimeInterval(5))
expect("a failed read keeps the last text for the card, draws it as stale and keeps the time of the good read", Q.drawn(failedAfter) == .screen("claude\n> hi", stale: true) && failedAfter.readAt == readAt && failedAfter.failures == 1)
expect("the next good read after failures draws a current screen again", Q.drawn(failedAfter.after("claude\n> ok", at: readAt.addingTimeInterval(10))) == .screen("claude\n> ok", stale: false))
expect("a blank screen is a read, not a failure", Q.drawn(Q.Read().after("", at: readAt)) == .screen("", stale: false))
expect("failures with no text ever read count up and stay unreadable", Q.drawn(Q.Read().after(nil, at: readAt).after(nil, at: readAt)) == .unreadable && Q.Read().after(nil, at: readAt).after(nil, at: readAt).failures == 2)
expect("a read that works is made again every 2.5 s", Q.nextDelay(failures: 0) == 2.5 && Q.refreshDelay == 2.5)
expect("failures back off 5, 10, 20, then 30 s and stay there, so zmx is never asked in a tight loop", [1, 2, 3, 4, 5, 50].map(Q.nextDelay) == [5, 10, 20, 30, 30, 30])
expect("a read is given 3 s, shorter than the first retry", Q.readTimeout == 3 && Q.readTimeout < Q.nextDelay(failures: 1))
expect("the grid is the one zmx holds for the session, whatever the pane's own terminal is", Q.grid(zmx: PeerGrid(cols: 132, rows: 40), pane: (80, 24)) == PeerGrid(cols: 132, rows: 40))
expect("without zmx's grid the pane's own is widened to 200 by 50, since a narrower grid breaks the rows again and too few rows cut the top", Q.grid(zmx: nil, pane: (80, 24)) == PeerGrid(cols: 200, rows: 50)
       && Q.grid(zmx: nil, pane: (0, 0)) == PeerGrid(cols: 200, rows: 50))
expect("without zmx's grid a pane's own terminal that is already larger is kept", Q.grid(zmx: nil, pane: (240, 70)) == PeerGrid(cols: 240, rows: 70))

// The session board's Space filter (ADR 0058's amendment of 2026-12-09).
typealias BF = BoardSpaces.Filter
let boardSpaces = [writing, ops, research]
// Cards, by the Space of the window their tab is in: two in Writing, one in Ops, none in Research, three in no window.
let cardSpaces: [UUID?] = [sid(1), sid(1), sid(2), nil, nil, nil]
let cardPlaces = cardSpaces.map { BoardSpaces.Place(space: $0) }
func wid(_ n: Int) -> UUID { sid(100 + n) }
// Windows, in the order they were made: two in Writing (one display name twice), one in Ops, none in Research; wid(9) is in a Space the list does not have, wid(8) in none known.
let boardWindows = [BoardSpaces.Window(id: wid(1), space: sid(1), display: "Studio Display"), BoardSpaces.Window(id: wid(2), space: sid(2), display: "MacBook Pro"),
                    BoardSpaces.Window(id: wid(3), space: sid(1), display: "Studio Display"), BoardSpaces.Window(id: wid(9), space: sid(99), display: "Old display")]
expect("the board opens on the current Space, whichever it is", BoardSpaces.opening(current: sid(2), among: boardSpaces) == .space(sid(2)) && BoardSpaces.opening(current: sid(1), among: boardSpaces) == .space(sid(1)))
expect("with one Space the board opens on All and shows no list", BoardSpaces.opening(current: sid(1), among: [writing]) == .all && !BoardSpaces.listShows(spaceCount: 1) && !BoardSpaces.listShows(spaceCount: 0) && BoardSpaces.listShows(spaceCount: 2))
expect("a current Space that is not in the list opens on All", BoardSpaces.opening(current: sid(99), among: boardSpaces) == .all)
expect("All shows every card", cardPlaces.allSatisfy { BoardSpaces.shows(.all, cardAt: $0) })
expect("a Space shows only its cards", BoardSpaces.count(.space(sid(1)), cardsAt: cardPlaces) == 2 && BoardSpaces.count(.space(sid(2)), cardsAt: cardPlaces) == 1 && BoardSpaces.count(.space(sid(4)), cardsAt: cardPlaces) == 0)
expect("No Space shows the cards whose tab is in no window", BoardSpaces.count(.noSpace, cardsAt: cardPlaces) == 3 && !BoardSpaces.shows(.noSpace, cardAt: BoardSpaces.Place(space: sid(1))))
expect("every card is in exactly one row besides All", BoardSpaces.rows(among: boardSpaces).dropFirst().map { BoardSpaces.count($0, cardsAt: cardPlaces) }.reduce(0, +) == cardPlaces.count
       && BoardSpaces.count(.all, cardsAt: cardPlaces) == cardPlaces.count)
expect("the list is All, the Spaces in order, then No Space, whether or not a row has cards", BoardSpaces.rows(among: boardSpaces) == [.all, .space(sid(1)), .space(sid(2)), .space(sid(4)), .noSpace])
expect("a card's Space is its window's, and none for no window", BoardSpaces.cardPlace(window: wid(2), among: boardWindows, spaces: boardSpaces) == BoardSpaces.Place(space: sid(2), window: wid(2)) && BoardSpaces.cardPlace(window: nil, among: boardWindows, spaces: boardSpaces) == .none)
expect("a window in a Space that is not listed leaves its card in No Space", BoardSpaces.cardPlace(window: wid(9), among: boardWindows, spaces: boardSpaces) == .none && BoardSpaces.cardPlace(window: wid(8), among: boardWindows, spaces: boardSpaces) == .none)
expect("⌘] goes down the list and ⌘[ up it", BoardSpaces.step(from: .all, by: 1, among: boardSpaces) == .space(sid(1)) && BoardSpaces.step(from: .space(sid(2)), by: 1, among: boardSpaces) == .space(sid(4))
       && BoardSpaces.step(from: .space(sid(4)), by: 1, among: boardSpaces) == .noSpace && BoardSpaces.step(from: .space(sid(2)), by: -1, among: boardSpaces) == .space(sid(1)) && BoardSpaces.step(from: .space(sid(1)), by: -1, among: boardSpaces) == .all)
expect("the steps wrap: ⌘] on No Space goes to All, ⌘[ on All to No Space", BoardSpaces.step(from: .noSpace, by: 1, among: boardSpaces) == .all && BoardSpaces.step(from: .all, by: -1, among: boardSpaces) == .noSpace)
expect("with one Space, or none, the keys step nothing and are left to the Space switch", BoardSpaces.step(from: .all, by: 1, among: [writing]) == nil && BoardSpaces.step(from: .all, by: -1, among: []) == nil)
expect("two Spaces: the list is four rows and every step moves", BoardSpaces.step(from: .all, by: 1, among: [writing, ops]) == .space(sid(1)) && BoardSpaces.rows(among: [writing, ops]).count == 4)
expect("a chosen Space that was deleted falls back to All", BoardSpaces.resolved(.space(sid(3)), among: boardSpaces) == .all && BoardSpaces.resolved(.space(sid(2)), among: boardSpaces) == .space(sid(2)))
expect("All and No Space are never lost to a deleted Space", BoardSpaces.resolved(.all, among: boardSpaces) == .all && BoardSpaces.resolved(.noSpace, among: boardSpaces) == .noSpace)
expect("a Space deleted down to one makes the filter All, as the list goes", BoardSpaces.resolved(.space(sid(1)), among: [writing]) == .all && BoardSpaces.resolved(.noSpace, among: [writing]) == .all)
expect("a step from a filter on a deleted Space starts from All", BoardSpaces.step(from: .space(sid(3)), by: 1, among: boardSpaces) == .space(sid(1)) && BoardSpaces.step(from: .space(sid(3)), by: -1, among: boardSpaces) == .noSpace)
expect("a renamed Space is the same row: the filter is by id", BoardSpaces.resolved(.space(sid(2)), among: [writing, Space(id: sid(2), name: "Operations"), research]) == .space(sid(2)))
expect("a chip shows only under All and only on a card with a Space", BoardSpaces.showsChip(under: .all, cardSpace: sid(1)) && !BoardSpaces.showsChip(under: .all, cardSpace: nil)
       && !BoardSpaces.showsChip(under: .space(sid(1)), cardSpace: sid(1)) && !BoardSpaces.showsChip(under: .noSpace, cardSpace: nil))

// Windows under their Space in the list, and the drop of a card on a Space or a window (2026-12-13).
let windowCards = [BoardSpaces.Place(space: sid(1), window: wid(1)), BoardSpaces.Place(space: sid(1), window: wid(1)), BoardSpaces.Place(space: sid(1), window: wid(3)),
                   BoardSpaces.Place(space: sid(2), window: wid(2)), .none]
expect("the list draws each Space's windows under it, in the order they were made, and none under a Space with none", BoardSpaces.drawnRows(among: boardSpaces, windows: boardWindows)
       == [.all, .space(sid(1)), .window(wid(1)), .window(wid(3)), .space(sid(2)), .window(wid(2)), .space(sid(4)), .noSpace])
expect("a window in a Space the list does not have is not drawn", !BoardSpaces.drawnRows(among: boardSpaces, windows: boardWindows).contains(.window(wid(9))))
expect("with no windows the list is the Spaces' rows", BoardSpaces.drawnRows(among: boardSpaces, windows: []) == BoardSpaces.rows(among: boardSpaces))
expect("a window row counts the cards of its window, a Space row those of all its windows", BoardSpaces.count(.window(wid(1)), cardsAt: windowCards) == 2 && BoardSpaces.count(.window(wid(3)), cardsAt: windowCards) == 1
       && BoardSpaces.count(.space(sid(1)), cardsAt: windowCards) == 3 && BoardSpaces.count(.window(wid(5)), cardsAt: windowCards) == 0)
expect("a window shows only its own cards", windowCards.filter { BoardSpaces.shows(.window(wid(1)), cardAt: $0) }.count == 2 && !BoardSpaces.shows(.window(wid(1)), cardAt: .none))
expect("a window is named as the move picker names it, a second on the same display numbered", BoardSpaces.windowTitles(in: sid(1), among: boardWindows).map(\.title) == ["Window on Studio Display", "Window on Studio Display 2"]
       && BoardSpaces.windowTitles(in: sid(2), among: boardWindows).map(\.title) == ["Window on MacBook Pro"] && BoardSpaces.windowTitles(in: sid(4), among: boardWindows).isEmpty)
expect("a window with no display known is just Window", BoardSpaces.windowTitles(in: sid(1), among: [BoardSpaces.Window(id: wid(7), space: sid(1), display: nil)]).map(\.title) == ["Window"])
expect("a window filter stands while its window does", BoardSpaces.resolved(.window(wid(2)), among: boardSpaces, windows: boardWindows) == .window(wid(2)))
expect("a window that closed falls back to All, as does one of a Space that is gone or when one Space is left", BoardSpaces.resolved(.window(wid(5)), among: boardSpaces, windows: boardWindows) == .all
       && BoardSpaces.resolved(.window(wid(9)), among: boardSpaces, windows: boardWindows) == .all && BoardSpaces.resolved(.window(wid(1)), among: [writing], windows: boardWindows) == .all
       && BoardSpaces.resolved(.window(wid(1)), among: boardSpaces) == .all)
expect("⌘] and ⌘[ step from a window's Space and never stop on a window", BoardSpaces.step(from: .window(wid(1)), by: 1, among: boardSpaces, windows: boardWindows) == .space(sid(2))
       && BoardSpaces.step(from: .window(wid(2)), by: -1, among: boardSpaces, windows: boardWindows) == .space(sid(1)))
expect("a step from a window that is gone starts from All", BoardSpaces.step(from: .window(wid(5)), by: 1, among: boardSpaces, windows: boardWindows) == .space(sid(1)))

typealias BD = BoardSpaces.Drop
func dropped(on row: BF, in tabWindow: UUID?, keyed: UUID? = nil, windows: [BoardSpaces.Window] = boardWindows) -> BD {
    BoardSpaces.drop(on: row, dropped: .tab(inWindow: tabWindow), windows: windows, keyed: keyed, among: boardSpaces)
}
expect("a card dropped on a window moves its tab into that window", dropped(on: .window(wid(2)), in: wid(1)) == .move(window: wid(2)) && dropped(on: .window(wid(3)), in: wid(1)) == .move(window: wid(3)))
expect("a card dropped on the window its tab is in stays where it is", dropped(on: .window(wid(1)), in: wid(1)) == .nothing)
expect("a card dropped on a window that closed is refused", dropped(on: .window(wid(5)), in: wid(1)) == .refuse("That window is gone"))
expect("a card dropped on a Space goes to its first window", dropped(on: .space(sid(2)), in: wid(1)) == .move(window: wid(2)) && dropped(on: .space(sid(1)), in: wid(2)) == .move(window: wid(1)))
expect("a card dropped on a Space goes to the window that last had the keyboard there", dropped(on: .space(sid(1)), in: wid(2), keyed: wid(3)) == .move(window: wid(3)))
expect("a window kept for a keyboard that is in another Space, or has closed, is not taken", dropped(on: .space(sid(1)), in: wid(2), keyed: wid(2)) == .move(window: wid(1)) && dropped(on: .space(sid(1)), in: wid(2), keyed: wid(5)) == .move(window: wid(1)))
expect("a card dropped on the Space its tab is in stays where it is, in whichever of its windows", dropped(on: .space(sid(1)), in: wid(3), keyed: wid(1)) == .nothing && dropped(on: .space(sid(2)), in: wid(2)) == .nothing)
expect("a card dropped on a Space with no window gets a new window there", dropped(on: .space(sid(4)), in: wid(1)) == .moveToNewWindow(inSpace: sid(4)))
expect("a window in a Space the list does not have is no window of one", dropped(on: .window(wid(9)), in: wid(1)) == .refuse("That window is gone"))
expect("a card dropped on a Space that is gone is refused", dropped(on: .space(sid(9)), in: wid(1)) == .refuse("That Space is gone"))
expect("a tab in no window goes where it is dropped", dropped(on: .window(wid(2)), in: nil) == .move(window: wid(2)) && dropped(on: .space(sid(1)), in: nil) == .move(window: wid(1)))
expect("a card with no tab open here, a paired Mac's, an ended or a Completed one, is refused on any Space or window with the same reason",
       [BF.space(sid(1)), .window(wid(1)), .space(sid(4))].allSatisfy { BoardSpaces.drop(on: $0, dropped: .noTab, windows: boardWindows, among: boardSpaces) == .refuse("Only a tab open on this Mac can be moved to a window") })
expect("a tab is never taken out of its Space: All and No Space take no drop", dropped(on: .noSpace, in: wid(1)) == .nothing && dropped(on: .all, in: wid(1)) == .nothing)

// MARK: The order of the board's cards

func oid(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))! }
let ordNow = Date(timeIntervalSinceReferenceDate: 800_000_000)
func ago(_ seconds: Double) -> Date { ordNow.addingTimeInterval(-seconds) }
func order(_ entries: [BoardOrder.Entry]) -> [Int] { BoardOrder.ordered(entries).map { e in (1...20).first { oid($0) == e.id }! } }
func entry(_ n: Int, _ title: String, _ updated: Date?) -> BoardOrder.Entry { BoardOrder.Entry(id: oid(n), title: title, updated: updated) }

// Stopped: the owner's screenshot had "Waiting 5h 24m" above "Waiting 11m", and "Waiting 4d" above "Waiting 1d".
expect("Stopped: 11m ago before 5h 24m ago, 1d before 4d", order([entry(1, "Waiting 5h", ago(5 * 3600 + 24 * 60)), entry(2, "Waiting 4d", ago(4 * 86400)), entry(3, "Waiting 11m", ago(11 * 60)), entry(4, "Waiting 1d", ago(86400))]) == [3, 1, 4, 2])
// Running: a session that is working and writes its transcript is newer than one that began the turn earlier and has written nothing since.
let beganEarlier = BoardOrder.updated([ago(600), nil])
let writtenSince = BoardOrder.updated([ago(900), ago(5)])
expect("a session's last update is the latest of its dates, whichever it is", writtenSince == ago(5) && beganEarlier == ago(600) && BoardOrder.updated([nil, nil]) == nil && BoardOrder.updated([]) == nil)
expect("Running: the transcript's last write counts over the turn's start", order([entry(1, "Began 10m ago", beganEarlier), entry(2, "Began 15m ago, wrote 5s ago", writtenSince)]) == [2, 1])
// Completed: marked done newest first.
expect("Completed: newest mark first", order([entry(1, "Done 3d", ago(3 * 86400)), entry(2, "Done 2h", ago(7200)), entry(3, "Done 1d", ago(86400))]) == [2, 3, 1])
// A tie goes by title, then by id, whatever order the cards come in.
let tied = [entry(5, "banana", ago(60)), entry(6, "Apple", ago(60)), entry(7, "cherry", ago(60)), entry(8, "Apple", ago(60))]
expect("a tie goes by title (case ignored), then by id", order(tied) == [6, 8, 5, 7])
expect("a tie keeps its place when the cards are read in another order", order(tied.reversed()) == order(tied) && order(tied.shuffled()) == order(tied))
expect("titles with numbers go by number: 2 before 10", order([entry(1, "Session 10", ago(5)), entry(2, "Session 2", ago(5))]) == [2, 1])
expect("a card with no date goes last, among its own by title", order([entry(1, "b", nil), entry(2, "a", nil), entry(3, "z", ago(99999))]) == [3, 2, 1])
// A card that updates moves to the top of its column and the others keep their order.
let before = [entry(1, "one", ago(30)), entry(2, "two", ago(20)), entry(3, "three", ago(10))]
var after = before
after[0].updated = ordNow
expect("a card that updates takes the top and the rest keep their order", order(before) == [3, 2, 1] && order(after) == [1, 3, 2])
// The selection is an id (`SessionBoard.selection`), so it stays on its card wherever the order puts it.
let selected = oid(1)
expect("the selected card is the same id in the new order, at its new row", BoardOrder.ordered(before).firstIndex { $0.id == selected } == 2 && BoardOrder.ordered(after).firstIndex { $0.id == selected } == 0)

// The pane grip's cursor (`GripCursor`): set on every move inside the grip, once handed back on leaving, and none held for a pane that has no grip.
let gripPane = CGRect(x: 100, y: 40, width: 400, height: 300)
let gripRect = GripCursor.rect(inPane: gripPane, width: 36, height: 15, inset: 5)
expect("the grip is at its pane's top centre, 5 below its top", gripRect == CGRect(x: 282, y: 45, width: 36, height: 15), "\(gripRect)")
expect("a point on the grip is over it, one beside it is not", gripRect.contains(CGPoint(x: 300, y: 50)) && !gripRect.contains(CGPoint(x: 330, y: 50)) && !gripRect.contains(CGPoint(x: 300, y: 44)))
expect("over the grip the hand is set, whether or not it was held (every move sets it again)",
       GripCursor.step(over: true, shown: true, holding: false) == .set && GripCursor.step(over: true, shown: true, holding: true) == .set)
expect("leaving the grip hands the cursor back once, and a move elsewhere then does nothing",
       GripCursor.step(over: false, shown: true, holding: true) == .giveBack && GripCursor.step(over: false, shown: true, holding: false) == .none)
expect("a pane with no grip (maximized) sets nothing and gives back what was held",
       GripCursor.step(over: true, shown: false, holding: false) == .none && GripCursor.step(over: true, shown: false, holding: true) == .giveBack)
// A page sets its own cursor from its process in answer to each move it hears, so a move over a drawn grip is taken; every other move goes on (the pane's hover and its own cursor need it).
expect("a move that sets the hand is taken, so a page under the grip hears none and sets no cursor over it",
       GripCursor.step(over: true, shown: true, holding: false).takesMove && GripCursor.step(over: true, shown: true, holding: true).takesMove)
expect("leaving the grip, a move elsewhere and a pane with no grip are not taken",
       !GripCursor.step(over: false, shown: true, holding: true).takesMove && !GripCursor.step(over: false, shown: true, holding: false).takesMove
       && !GripCursor.step(over: true, shown: false, holding: true).takesMove && !GripCursor.step(over: true, shown: false, holding: false).takesMove)

if failures > 0 {
    FileHandle.standardError.write(Data("check-windows: \(failures) of \(cases) cases failed\n".utf8))
    exit(1)
}
print("check-windows: \(cases) cases passed")
