import Foundation
import VarnickPeer

// `make check-move`: the pure rules of moving a pane to another tab (`PaneMove`, whose header says which) over made-up tabs and layouts, with no Varnick and no screen. Neither Varnick nor
// this package has a test target; this is how `check-windows` works. One `error:` line a failed case, exit 1 if there was any.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-move: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

typealias Layout = PeerLayout
let row = Layout.sideBySide, col = Layout.stacked

// Ids are lowercase uuids on the wire; short ones keep the cases readable.
let a = "aaaaaaaa-0000-0000-0000-000000000001"
let b = "bbbbbbbb-0000-0000-0000-000000000002"
let c = "cccccccc-0000-0000-0000-000000000003"
let d = "dddddddd-0000-0000-0000-000000000004"
let e = "eeeeeeee-0000-0000-0000-000000000005"

func leaf(_ id: String) -> Layout { .leaf(id) }
func split(_ axis: String, _ fraction: Double, _ first: Layout, _ second: Layout) -> Layout { .split(axis: axis, fraction: fraction, first, second) }

// MARK: Where a pane lands: beside a pane

let single = leaf(a)
let pair = split(row, 0.3, leaf(b), leaf(c))
let nested = split(col, 0.6, split(row, 0.25, leaf(b), leaf(c)), leaf(d))

let besideOnly = PaneMove.arrange(a, from: leaf(a), into: leaf(b), at: .beside(b, axis: row, first: false))
expect("a pane put beside the target's only pane is its right half, at half", besideOnly?.target == split(row, 0.5, leaf(b), leaf(a)), "\(String(describing: besideOnly))")
expect("and the tab it left, with no pane, is gone", besideOnly?.source == nil && besideOnly != nil, "\(String(describing: besideOnly))")

let below = PaneMove.arrange(a, from: split(row, 0.5, leaf(a), leaf(e)), into: pair, at: .beside(c, axis: col, first: false))
expect("below the focused pane is stacked, second", below?.target == split(row, 0.3, leaf(b), split(col, 0.5, leaf(c), leaf(a))), "\(String(describing: below))")
expect("the source closes up around the pane that left", below?.source == leaf(e), "\(String(describing: below))")

let before = PaneMove.arrange(a, from: split(row, 0.5, leaf(a), leaf(e)), into: pair, at: .beside(b, axis: row, first: true))
expect("the first side of a pane puts the new one first", before?.target == split(row, 0.3, split(row, 0.5, leaf(a), leaf(b)), leaf(c)), "\(String(describing: before))")

let inNested = PaneMove.arrange(a, from: split(row, 0.5, leaf(a), leaf(e)), into: nested, at: .beside(d, axis: row, first: false))
expect("a split deeper in the target changes only that leaf, every fraction kept",
       inNested?.target == split(col, 0.6, split(row, 0.25, leaf(b), leaf(c)), split(row, 0.5, leaf(d), leaf(a))), "\(String(describing: inNested))")

let focusedRule = PaneMove.Place.besideFocused(c, below: false)
expect("the picker's return puts it beside, side by side", focusedRule == .beside(c, axis: row, first: false))
expect("and shift-return below, stacked", PaneMove.Place.besideFocused(c, below: true) == .beside(c, axis: col, first: false))

// MARK: Along a band

let bandRight = PaneMove.arrange(a, from: split(row, 0.5, leaf(a), leaf(e)), into: nested, at: .band(axis: row, first: false))
expect("a band runs the pane along the whole side at half, the target as it was in the other half",
       bandRight?.target == split(row, 0.5, nested, leaf(a)), "\(String(describing: bandRight))")
let bandTop = PaneMove.arrange(a, from: split(row, 0.5, leaf(a), leaf(e)), into: pair, at: .band(axis: col, first: true))
expect("the top band is first", bandTop?.target == split(col, 0.5, leaf(a), pair), "\(String(describing: bandTop))")

// MARK: A swap across two layouts

let swapped = PaneMove.arrange(a, from: split(row, 0.4, leaf(a), leaf(e)), into: nested, at: .swap(with: c))
expect("a swap puts each pane in the other's place, in both tabs", swapped?.target == split(col, 0.6, split(row, 0.25, leaf(b), leaf(a)), leaf(d)), "\(String(describing: swapped))")
expect("and the source keeps its splits and sizes", swapped?.source == split(row, 0.4, leaf(c), leaf(e)), "\(String(describing: swapped))")
let swappedLast = PaneMove.arrange(a, from: leaf(a), into: pair, at: .swap(with: b))
expect("a swap with a tab's only pane leaves that tab holding the other, not closed", swappedLast?.source == leaf(b) && swappedLast?.target == split(row, 0.3, leaf(a), leaf(c)), "\(String(describing: swappedLast))")

// MARK: The source losing its last pane, a nested source

let lastLeaves = PaneMove.arrange(a, from: single, into: pair, at: .beside(b, axis: row, first: false))
expect("the source's only pane leaving leaves it nothing, which is a tab that closes", lastLeaves?.source == nil && lastLeaves?.target.panes.sorted() == [a, b, c].sorted(), "\(String(describing: lastLeaves))")
let fromNested = PaneMove.arrange(c, from: nested, into: leaf(e), at: .beside(e, axis: row, first: false))
expect("a pane out of a nested source: its sibling takes the split's place, other fractions as they were",
       fromNested?.source == split(col, 0.6, leaf(b), leaf(d)), "\(String(describing: fromNested))")
let fromDeep = PaneMove.arrange(d, from: nested, into: leaf(e), at: .beside(e, axis: row, first: false))
expect("out of the outer split, the inner one takes its whole place", fromDeep?.source == split(row, 0.25, leaf(b), leaf(c)), "\(String(describing: fromDeep))")

// MARK: What is refused

