import Foundation
import Network

@MainActor
struct LocalNetwork {
    let helper: NetworkHelper?

    var decision: Decision {
        guard #available(macOS 15, *) else { return .allowed }
        guard let rules = LocalNetworkRules.ofThisUser else { return helper == nil ? Self.touch() : .undecided }
        return SignedProgram(at: helper?.program ?? Bundle.main.bundleURL).map(rules.decision) ?? .undecided
    }

    func ask() {
        if let helper { helper.ask() } else { Self.touch() }
    }

    @discardableResult
    private static func touch() -> Decision {
        let connection = NWConnection(host: "224.0.0.251", port: 9, using: .udp)
        let answer = Answer<Decision>()
        connection.pathUpdateHandler = { path in
            connection.pathUpdateHandler = nil
            answer.give(path.unsatisfiedReason == .localNetworkDenied ? .denied : .allowed)
        }
        connection.start(queue: .global())
        defer { connection.cancel() }
        return answer.wait()
    }
}
