import Foundation
import VarnickPeer

// `make check-zoom`: a page pane's zoom levels (`PageZoom`, Packages/VarnickPeer) with no Varnick and no engine. Neither Varnick nor this package has a test target; this is how
// `check-keys` works. One `error:` line a failed case, exit 1 if there was any.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-zoom: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

// Chrome's levels.
expect("the levels are Chrome's", PageZoom.steps == [25, 33, 50, 67, 75, 80, 90, 100, 110, 125, 150, 175, 200, 250, 300, 400, 500])
expect("the levels rise", zip(PageZoom.steps, PageZoom.steps.dropFirst()).allSatisfy { $0 < $1 })
expect("100 is a level", PageZoom.steps.contains(PageZoom.standard))

// ⌘+ and ⌘− from every level go one level, and stop at the ends.
for (index, step) in PageZoom.steps.enumerated() {
    let up = index + 1 < PageZoom.steps.count ? PageZoom.steps[index + 1] : step
    let down = index > 0 ? PageZoom.steps[index - 1] : step
    expect("bigger from \(step)", PageZoom.bigger(than: step) == up, "\(PageZoom.bigger(than: step))")
    expect("smaller from \(step)", PageZoom.smaller(than: step) == down, "\(PageZoom.smaller(than: step))")
}
expect("bigger stops at 500", PageZoom.bigger(than: 500) == 500)
expect("smaller stops at 25", PageZoom.smaller(than: 25) == 25)

// A number between levels (a record edited by hand) goes to the next level in the direction asked.
expect("bigger from between levels", PageZoom.bigger(than: 120) == 125 && PageZoom.bigger(than: 101) == 110)
expect("smaller from between levels", PageZoom.smaller(than: 120) == 110 && PageZoom.smaller(than: 99) == 90)
expect("bigger from past the top", PageZoom.bigger(than: 9000) == 500)
expect("smaller from below the bottom", PageZoom.smaller(than: -5) == 25)

// What a saved level is read as: no field is 100, a level is itself, anything else the nearest level (a tie goes up), and nothing is read out of range.
expect("no saved level is 100", PageZoom.level(from: nil) == 100)
expect("a level is itself", PageZoom.steps.allSatisfy { PageZoom.level(from: $0) == $0 })
expect("a number between levels is the nearest", PageZoom.level(from: 118) == 125 && PageZoom.level(from: 112) == 110 && PageZoom.level(from: 34) == 33)
expect("a tie goes up", PageZoom.level(from: 105) == 110 && PageZoom.level(from: 29) == 33 && PageZoom.level(from: 85) == 90)
expect("below the bottom is 25", PageZoom.level(from: 0) == 25 && PageZoom.level(from: -40) == 25 && PageZoom.level(from: Int.min) == 25)
expect("past the top is 500", PageZoom.level(from: 501) == 500 && PageZoom.level(from: Int.max) == 500)

// What is saved: nothing at 100.
expect("100 saves nothing", PageZoom.saved(100) == nil)
expect("another level is saved as it is", PageZoom.steps.filter { $0 != 100 }.allSatisfy { PageZoom.saved($0) == $0 })

// What the bar says.
expect("100 says nothing", PageZoom.label(100) == nil)
expect("another level says its percent", PageZoom.label(125) == "125%" && PageZoom.label(25) == "25%")

// The script.
expect("100 removes the property", PageZoom.script(percent: 100).contains("removeProperty('zoom')") && !PageZoom.script(percent: 100).contains("style.zoom="))
let expected: [Int: String] = [25: "0.25", 33: "0.33", 50: "0.50", 67: "0.67", 75: "0.75", 80: "0.80", 90: "0.90", 110: "1.10", 125: "1.25", 150: "1.50", 175: "1.75",
                               200: "2.00", 250: "2.50", 300: "3.00", 400: "4.00", 500: "5.00"]
for (percent, factor) in expected.sorted(by: { $0.key < $1.key }) {
    expect("\(percent) sets zoom \(factor)", PageZoom.script(percent: percent).contains("e.style.zoom='\(factor)'"), PageZoom.script(percent: percent))
}
expect("every level has a script", Set(PageZoom.steps).subtracting(expected.keys) == [100])
expect("the script waits for a root element", PageZoom.script(percent: 125).contains("if(e){") && PageZoom.script(percent: 100).contains("if(e){"))
expect("the script is one expression that runs itself", PageZoom.script(percent: 125).hasPrefix("(function(){") && PageZoom.script(percent: 125).hasSuffix("})()"))
expect("the script is the nearest level's", PageZoom.script(percent: 118) == PageZoom.script(percent: 125))
expect("no script holds a double quote or a line break", PageZoom.steps.allSatisfy { !PageZoom.script(percent: $0).contains("\"") && !PageZoom.script(percent: $0).contains("\n") })

if failures > 0 {
    FileHandle.standardError.write(Data("check-zoom: \(failures) of \(cases) cases failed\n".utf8))
    exit(1)
}
print("check-zoom: \(cases) cases passed")