expect("a pane that isn't in the source is nobody's to move", PaneMove.arrange(e, from: pair, into: nested, at: .beside(d, axis: row, first: false)) == nil)
expect("a target pane that isn't in the target is nowhere to land", PaneMove.arrange(a, from: split(row, 0.5, leaf(a), leaf(e)), into: pair, at: .beside(d, axis: row, first: false)) == nil)
expect("a pane already in the target is a move within a tab, which this isn't", PaneMove.arrange(b, from: pair, into: pair, at: .beside(c, axis: row, first: false)) == nil)
expect("a swap with a pane that isn't there is refused", PaneMove.arrange(a, from: split(row, 0.5, leaf(a), leaf(e)), into: pair, at: .swap(with: d)) == nil)
let upper = PaneMove.arrange(a.uppercased(), from: split(row, 0.5, leaf(a), leaf(e)), into: pair, at: .beside(b.uppercased(), axis: row, first: false))
expect("ids compare without case, and the layouts come back lowercase", upper?.target == split(row, 0.3, split(row, 0.5, leaf(b), leaf(a)), leaf(c)), "\(String(describing: upper))")
for result in [besideOnly, below, before, inNested, bandRight, bandTop, swapped, lastLeaves, fromNested, fromDeep] {
    expect("every layout a move makes is well formed, each pane once", result.map { $0.target.isWellFormed && ($0.source?.isWellFormed ?? true) } == true, "\(String(describing: result))")
}

// MARK: The picker's rows

let w1 = UUID(), w2 = UUID()
func tab(_ id: Int, _ window: UUID?, panes: Int = 2, host: String? = nil, lock: String? = nil, unavailable: Bool = false) -> PaneMove.TabFacts<Int> {
    PaneMove.TabFacts(id: id, window: window, panes: panes, host: host, lock: lock, unavailable: unavailable)
}
let tabs = [tab(1, nil), tab(2, w1), tab(3, w1, panes: 1), tab(4, w2), tab(5, nil, panes: 3)]
let windows: [UUID?] = [nil, w1, w2]
let displays = ["MAIN", "LEFT"]

let listed = PaneMove.rows(moving: 2, tabs: tabs, windows: windows, keyWindow: w1, displays: displays)
let tabRows = listed.compactMap { row -> Int? in if case .tab(let id) = row.target { id } else { nil } }
expect("the other tabs are listed, the key window's first, the rest in the order of windows", tabRows == [3, 1, 5, 4], "\(tabRows)")
expect("the tab the pane is in isn't one of them", !tabRows.contains(2))
func place(_ window: UUID?) -> String { window == w1 ? "w1" : window == w2 ? "w2" : "panel" }
let newTabs = listed.compactMap { row -> String? in if case .newTab(let window) = row.target { place(window) } else { nil } }
expect("a new tab in each window follows, the key window's first and the panel included", newTabs == ["w1", "panel", "w2"], "\(newTabs)")
let newWindows = listed.compactMap { row -> String? in if case .newWindow(let display) = row.target { display } else { nil } }
expect("a new window on each display comes last", newWindows == displays && listed.suffix(2).allSatisfy { if case .newWindow = $0.target { true } else { false } })
expect("and they are all there is", listed.count == tabRows.count + newTabs.count + newWindows.count)

let lone = PaneMove.rows(moving: 3, tabs: tabs, windows: windows, keyWindow: w1, displays: displays)
let loneNew = lone.compactMap { row -> String? in if case .newTab(let window) = row.target { place(window) } else { nil } }
expect("a one-pane tab is not offered a new tab where it already is: that moves nothing", loneNew == ["panel", "w2"], "\(loneNew)")

let locked = PaneMove.rows(moving: 1, tabs: [tab(1, nil), tab(2, w1, lock: "Take over to change this tab."), tab(3, w1)], windows: windows, keyWindow: nil, displays: [])
let lockedRow = locked.first { if case .tab(2) = $0.target { true } else { false } }
expect("a tab another machine controls is listed with its reason", lockedRow?.refusal == "Take over to change this tab.", "\(String(describing: lockedRow))")
expect("and one that can take the pane has none", locked.first { if case .tab(3) = $0.target { true } else { false } }?.refusal == nil)

let skipped = PaneMove.rows(moving: 1, tabs: [tab(1, nil), tab(2, w1, unavailable: true), tab(3, w1, host: "peer-id"), tab(4, w1)], windows: windows, keyWindow: nil, displays: [])
let skippedIDs = skipped.compactMap { row -> Int? in if case .tab(let id) = row.target { id } else { nil } }
expect("a tab that is closing, a run nobody opened or the voice session's is not listed, nor another machine's", skippedIDs == [4], "\(skippedIDs)")
expect("a source that isn't there lists nothing", PaneMove.rows(moving: 99, tabs: tabs, windows: windows, keyWindow: nil, displays: displays).isEmpty)

// MARK: Why a pane can't be moved

expect("a pane of this Mac's tab can", PaneMove.refusal(of: tab(1, nil), pane: "Claude", machine: nil) == nil)
expect("so can a pane of another machine's tab (slice 3): the machine it runs on is no reason", PaneMove.refusal(of: tab(1, nil, host: "peer-id"), pane: "build", machine: "Mac-B") == nil)
expect("and its lock is read the same way: a tab this Mac doesn't control, or one a move is on its way for, says why", PaneMove.refusal(of: tab(1, nil, host: "peer-id", lock: "Take over to change this tab."), pane: "build", machine: "Mac-B") == "Take over to change this tab.")
expect("a locked tab says its own reason", PaneMove.refusal(of: tab(1, nil, lock: "Take over to change this tab."), pane: "x", machine: nil) == "Take over to change this tab.")
expect("a tab closing says so", PaneMove.refusal(of: tab(1, nil, unavailable: true), pane: "x", machine: nil)?.isEmpty == false)

// MARK: Why a pane can't join a tab (the drop's and the ghost's reading)

