import Foundation
import VarnickPeer

// `make bench-panes` (Bench.swift): a measure, with no checks yet.
guard CommandLine.arguments.dropFirst().first == "bench" else {
    FileHandle.standardError.write(Data("usage: pane-check bench [--panes N] [--seconds N]\n".utf8))
    exit(2)
}
try MainActor.assumeIsolated { try bench(arguments: Array(CommandLine.arguments.dropFirst(2))) }
