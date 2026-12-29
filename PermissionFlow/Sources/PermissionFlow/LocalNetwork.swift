import Foundation
import Network

enum LocalNetwork {
    static var decision: Decision {
        guard #available(macOS 15, *) else { return .allowed }
        return LocalNetworkRules.ofThisUser?.decision(on: Bundle.main.bundleIdentifier ?? "") ?? ask()
    }

    @discardableResult
    static func ask() -> Decision {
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