func name(_ host: String?) -> String? { host.map { _ in "Mac-B" } }
func joins(_ from: PaneMove.TabFacts<Int>, _ into: PaneMove.TabFacts<Int>) -> String? {
    PaneMove.refusal(of: from, pane: "Claude", machine: name(from.host), joining: into, targetMachine: name(into.host))
}
expect("a pane of this Mac joins another of this Mac's tabs", joins(tab(1, nil), tab(2, w1)) == nil)
let acrossMachines = joins(tab(1, nil), tab(2, w1, host: "peer-id"))
expect("it can't join another machine's tab, and the sentence says it runs on this Mac and where a drop does work", acrossMachines == "Claude runs on this Mac: it can join only this Mac's tabs. Drop it on a strip to give it a tab of its own.", "\(String(describing: acrossMachines))")
let hostPaneHere = joins(tab(1, nil, host: "peer-id"), tab(2, w1))
expect("a pane of another machine's tab can't join one of this Mac's: the sentence names the Mac it runs on and where a drop does work", hostPaneHere == "Claude runs on Mac-B: it can join only Mac-B's tabs. Drop it on a strip to give it a tab of its own.", "\(String(describing: hostPaneHere))")
expect("one that goes to a tab of the same other machine can (slice 3)", joins(tab(1, nil, host: "peer-id"), tab(2, w1, host: "peer-id")) == nil)
expect("a pane of one machine can't join a tab of a third", joins(tab(1, nil, host: "peer-id"), tab(2, w1, host: "other-id"))?.contains("only Mac-B's tabs") == true)
expect("a locked tab of the other machine says why, as one of this Mac's does", joins(tab(1, nil, host: "peer-id"), tab(2, w1, host: "peer-id", lock: "Take over to change this tab.")) == "Take over to change this tab.")
expect("a locked target says why", joins(tab(1, nil), tab(2, w1, lock: "Take over to change this tab.")) == "Take over to change this tab.")
expect("a locked source says why, whatever the target", joins(tab(1, nil, lock: "Take over to change this tab."), tab(2, w1)) == "Take over to change this tab.")
expect("a target that is closing takes nothing", joins(tab(1, nil), tab(2, w1, unavailable: true)) != nil)

// MARK: What a pane dragged out of its tab is over

let wa = UUID(), wb = UUID(), wc = UUID()
func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> WindowRect { WindowRect(x: x, y: y, width: w, height: h) }
// Window A (0,0)-(1000,700) with a strip on its top edge (y 660...700), two tabs and panes below; window B in front of it over (800,300)-(1400,700), its own strip and panes; C is an empty
// window far right, whose strip is its whole window.
func dropWindows() -> [PaneMove.DropWindow<UUID>] {
    let b = PaneMove.DropWindow(id: wb, frame: rect(800, 300, 600, 400), strip: rect(800, 660, 600, 40), tabs: [(id: wb, rect: rect(800, 660, 120, 40))], panes: rect(800, 300, 600, 360))
    let a = PaneMove.DropWindow(id: wa, frame: rect(0, 0, 1000, 700), strip: rect(0, 660, 1000, 40),
                                tabs: [(id: wa, rect: rect(0, 660, 150, 40)), (id: UUID(), rect: rect(154, 660, 150, 40))], panes: rect(0, 0, 780, 660))
    let c = PaneMove.DropWindow(id: wc, frame: rect(1500, 0, 400, 400), strip: rect(1500, 0, 400, 400), tabs: [], panes: nil)
    return [b, a, c]
}
let spot = { (x: Double, y: Double) in PaneMove.DropSpot.at((x: x, y: y), windows: dropWindows()) }
expect("over a window's panes area is the panes of that window", spot(300, 300) == .panes(window: wa))
if case .tab(let window, _) = spot(200, 680) { expect("over a tab in a strip is that tab, in that window", window == wa) } else { expect("over a tab in a strip is that tab", false, "\(spot(200, 680))") }
expect("over a strip between or after its tabs is the strip", spot(600, 680) == .strip(window: wa))
expect("over a window's file tree or header, outside its strip and panes, takes nothing", spot(900, 100) == .nowhere && spot(790, 100) == .nowhere)
expect("a window in front takes the point over the one behind it, strip and panes alike", spot(850, 500) == .panes(window: wb) && spot(850, 680) != .strip(window: wa))
expect("over the front window's tab is that tab", { if case .tab(let w, _) = spot(850, 680) { w == wb } else { false } }())
expect("outside every window is a window of its own", spot(1450, 100) == .newWindow && spot(-5, 10) == .newWindow)
expect("a window that shows no tab is dropped into by its whole window", spot(1700, 200) == .strip(window: wc))
expect("a window's edge is inside it", spot(0, 0) == .panes(window: wa) && spot(1400, 700) == .strip(window: wb))
expect("no windows is a window of its own wherever", PaneMove.DropSpot<UUID>.at((x: 1, y: 1), windows: []) == .newWindow)
let gapWindow = PaneMove.DropWindow(id: wa, frame: rect(0, 0, 500, 300), strip: nil, tabs: [], panes: nil)
expect("a window with neither strip nor panes (not laid out yet) takes nothing", PaneMove.DropSpot.at((x: 10, y: 10), windows: [gapWindow]) == .nowhere)

// MARK: What a pane let go over a gap of a strip does

