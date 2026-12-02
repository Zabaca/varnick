import Foundation
import VarnickPeer

// What the release build asks of the self-update rules (ADR 0052; the Makefile's `app-guard` and `app-appcast`, docs/releasing.md). Nothing here is
// run by the app.
//
//   update-tool check-key <SUPublicEDKey>      exits 0 for a 32-byte EdDSA public key, else says why not (the placeholder included)
//   update-tool verify --archive <file> --signature <base64> --public-key <base64>
//                                              exits 0 when the signature is the key's signature of the file (the release key file is the one Info.plist names)
//   update-tool appcast --archive <zip> --signature <base64> --public-key <base64> --short <version> --build <version> --tag <tag> --time <unix seconds>
//                                              prints the appcast for that zip, after checking the signature under the public key
//
// One `error:` line and exit 1 for anything refused.

func refuse(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: update-tool: \(message)\n".utf8))
    exit(1)
}

var arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else { refuse("check-key or appcast") }
arguments.removeFirst()

switch command {
case "check-key":
    guard arguments.count == 1 else { refuse("check-key takes the key as one argument") }
    if let problem = SelfUpdate.keyProblem(arguments[0]) { refuse(problem.description) }

case "verify", "appcast":
    var options: [String: String] = [:]
    var index = 0
    while index < arguments.count {
        let name = arguments[index]
        guard name.hasPrefix("--"), index + 1 < arguments.count else { refuse("\(name) is not an option with a value") }
        options[String(name.dropFirst(2))] = arguments[index + 1]
        index += 2
    }
    func option(_ name: String) -> String {
        guard let value = options[name], !value.isEmpty else { refuse("--\(name) is missing") }
        return value
    }
    let key = option("public-key")
    if let problem = SelfUpdate.keyProblem(key) { refuse(problem.description) }
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: option("archive")), options: .mappedIfSafe) else { refuse("can't read \(option("archive"))") }
    guard let ok = SelfUpdate.signatureVerifies(archive: data, signature: option("signature"), publicKey: key) else { refuse("this platform can't check an EdDSA signature") }
    guard ok else {
        refuse("the signature does not verify under SUPublicEDKey in Info.plist: the private key file is not the release key, or the file changed after it was signed. Nothing was written.")
    }
    if command == "verify" { exit(0) }
    guard let seconds = TimeInterval(option("time")) else { refuse("--time is not a number of seconds") }
    let entry = SelfUpdate.Entry(shortVersion: option("short"), buildVersion: option("build"), tag: option("tag"), length: data.count,
                                 signature: option("signature"), published: Date(timeIntervalSince1970: seconds))
    do {
        FileHandle.standardOutput.write(Data(try SelfUpdate.appcast(entry).utf8))
    } catch {
        refuse("\(error)")
    }

default:
    refuse("unknown command \(command)")
}
