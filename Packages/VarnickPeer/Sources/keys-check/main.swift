import Foundation
import VarnickPeer

// `make check-keys`: which keys move the launcher's selection before the search field sees them (`LauncherKeys`, Packages/VarnickPeer) over made-up presses, with no Varnick. Neither Varnick
// nor this package has a test target; this is how `check-first-run` works. One `error:` line a failed case, exit 1 if there was any.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-keys: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

func step(_ code: Int, mods: Bool = false, composing: Bool = false, renaming: Bool = false) -> Int? {
    LauncherKeys.step(keyCode: code, hasModifiers: mods, composing: composing, renaming: renaming)
}

// The key codes are the hardware's, which the monitor reads (kVK_UpArrow, kVK_DownArrow).
expect("↑ moves the selection up", step(126) == -1)
expect("↓ moves the selection down", step(125) == 1)

// Everything that is not an arrow goes on to the field: typing, ↩, ⇥, esc, ← and →.
let others = [0, 1, 2, 13, 36, 48, 49, 51, 53, 123, 124, 76, 117]
expect("no other key moves the selection", others.allSatisfy { step($0) == nil }, "\(others.filter { step($0) != nil })")

// A chord is the field's or has its own handler: ⌘↑ goes to the start of the text, ⇧↑ extends the selection.
expect("an arrow with ⌘, ⌥, ⌃ or ⇧ held is left to the field", step(126, mods: true) == nil && step(125, mods: true) == nil)

// Marked text of an input method: its candidates are chosen with the arrows.
expect("an arrow while an input method composes is the input method's", step(126, composing: true) == nil && step(125, composing: true) == nil)

// A Space being renamed has a field of its own.
expect("an arrow while a Space is renamed is the rename field's", step(126, renaming: true) == nil && step(125, renaming: true) == nil)

// Held down, ↓ repeats: each repeat is one more step, never a bigger one.
expect("a repeat is one step", (0..<5).allSatisfy { _ in step(125) == 1 })

if failures > 0 {
    FileHandle.standardError.write(Data("check-keys: \(failures) of \(cases) cases failed\n".utf8))
    exit(1)
}
print("check-keys: \(cases) cases passed")