expect("a pane of a tab of several becomes a tab of its own at any gap, its own strip's included", PaneMove.GapDrop.at(gap: 1, own: 1, panes: 3) == .newTab && PaneMove.GapDrop.at(gap: 0, own: nil, panes: 3) == .newTab)
expect("a one-pane tab over a gap of a strip it is not in moves whole there: a new tab", PaneMove.GapDrop.at(gap: 2, own: nil, panes: 1) == .newTab)
expect("a one-pane tab over the gaps beside itself stays where it is", PaneMove.GapDrop.at(gap: 1, own: 1, panes: 1) == .nothing && PaneMove.GapDrop.at(gap: 2, own: 1, panes: 1) == .nothing)
expect("and over any other gap of its own strip it reorders", PaneMove.GapDrop.at(gap: 0, own: 1, panes: 1) == .reorder && PaneMove.GapDrop.at(gap: 3, own: 1, panes: 1) == .reorder)
expect("the first and the last tab have their own two gaps beside them", PaneMove.GapDrop.at(gap: 0, own: 0, panes: 1) == .nothing && PaneMove.GapDrop.at(gap: 1, own: 0, panes: 1) == .nothing
       && PaneMove.GapDrop.at(gap: 3, own: 2, panes: 1) == .nothing && PaneMove.GapDrop.at(gap: 0, own: 2, panes: 1) == .reorder)

// MARK: The origin a pane takes

expect("joining a tab made for another machine, the pane takes that machine as its origin", PaneMove.origin(of: nil, joining: ["Mac-B", "Mac-B"]) == "Mac-B")
expect("joining one this Mac made, it takes none: its origin was another's", PaneMove.origin(of: "Mac-B", joining: [nil]) == nil)
expect("the tab's origin is its first running pane's", PaneMove.origin(of: "Mac-C", joining: ["Mac-B", nil]) == "Mac-B")
expect("a tab with no Claude or terminal pane has none to give: the pane keeps its own", PaneMove.origin(of: "Mac-B", joining: []) == "Mac-B")
expect("a label is rewritten only when the origin changes", PaneMove.relabels(from: nil, to: "Mac-B") && PaneMove.relabels(from: "Mac-B", to: nil) && PaneMove.relabels(from: "Mac-B", to: "Mac-C"))
expect("and not when it is the same, whatever its case", !PaneMove.relabels(from: "MAC-B", to: "mac-b") && !PaneMove.relabels(from: nil, to: nil))

// MARK: What a Mac viewing a host's tabs finds moved

let before1 = [(tab: "T1", panes: [a, b]), (tab: "T2", panes: [c])]
/// A host's listing of tabs: each pane running unless it is named in `idle`.
func listing(_ tabs: [(tab: String, panes: [String])], idle: Set<String> = []) -> [(tab: String, panes: [(id: String, running: Bool)])] {
    tabs.map { (tab: $0.tab, panes: $0.panes.map { (id: $0, running: !idle.contains($0)) }) }
}
let moved = PaneMove.hostMoves(open: before1, listed: listing([(tab: "T1", panes: [a]), (tab: "T2", panes: [c, b])]))
expect("a pane the host now lists in another tab has moved", moved == [PaneMove.HostMove(pane: b, from: "T1", to: "T2")], "\(moved)")
expect("nothing moved when each tab still lists its panes", PaneMove.hostMoves(open: before1, listed: listing([(tab: "T1", panes: [a, b]), (tab: "T2", panes: [c])])).isEmpty)
let gone = PaneMove.hostMoves(open: before1, listed: listing([(tab: "T2", panes: [c, a, b])]))
expect("a tab the host no longer lists gave its panes to the tab that has them", Set(gone.map(\.pane)) == [a, b] && gone.allSatisfy { $0.from == "T1" && $0.to == "T2" }, "\(gone)")
expect("a pane the host lists nowhere is not a move: it ends by itself", PaneMove.hostMoves(open: before1, listed: listing([(tab: "T1", panes: [a]), (tab: "T2", panes: [c])])).isEmpty)
expect("a pane listed in its own tab and another is where it is", PaneMove.hostMoves(open: before1, listed: listing([(tab: "T1", panes: [a, b]), (tab: "T2", panes: [c, b])])).isEmpty)
let toUnopened = PaneMove.hostMoves(open: [(tab: "T1", panes: [a, b])], listed: listing([(tab: "T1", panes: [a]), (tab: "T9", panes: [b])]))
expect("a pane moved to a tab that isn't open here is still reported, for the caller to close", toUnopened == [PaneMove.HostMove(pane: b, from: "T1", to: "T9")], "\(toUnopened)")
let mixedCase = PaneMove.hostMoves(open: [(tab: "T1", panes: [a.uppercased()])], listed: listing([(tab: "T2", panes: [a])]))
expect("ids compare without case", mixedCase.count == 1, "\(mixedCase)")
// A pane listed in another tab but not running is a session being resumed there, not a move.
expect("a pane the host lists in another tab, not running, has not moved", PaneMove.hostMoves(open: before1, listed: listing([(tab: "T1", panes: [a]), (tab: "T2", panes: [c, b])], idle: [b])).isEmpty)
expect("the same pane listed running is a move",
       PaneMove.hostMoves(open: [(tab: "T1", panes: [a])], listed: listing([(tab: "T2", panes: [a])])).count == 1)

// MARK: Which tabs a following Mac closes

let swappedPanes = [PaneMove.HostMove(pane: a, from: "T1", to: "T2"), PaneMove.HostMove(pane: c, from: "T2", to: "T1")]
expect("a tab that gives its only pane and takes one is not emptied",
       PaneMove.hostEmptied(open: [(tab: "T1", panes: [a], others: 0), (tab: "T2", panes: [c], others: 0)], moves: swappedPanes).isEmpty)
