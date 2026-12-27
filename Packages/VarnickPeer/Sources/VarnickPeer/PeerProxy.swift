import Foundation

// What the Phone page server's port proxy tells `tabs` (protocol 25, ADR 0035): the server writes a status file at each look, the relay reads
// it and puts each web and app pane's proxied address, or the reason it has none, into the listing. The relay runs once per request and the
// page server runs all the time, so a file is how the one learns what the other holds.

/// The page server's status file (`proxy-status.json` in `SupportFolder`).
public struct PeerProxyStatus: Codable, Equatable, Sendable {
    /// Unix seconds when the server wrote it.
    public var at: Int
    /// The host's tailnet name.
    public var name: String
    /// Why the proxy opens nothing at all (it has no certificate), when that is so, and the command that would fix it, when there is one.
    public var note: String?
    public var command: String?
    /// The ports it holds, for Settings.
    public var ports: [Int]
    /// Each web or app pane the server looked at, by pane id: its proxied address, or why it has none.
    public var panes: [String: Pane]
    /// Where a pane's page is shared from (ADR 0064), a pane's id to be added to it; absent from a server that shares none.
    public var share: String?

    public struct Pane: Codable, Equatable, Sendable {
        public var url: String?
        public var note: String?

        public init(url: String? = nil, note: String? = nil) {
            self.url = url
            self.note = note
        }
    }

    public init(at: Int, name: String, note: String? = nil, command: String? = nil, ports: [Int] = [], panes: [String: Pane] = [:], share: String? = nil) {
        self.at = at
        self.name = name
        self.note = note
        self.command = command
        self.ports = ports
        self.panes = panes
        self.share = share
    }

    /// Older than this, the server is not running; so is a file dated further ahead than this, which no clock skew explains.
    public static let lifetime: TimeInterval = 60
    public static let skew: TimeInterval = 5

    public static var file: URL { SupportFolder.url.appendingPathComponent("proxy-status.json") }

    /// What the server last wrote, or nil when there is no file, it can't be read, or it is older than a minute.
    public static func read(now: Date = Date(), from file: URL = file) -> PeerProxyStatus? {
        guard let data = try? Data(contentsOf: file), let status = try? JSONDecoder().decode(PeerProxyStatus.self, from: data) else { return nil }
        let age = now.timeIntervalSince1970 - TimeInterval(status.at)
        return age < lifetime && age > -skew ? status : nil
    }

    /// Why a pane of a host whose page server isn't running has no proxied address.
    public static let stoppedNote = "The Phone page server isn't running on that machine."
    /// A pane that appeared since the server last looked.
    public static let unseenNote = "The Phone page server hasn't looked at this pane yet."
    /// A server that is running and can't share: a headless host, which has no pages, or one whose app it can't reach.
    public static let noShareNote = "Its Phone page server can't share pages."
}

/// What the port proxy records while it forwards a request that changes something to a custom app's server (`proxy-callers.json` in `SupportFolder`, ADR 0062's amendment):
/// the connection the server sees it on, and the caller's tailnet name from `tailscale whois`. The proxy opens that connection itself and writes the record before any of
/// the request goes through, so nothing an app or a page sends is in it.
public struct PeerProxyCallers: Codable, Equatable, Sendable {
    public struct Connection: Codable, Equatable, Sendable {
        /// The app's port, and the near port and address of the connection to it.
        public var port: Int
        public var from: Int
        public var address: String
        /// Nil when whois gave the caller no name.
        public var node: String?

        public init(port: Int, from: Int, address: String, node: String?) {
            self.port = port
            self.from = from
            self.address = address
            self.node = node
        }
    }

    public var connections: [Connection]

    public init(connections: [Connection]) {
        self.connections = connections
    }

    public static var file: URL { SupportFolder.url.appendingPathComponent("proxy-callers.json") }

    /// The record of the connection from `from` to `port` over `family`, or nil when the proxy has none, or the file can't be read. The newest of them:
    /// a port can be given out again while an older record of it still stands, and the proxy lists them in the order it made them.
    public static func connection(toPort port: Int, from: Int, family: AppMessage.Family, in file: URL = file) -> Connection? {
        guard let data = try? Data(contentsOf: file), let record = try? JSONDecoder().decode(PeerProxyCallers.self, from: data) else { return nil }
        return record.connections.last { $0.port == port && $0.from == from && ($0.address == "::1") == (family == .v6) }
    }
}

public extension PeerPane {
    /// Whether this is a web or app pane at an address only its host can reach: the ones the proxy is for. A page at an outside address loads
    /// from where it is, and one with no address yet has nothing to proxy.
    var isHostLocal: Bool {
        switch kind {
        case .app: return true
        case .web: return PeerProxyAddress.isProxiable(url ?? "")
        default: return false
        }
    }

