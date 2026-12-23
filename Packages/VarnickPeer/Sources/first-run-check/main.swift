import Foundation
import VarnickPeer

// `make check-first-run`: the small rules of a stranger's first hour (`FirstRun`, Packages/VarnickPeer; step 7 of released-but-not-launched) over made-up values, with no
// Varnick: what a pane's shell is given from the app's own environment, the line on the empty panel, when Open at login warns, and what Settings › Peers says of an
// installed copy. Neither Varnick nor this package has a test target; this is how `check-update` works. One `error:` line a failed case, exit 1 if there was any.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-first-run: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

// MARK: A pane's environment

let launchd = ["TMPDIR": "/var/folders/ab/cd/T/", "SSH_AUTH_SOCK": "/private/tmp/com.apple.launchd.x/Listeners", "SHELL": "/bin/fish", "PATH": "/usr/bin", "CLAUDECODE": "1",
               "VARNICK_PANE_ID": "stale", "ANTHROPIC_API_KEY": "secret"]
let carried = FirstRun.paneVariables(inherited: launchd, shell: "/bin/zsh")
expect("SHELL is the shell that is started, not the app's own", carried.contains("SHELL=/bin/zsh") && !carried.contains("SHELL=/bin/fish"), "\(carried)")
expect("TMPDIR and the agent's socket are carried", carried.contains("TMPDIR=/var/folders/ab/cd/T/") && carried.contains("SSH_AUTH_SOCK=/private/tmp/com.apple.launchd.x/Listeners"), "\(carried)")
expect("nothing else of the app's environment goes", carried.count == 3, "\(carried)")
expect("a variable the app lacks is left out, SHELL stays", FirstRun.paneVariables(inherited: [:], shell: "/bin/zsh") == ["SHELL=/bin/zsh"])
expect("an empty value is left out", FirstRun.paneVariables(inherited: ["TMPDIR": "", "SSH_AUTH_SOCK": "/s"], shell: "/bin/zsh") == ["SHELL=/bin/zsh", "SSH_AUTH_SOCK=/s"])
expect("a value that would split the entry is left out", FirstRun.paneVariables(inherited: ["TMPDIR": "/a\nPATH=/evil"], shell: "/bin/zsh") == ["SHELL=/bin/zsh"])

// MARK: The line under the empty launcher

expect("the hint names the hotkey as set and the menu bar icon", FirstRun.hint(hotkey: "⌃Space") == "⌃Space shows and hides Varnick from any app. The Varnick icon in the menu bar opens it too.")
expect("a rebound hotkey is named as it is now", FirstRun.hint(hotkey: "⌥⌘K").hasPrefix("⌥⌘K shows"))
expect("with no hotkey bound only the icon is named", FirstRun.hint(hotkey: nil) == "The Varnick icon in the menu bar opens Varnick." && FirstRun.hint(hotkey: "") == FirstRun.hint(hotkey: nil))
expect("the hint is one line, with no em dash", !FirstRun.hint(hotkey: "⌃Space").contains("\n") && !FirstRun.hint(hotkey: "⌃Space").contains("\u{2014}"))

// MARK: The welcome card

let fresh = FirstRun.welcomeAtLaunch(dismissed: nil, hasPriorState: false)
expect("a first run, with nothing stored and no earlier install, shows the card and stores it as not dismissed", fresh.up && fresh.store == false, "\(fresh)")
let upgrading = FirstRun.welcomeAtLaunch(dismissed: nil, hasPriorState: true)
expect("an existing install upgrading never sees the card, and is stored as dismissed so it never does", !upgrading.up && upgrading.store == true, "\(upgrading)")
let notYet = FirstRun.welcomeAtLaunch(dismissed: false, hasPriorState: false)
expect("a card not dismissed is up again at the next launch, and nothing is stored", notYet.up && notYet.store == nil, "\(notYet)")
expect("a card not dismissed stays up even where earlier state exists now", FirstRun.welcomeAtLaunch(dismissed: false, hasPriorState: true) == notYet)
let gone = FirstRun.welcomeAtLaunch(dismissed: true, hasPriorState: false)
expect("a dismissed card is never up again, with or without earlier state", !gone.up && gone.store == nil && FirstRun.welcomeAtLaunch(dismissed: true, hasPriorState: true) == gone, "\(gone)")
expect("the card offers the four first things, in order", FirstRun.WelcomeStep.allCases.map(\.rawValue) == ["claude", "split", "board", "scratch"])
let welcomeWords = [FirstRun.welcomeTitle, FirstRun.welcomeDismiss, FirstRun.welcomeAgain, FirstRun.welcomeSplitFailed] + FirstRun.welcomeLines + FirstRun.WelcomeStep.allCases.flatMap { [$0.title, $0.note] }
expect("the card's words are plain, one line each, with no em dash", welcomeWords.allSatisfy { !$0.isEmpty && !$0.contains("\n") && !$0.contains("\u{2014}") && !$0.contains("\u{2013}") }, "\(welcomeWords)")
expect("each step's title is short and its note is one sentence", FirstRun.WelcomeStep.allCases.allSatisfy { $0.title.count <= 24 && $0.note.hasSuffix(".") && !$0.note.dropLast().contains(".") })