let oneWay = [PaneMove.HostMove(pane: a, from: "T1", to: "T2")]
expect("a tab that gives its only pane and takes none is emptied", PaneMove.hostEmptied(open: [(tab: "T1", panes: [a], others: 0), (tab: "T2", panes: [c], others: 0)], moves: oneWay) == ["T1"])
expect("a tab with a page or a file left is not: the listing closes those", PaneMove.hostEmptied(open: [(tab: "T1", panes: [a], others: 1), (tab: "T2", panes: [c], others: 0)], moves: oneWay).isEmpty)
expect("a tab that keeps a pane is not", PaneMove.hostEmptied(open: [(tab: "T1", panes: [a, b], others: 0)], moves: oneWay).isEmpty)
expect("a tab that gave two of two is emptied; ids compare without case", PaneMove.hostEmptied(open: [(tab: "T1", panes: [a, b], others: 0)], moves: [PaneMove.HostMove(pane: a.uppercased(), from: "t1", to: "T2"), PaneMove.HostMove(pane: b, from: "T1", to: "T2")]) == ["T1"])
// A pane that goes to a tab not open here while its tab takes another: the tab stays (so the pane that left is still in its tree until the rebuild, and must not be closed before it).
let toUnopenedSwap = [PaneMove.HostMove(pane: a, from: "T1", to: "T9"), PaneMove.HostMove(pane: c, from: "T2", to: "T1")]
expect("a tab that gives its only pane to a tab not open here and takes one stays; the one that only gives goes",
       PaneMove.hostEmptied(open: [(tab: "T1", panes: [a], others: 0), (tab: "T2", panes: [c], others: 0)], moves: toUnopenedSwap) == ["T2"])
expect("a tab no move leaves is never emptied", PaneMove.hostEmptied(open: [(tab: "T2", panes: [], others: 0)], moves: oneWay).isEmpty)

// MARK: A viewing Mac's own panes in a host's layout

// a, b, c and f are the host's; d and e are windows a's pages opened on the viewing Mac (e through d).
let f = "ffffffff-0000-0000-0000-000000000006"
let openers = [d: a, e: a]
let mine = Set(openers.keys)
/// What the viewing Mac sends the host, and what it rebuilds from the host's `listed` layout.
func sent(_ current: Layout) -> Layout? { current.pruned(keeping: Set(current.panes).subtracting(mine)) }
func rebuilt(_ listed: Layout, _ current: Layout) -> Layout { listed.grafting(openers, from: current) }

let opened = split(row, 0.7, split(row, 0.4, leaf(a), leaf(d)), leaf(b))
expect("a page's window is left out of what is sent, and the host's split keeps its share", sent(opened) == split(row, 0.7, leaf(a), leaf(b)), "\(String(describing: sent(opened)))")
expect("so a listing without it is no change of shape", sent(opened).map { $0.sameShape(as: split(row, 0.7, leaf(a), leaf(b))) } == true)
expect("a rebuild from the same layout puts it back where it was, its divider kept", rebuilt(sent(opened)!, opened) == opened, "\(rebuilt(sent(opened)!, opened))")
let added = rebuilt(split(row, 0.7, leaf(a), split(col, 0.5, leaf(b), leaf(c))), opened)
expect("a pane the host adds elsewhere leaves it beside its opener", added == split(row, 0.7, split(row, 0.4, leaf(a), leaf(d)), split(col, 0.5, leaf(b), leaf(c))), "\(added)")
let splitOpener = rebuilt(split(row, 0.7, split(col, 0.5, leaf(a), leaf(c)), leaf(b)), opened)
expect("a split of its opener leaves it beside the opener, not beside the new pane", splitOpener == split(row, 0.7, split(col, 0.5, split(row, 0.4, leaf(a), leaf(d)), leaf(c)), leaf(b)), "\(splitOpener)")
let movedAcross = rebuilt(split(row, 0.5, leaf(b), leaf(a)), opened)
expect("it follows its opener where the host moves it", movedAcross == split(row, 0.5, leaf(b), split(row, 0.4, leaf(a), leaf(d))), "\(movedAcross)")
let openerGone = rebuilt(split(col, 0.6, leaf(b), leaf(c)), opened)
expect("with its opener gone it goes beside the last pane", openerGone == split(col, 0.6, leaf(b), split(row, 0.4, leaf(c), leaf(d))), "\(openerGone)")
let chain = split(row, 0.5, split(col, 0.3, leaf(a), split(row, 0.6, leaf(d), leaf(e))), leaf(b))
expect("a window opened by a window stays with it", rebuilt(sent(chain)!, chain) == chain, "\(rebuilt(sent(chain)!, chain))")
let twice = split(row, 0.5, split(col, 0.3, split(row, 0.6, leaf(a), leaf(d)), leaf(e)), leaf(b))
expect("two around one pane come back in their places", rebuilt(sent(twice)!, twice) == twice, "\(rebuilt(sent(twice)!, twice))")
let ahead = split(col, 0.25, leaf(d), split(row, 0.5, leaf(a), leaf(b)))
expect("one put first along a side of the tab stays there", rebuilt(sent(ahead)!, ahead) == ahead, "\(rebuilt(sent(ahead)!, ahead))")
let wider = rebuilt(split(row, 0.5, split(row, 0.5, leaf(a), leaf(b)), leaf(c)), ahead)
expect("and around the panes it was along when the host adds one", wider == split(row, 0.5, split(col, 0.25, leaf(d), split(row, 0.5, leaf(a), leaf(b))), leaf(c)), "\(wider)")
let apart = rebuilt(split(row, 0.5, split(row, 0.5, leaf(a), leaf(c)), leaf(b)), ahead)
expect("panes the host has put apart: it goes beside its opener", apart == split(row, 0.5, split(row, 0.5, split(col, 0.25, leaf(d), leaf(a)), leaf(c)), leaf(b)), "\(apart)")
// (a / b) | d: the opener was split below after it opened the window, so the window lies along both. Then the host adds a pane.
let along = split(row, 0.6, split(col, 0.5, leaf(a), leaf(b)), leaf(d))
let underneath = rebuilt(split(col, 0.5, leaf(a), split(row, 0.5, leaf(b), leaf(c))), along)
expect("the group it sat along is broken up by a pane beside the other one: it stays by its opener",
       underneath == split(col, 0.5, split(row, 0.6, leaf(a), leaf(d)), split(row, 0.5, leaf(b), leaf(c))), "\(underneath)")