    /// Fills in `proxy` or `proxyNote` from the page server's status, for a host-local web or app pane. With no status the server isn't running.
    mutating func settleProxy(from status: PeerProxyStatus?) {
        proxy = nil
        proxyNote = nil
        guard isHostLocal else { return }
        guard let status else {
            proxyNote = PeerProxyStatus.stoppedNote
            return
        }
        if let note = status.note {
            proxyNote = note
        } else if let found = status.panes[id.lowercased()] {
            if let url = found.url { proxy = url } else { proxyNote = found.note ?? PeerProxyStatus.unseenNote }
        } else {
            proxyNote = PeerProxyStatus.unseenNote
        }
    }

    /// Whether another machine sees this pane as the host's own page: a web pane at an outside http or https address. A local one is the port proxy's.
    var isShareable: Bool { kind == .web && !PeerPane.isLocalAddress(url ?? "") }

    /// Fills in `share` or `shareNote` from the page server's status, for a shareable pane.
    mutating func settleShare(from status: PeerProxyStatus?) {
        share = nil
        shareNote = nil
        guard isShareable else { return }
        if let base = status?.share {
            share = base + id.lowercased()
        } else {
            shareNote = status == nil ? PeerProxyStatus.stoppedNote : PeerProxyStatus.noShareNote
        }
    }
}

public extension PeerTab {
    /// The tab with each web and app pane told the address another machine shows it at, or why it has none.
    func settingViewAddresses(from status: PeerProxyStatus?) -> PeerTab {
        var tab = self
        tab.panes = tab.panes.map { pane in
            var pane = pane
            pane.settleProxy(from: status)
            pane.settleShare(from: status)
            return pane
        }
        return tab
    }
}

/// What a viewer accepts as a pane's proxied address, and which addresses the proxy is for.
public enum PeerProxyAddress {
    /// A web address at the host's localhost over http: the ones the proxy serves. A blank one has nothing yet, and any other scheme is nobody's.
    public static func isProxiable(_ address: String) -> Bool {
        guard !address.isEmpty, PeerPane.isLocalAddress(address), let scheme = URL(string: address)?.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// A node of the tailnet as `tailscale status` lists it: its full MagicDNS name (lowercase, no final dot) and its addresses.
    public struct Node: Equatable, Sendable {
        public var dnsName: String
        public var addresses: [String]

        public init(dnsName: String, addresses: [String] = []) {
            self.dnsName = dnsName.lowercased()
            self.addresses = addresses
        }

        var label: String { dnsName.split(separator: ".").first.map(String.init) ?? dnsName }
    }

    /// Whether an address a listing sent is the host's own proxy: https, from port 1024, at the full MagicDNS name of the node that peer is. A host's
    /// listing is not trusted to send the viewer anywhere else, and the name is never built from what is typed after `ssh`.
    public static func accepts(_ address: String, forPeer peerAddress: String, in nodes: [Node]) -> Bool {
        guard let url = URL(string: address), url.scheme == "https", url.user == nil, url.password == nil, let port = url.port, port >= 1024,
              let host = url.host?.lowercased(), let node = node(ofPeer: peerAddress, in: nodes) else { return false }
        return host == node.dnsName
    }

    /// Whether an address a listing sent for sharing a pane is the host's own: as `accepts`, and the page of that very pane, with nothing added.
    public static func acceptsShare(_ address: String, pane: String, forPeer peerAddress: String, in nodes: [Node]) -> Bool {
        guard accepts(address, forPeer: peerAddress, in: nodes), let url = URL(string: address) else { return false }
        return url.path == "/shared/" + pane.lowercased() && url.query == nil && url.fragment == nil
    }

    /// The one node a peer's address (as typed after `ssh`: `user@` and `:port` left off) names: by its full name, one of its addresses, or its
    /// first label. Nil when none does, or several do, as an alias from an ssh config would not.
    public static func node(ofPeer peerAddress: String, in nodes: [Node]) -> Node? {
        var host = (peerAddress.split(separator: "@", omittingEmptySubsequences: false).last.map(String.init) ?? "").lowercased()
        if host.hasPrefix("["), let end = host.firstIndex(of: "]") {
            host = String(host[host.index(after: host.startIndex)..<end])
        } else if host.filter({ $0 == ":" }).count == 1, let colon = host.firstIndex(of: ":") {
            host = String(host[..<colon])
        }
        if host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty else { return nil }
        let found = nodes.filter { $0.dnsName == host || $0.addresses.contains(host) || (!host.contains(".") && $0.label == host) }
        return found.count == 1 ? found[0] : nil
    }
}