// MARK: Open at login

expect("a copy never registered says nothing, even when the status reads not found", FirstRun.loginItemNote(status: .notFound, switchTried: false) == nil)
expect("not found after the switch was tried is the warning", FirstRun.loginItemNote(status: .notFound, switchTried: true) == .notFound)
expect("waiting for approval is always said", FirstRun.loginItemNote(status: .requiresApproval, switchTried: false) == .needsApproval && FirstRun.loginItemNote(status: .requiresApproval, switchTried: true) == .needsApproval)
expect("enabled and not registered say nothing", [true, false].allSatisfy { FirstRun.loginItemNote(status: .enabled, switchTried: $0) == nil && FirstRun.loginItemNote(status: .notRegistered, switchTried: $0) == nil })

// MARK: Settings › Peers, This Mac

let line = FirstRun.installedBuildLine(version: "2026.12.2", build: "20261202.0930", commit: "53ffdbce4acc7b7a8f5cffbb7505238c4879249e", protocolVersion: 35)
expect("an installed copy's line has its version, build, commit and protocol", line == "Varnick 2026.12.2 (build 20261202.0930) · commit 53ffdbc · protocol 35 · updates itself: Settings › Updates", line)
expect("and says nothing of origin/main or fetching", !line.contains("origin") && !line.contains("fetch"))
expect("what isn't known is left out", FirstRun.installedBuildLine(version: nil, build: nil, commit: nil, protocolVersion: nil) == "Varnick · updates itself: Settings › Updates")

// MARK: Settings › Peers, the origin/main row

expect("a checkout keeps the row, with or without paired Macs", [true, false].allSatisfy { FirstRun.originRowDetail(installed: false, hasPairedMacs: $0)?.contains("Each Mac fetches it") == true })
expect("an installed copy with no paired Mac has no row", FirstRun.originRowDetail(installed: true, hasPairedMacs: false) == nil)
let installedRow = FirstRun.originRowDetail(installed: true, hasPairedMacs: true) ?? ""
expect("an installed copy with a paired Mac has a row that speaks of the paired Macs and hosts, not of itself", installedRow.hasPrefix("A paired Mac or host that runs from a checkout") && !installedRow.contains("Each Mac"), installedRow)

// MARK: An app pane with no Bun

expect("the app script's shell saying it found no bun is Bun missing", FirstRun.bunIsMissing(appOutput: "zsh:1: command not found: bun\n"))
expect("whatever the shell printed first", FirstRun.bunIsMissing(appOutput: "compinit: insecure directories\r\nzsh:1: command not found: bun\r\n"))
expect("another command not found is not", !FirstRun.bunIsMissing(appOutput: "zsh:1: command not found: bunx\n") && !FirstRun.bunIsMissing(appOutput: "zsh:1: command not found: node\n"))
expect("an app that only prints the words is not", !FirstRun.bunIsMissing(appOutput: "error: command not found: bun\n") && !FirstRun.bunIsMissing(appOutput: ""))

if failures > 0 {
    FileHandle.standardError.write(Data("check-first-run: \(failures) of \(cases) cases failed\n".utf8))
    exit(1)
}
print("check-first-run: \(cases) cases passed")