let besideOpener = rebuilt(split(col, 0.5, split(row, 0.5, leaf(a), leaf(f)), leaf(b)), along)
expect("and by a pane beside the opener: it stays by its opener", besideOpener == split(col, 0.5, split(row, 0.5, split(row, 0.6, leaf(a), leaf(d)), leaf(f)), leaf(b)), "\(besideOpener)")
let through = split(row, 0.6, split(col, 0.5, leaf(a), leaf(b)), leaf(e))
expect("a window opened by a window, the one between closed, stays by the host pane behind both",
       rebuilt(split(col, 0.5, leaf(a), split(row, 0.5, leaf(b), leaf(c))), through) == split(col, 0.5, split(row, 0.6, leaf(a), leaf(e)), split(row, 0.5, leaf(b), leaf(c))))
let both = split(row, 0.6, split(col, 0.5, leaf(a), leaf(b)), split(col, 0.3, leaf(d), leaf(e)))
let carried = rebuilt(split(col, 0.5, leaf(a), split(row, 0.5, leaf(b), leaf(c))), both)
expect("two windows together stay together by their opener", carried == split(col, 0.5, split(row, 0.6, leaf(a), split(col, 0.3, leaf(d), leaf(e))), split(row, 0.5, leaf(b), leaf(c))), "\(carried)")
expect("with none of this Mac's own panes the host's layout is as it listed it", split(row, 0.5, leaf(b), leaf(c)).grafting([:], from: pair) == split(row, 0.5, leaf(b), leaf(c)))
for result in [added, splitOpener, movedAcross, openerGone, wider, apart, underneath, besideOpener, carried] {
    expect("every rebuilt layout is well formed, each pane once", result.isWellFormed && Set(result.panes).count == result.panes.count, "\(result)")
}

// MARK: A drop beside one of them, moved there by the host

/// c dropped into `layout` at `place`: what the host is told and what shows here, after checking that a rebuild onto what the host then lists leaves that unchanged.
func dropped(_ layout: Layout, _ place: PaneMove.Place, _ name: String) -> (told: PaneMove.Place, here: Layout?) {
    let places = PaneMove.hostPlace(place, of: c, into: layout, openers: openers)
    let here = PaneMove.arrange(c, from: leaf(c), into: layout, at: places.here)?.target
    let there = sent(layout).flatMap { PaneMove.arrange(c, from: leaf(c), into: $0, at: places.sent)?.target }
    // What the host lists next. Shown as made, this Mac has `arrange`d it with its own dividers, which the host takes only as the same panes.
    var listed = there
    if places.here != places.sent {
        listed = here.flatMap(sent)
        let taken = there.flatMap { there in listed.map { there.accepts($0) && there.sameArrangement(as: $0) } }
        expect("\(name): the host takes these dividers, its tree as it was", taken == true, "\(String(describing: there)) \(String(describing: listed))")
    }
    let unchanged = here.flatMap { here in listed.map { rebuilt($0, here) == here && sent(here)?.sameShape(as: $0) == true } }
    expect("\(name): the next listing moves nothing", unchanged == true, "\(places) \(String(describing: here)) \(String(describing: listed))")
    return (places.sent, here)
}
func expectDrop(_ layout: Layout, _ place: PaneMove.Place, _ name: String, told: PaneMove.Place, here: Layout) {
    let result = dropped(layout, place, name)
    expect("\(name): the host is told the nearest place it has", result.told == told, "\(result.told)")
    expect("\(name): it shows here where it lands", result.here == here, "\(String(describing: result.here))")
}
let pairWithWindow = split(row, 0.5, leaf(a), leaf(d))
let rightOfOpener = PaneMove.Place.beside(a, axis: row, first: false)
for (name, axis, first, landed) in [("on the window's left half", row, true, split(row, 0.5, leaf(c), leaf(d))),
                                    ("on the window's right half", row, false, split(row, 0.5, leaf(d), leaf(c))),
                                    ("on the window's top half", col, true, split(col, 0.5, leaf(c), leaf(d))),
                                    ("on the window's bottom half", col, false, split(col, 0.5, leaf(d), leaf(c)))] {
    expectDrop(pairWithWindow, .beside(d, axis: axis, first: first), name, told: rightOfOpener, here: split(row, 0.5, leaf(a), landed))
}
// (a / b) | d, the window along a whole side: the host's place for a drop on either half of it is its band.
let column = split(col, 0.5, leaf(a), leaf(b))
let wholeSide = split(row, 0.5, column, leaf(d))
let band = PaneMove.Place.band(axis: row, first: false)
expectDrop(wholeSide, .beside(d, axis: row, first: true), "left of a window along a side", told: band, here: split(row, 0.5, column, split(row, 0.5, leaf(c), leaf(d))))
expectDrop(wholeSide, .beside(d, axis: row, first: false), "right of a window along a side", told: band, here: split(row, 0.5, column, split(row, 0.5, leaf(d), leaf(c))))
expectDrop(split(row, 0.5, leaf(a), split(col, 0.5, leaf(d), leaf(e))), .beside(e, axis: row, first: false), "beside a window opened by a window",
           told: rightOfOpener, here: split(row, 0.5, leaf(a), split(col, 0.5, leaf(d), split(row, 0.5, leaf(e), leaf(c)))))
expectDrop(pairWithWindow, .besideFocused(d, below: false), "the picker's place beside a focused window",
           told: rightOfOpener, here: split(row, 0.5, leaf(a), split(row, 0.5, leaf(d), leaf(c))))
// A divider the user dragged doesn't move the drop, and the host is given its share: without that, its listing would put the two halves back.
let dragged = split(row, 0.7, leaf(a), leaf(d))
for (name, axis, first, landed) in [("past a window whose divider was dragged", row, false, split(row, 0.5, leaf(d), leaf(c))),
                                    ("between a page and its window with a dragged divider", row, true, split(row, 0.5, leaf(c), leaf(d))),
                                    ("under a window whose divider was dragged", col, false, split(col, 0.5, leaf(d), leaf(c)))] {
    let result = dropped(dragged, .beside(d, axis: axis, first: first), name)
    expect("\(name): it shows where it was dropped, the divider kept", result.here == split(row, 0.7, leaf(a), landed), "\(String(describing: result.here))")
    expect("\(name): the host is sent the dragged share", result.here.flatMap(sent) == split(row, 0.7, leaf(a), leaf(c)))
}
let draggedSide = dropped(split(row, 0.7, column, leaf(d)), .beside(d, axis: row, first: false), "right of a window along a side, its divider dragged")
expect("right of a window along a side, its divider dragged: the host is sent the dragged share", draggedSide.here.flatMap(sent) == split(row, 0.7, column, leaf(c)), "\(String(describing: draggedSide.here))")
// The window can close while the host answers: the place that names it is refused, the host's still goes.
let closedMeanwhile = PaneMove.hostPlace(.beside(d, axis: row, first: false), of: c, into: dragged, openers: openers)
expect("with the window closed meanwhile, the drop's own place is refused and the host's still joins",
       PaneMove.arrange(c, from: leaf(c), into: leaf(a), at: closedMeanwhile.here) == nil && PaneMove.arrange(c, from: leaf(c), into: leaf(a), at: closedMeanwhile.sent)?.target == split(row, 0.5, leaf(a), leaf(c)))
let deep = split(col, 0.5, wholeSide, leaf(f))
let jumped = dropped(deep, .beside(d, axis: row, first: true), "beside a window deep in the tab")
expect("a drop that would jump at the next listing shows where the host is told: beside the opener",
       jumped.told == .beside(a, axis: row, first: true) && jumped.here == split(col, 0.5, split(row, 0.5, split(col, 0.5, split(row, 0.5, leaf(c), leaf(a)), leaf(b)), leaf(d)), leaf(f)),
       "\(jumped)")
for place in [PaneMove.Place.beside(a, axis: col, first: true), .band(axis: row, first: true)] {
    let places = PaneMove.hostPlace(place, of: c, into: pairWithWindow, openers: openers)
    expect("a place beside a host pane or along a side is told and shown as it is", places.sent == place && places.here == place, "\(places)")
}

// MARK: What a viewing Mac asks a host

let hostTab = "11111111-0000-0000-0000-000000000001"
func wired(_ ask: PeerMoveAsk) -> PeerMoveAsk? { PeerJSON.decode(PeerMoveAsk.self, from: PeerJSON.line(ask)) }
let places: [PaneMove.Place] = [.beside(b, axis: row, first: false), .beside(c.uppercased(), axis: col, first: true), .band(axis: col, first: false), .band(axis: row, first: true), .swap(with: d)]
for place in places {
    let back = wired(PeerMoveAsk(into: hostTab, place: place))?.plan
    let lowered: PaneMove.Place = switch place {
    case .beside(let pane, let axis, let first): .beside(pane.lowercased(), axis: axis, first: first)
    case .band, .swap: place
    }
    expect("an ask for a tab and a place survives the wire and reads back as the place: \(place)", back == .join(tab: hostTab, place: lowered), "\(String(describing: back))")
}
expect("an ask with no tab is a tab of its own, and survives the wire", wired(PeerMoveAsk(into: nil, place: nil))?.plan == .newTab)
expect("a tab and no place is no plan", PeerMoveAsk(into: hostTab, place: nil).plan == nil)
expect("a place and no tab is no plan", PeerMoveAsk(into: nil, place: .band(axis: row, first: false)).plan == nil)
expect("a tab that isn't an id is no plan", PeerMoveAsk(into: "tab", place: .band(axis: row, first: false)).plan == nil)
expect("a place that names a pane that isn't an id is no plan", PeerMoveAsk(into: hostTab, place: .swap(with: "pane")).plan == nil && PeerMoveAsk(into: hostTab, place: .beside("pane", axis: row, first: false)).plan == nil)
expect("an axis the layouts don't have is no plan", PeerMoveAsk(into: hostTab, place: .band(axis: "diagonal", first: false)).plan == nil && PeerMoveAsk(into: hostTab, place: .beside(b, axis: "", first: false)).plan == nil)
expect("a place the build doesn't know is no plan", PeerJSON.decode(PeerMoveAsk.self, from: "{\"into\":\"\(hostTab)\",\"place\":\"corner\"}")?.plan == nil)
expect("a pane already in the tab it was to join, or alone when it was to be a tab of its own, is where the ask put it",
       PaneMove.alreadyMoved(into: hostTab.uppercased(), now: hostTab, panes: 3) && PaneMove.alreadyMoved(into: nil, now: a, panes: 1))
expect("one in another tab, or in a tab of several when it was to be alone, is not", !PaneMove.alreadyMoved(into: hostTab, now: a, panes: 1) && !PaneMove.alreadyMoved(into: nil, now: a, panes: 2))
var moveRequest = PeerRequest(.movePane)
moveRequest.tab = a
moveRequest.pane = b
moveRequest.move = PeerMoveAsk(into: hostTab, place: .band(axis: row, first: true))
let decodedMove = PeerJSON.decode(PeerRequest.self, from: PeerJSON.line(moveRequest))
expect("a move request carries its ask", decodedMove?.op == .movePane && decodedMove?.move == moveRequest.move && decodedMove?.tab == a && decodedMove?.pane == b)
expect("it is a Mac's alone: a listed device is refused it", PeerProtocol.isMacsOnly(.movePane))
expect("an older build doesn't know the operation, so it answers Unknown request and reads no field of it", PeerJSON.decode(PeerRequest.self, from: "{\"v\":35,\"op\":\"movePaneNext\"}") == nil)
expect("and the request needed no protocol bump", PeerProtocol.version == 35 && !PeerProtocol.answersAnyVersion(.movePane))

// MARK: A headless host's records

let sIDa = "aaaaaaaa-1111-0000-0000-00000000000a", tIDb = "bbbbbbbb-1111-0000-0000-00000000000b"
let rA = "aaaaaaaa-2222-0000-0000-00000000000a", rB = "bbbbbbbb-2222-0000-0000-00000000000b", rC = "cccccccc-2222-0000-0000-00000000000c", rD = "dddddddd-2222-0000-0000-00000000000d", rGone = "eeeeeeee-2222-0000-0000-00000000000e"
func hostRecords(apart: Set<String> = []) -> [PaneMove.HostRecord] {
    [PaneMove.HostRecord(id: rA, tab: sIDa, origin: "Mac-B", open: true, apart: apart.contains(rA)),
     PaneMove.HostRecord(id: rB, tab: sIDa, origin: "Mac-B", open: true),
     PaneMove.HostRecord(id: rC, tab: tIDb, origin: nil, open: true, apart: apart.contains(rC)),
     PaneMove.HostRecord(id: rD, tab: tIDb, origin: nil, open: true),
     PaneMove.HostRecord(id: rGone, tab: sIDa, origin: "Mac-B", open: false)]
}
func hostTabs(sourcePanes: Layout) -> [PaneMove.HostTab] { [PaneMove.HostTab(id: sIDa, layout: sourcePanes), PaneMove.HostTab(id: tIDb, layout: split(row, 0.5, leaf(rC), leaf(rD)))] }
let sTwo = split(row, 0.5, leaf(rA), leaf(rB)), sOne = leaf(rA)
func rehomed(_ pane: String, _ source: Layout, _ plan: PeerMoveAsk.Plan, apart: Set<String> = [], records: [PaneMove.HostRecord]? = nil) -> PaneMove.Rehomed {
    PaneMove.rehome(pane, from: PaneMove.HostTab(id: sIDa, layout: source), plan: plan, among: hostTabs(sourcePanes: source), records: records ?? hostRecords(apart: apart), newTab: "cccccccc-3333-0000-0000-00000000000c")
}
let joinPlan = PeerMoveAsk.Plan.join(tab: tIDb, place: .beside(rC, axis: row, first: false))
if case .done(let made) = rehomed(rB, sTwo, joinPlan) {
    expect("a pane joining a tab names it, and the source keeps its other pane", made.records.first { $0.id == rB }?.tab == tIDb && made.source == leaf(rA) && made.target.id == tIDb && made.target.layout.panes.contains(rB))
    expect("it takes the tab's origin, here none", made.records.first { $0.id == rB }?.origin == nil && made.records.first { $0.id == rA }?.origin == "Mac-B")
    expect("the source's ended record stays with it while the source has an open pane", made.records.first { $0.id == rGone }?.tab == sIDa)
} else { expect("a move into another tab is made", false) }
if case .done(let made) = rehomed(rA, sOne, joinPlan, records: hostRecords().filter { $0.id != rB }) {
    expect("a tab whose last open pane left is no tab", made.source == nil)
    expect("its ended records go to the tab the pane joined, so Recent lists no tab that ended nothing and Reopen starts no pane the user closed", made.records.first { $0.id == rGone }?.tab == tIDb && made.records.first { $0.id == rA }?.tab == tIDb)
    expect("no record names the emptied tab", !made.records.contains { $0.tab == sIDa })
} else { expect("the last pane of a tab can move out", false) }
if case .done(let made) = rehomed(rB, sTwo, .newTab) {
    expect("a tab of its own names the new id, keeps the pane's origin and leaves the source's ended record in the source", made.records.first { $0.id == rB }?.tab == "cccccccc-3333-0000-0000-00000000000c"
           && made.records.first { $0.id == rB }?.origin == "Mac-B" && made.records.first { $0.id == rGone }?.tab == sIDa && made.source == leaf(rA) && made.target.layout == leaf(rB))
} else { expect("a pane of a tab of several can have a tab of its own", false) }
expect("a pane alone in its tab can't be given a tab of its own", rehomed(rA, sOne, .newTab) == .refused)
if case .done(let made) = rehomed(rB, sTwo, .join(tab: tIDb, place: .swap(with: rC))) {
    expect("a swap trades the two panes' tabs, each taking the origin of the tab it joined, and nothing closes",
           made.records.first { $0.id == rB }?.tab == tIDb && made.records.first { $0.id == rC }?.tab == sIDa && made.records.first { $0.id == rC }?.origin == "Mac-B" && made.source != nil)
} else { expect("a swap across tabs is made", false) }
expect("a run nobody opened or a test's receiver in the source takes part in no move", rehomed(rB, sTwo, joinPlan, apart: [rA]) == .apart && rehomed(rB, sTwo, .newTab, apart: [rA]) == .apart)
expect("nor does one in the target", rehomed(rB, sTwo, joinPlan, apart: [rC]) == .apart)
expect("but one in a tab the move doesn't touch is no reason", { if case .done = rehomed(rB, sTwo, .newTab, apart: [rC]) { true } else { false } }())
expect("a pane that isn't in the source, an ended one, a tab that isn't open and the source itself are refused",
       rehomed(rD, sTwo, joinPlan) == .noPane && rehomed(rGone, sTwo, joinPlan) == .noPane && rehomed(rB, sTwo, .join(tab: "ffffffff-1111-0000-0000-00000000000f", place: .band(axis: row, first: false))) == .noTab
       && rehomed(rB, sTwo, .join(tab: sIDa, place: .band(axis: row, first: false))) == .noTab)
expect("a place naming a pane the target hasn't is refused", rehomed(rB, sTwo, .join(tab: tIDb, place: .beside(rA, axis: row, first: false))) == .refused)

if failures > 0 {
    FileHandle.standardError.write(Data("check-move: \(failures) of \(cases) cases failed\n".utf8))
    exit(1)
}
print("check-move: \(cases) cases passed")
