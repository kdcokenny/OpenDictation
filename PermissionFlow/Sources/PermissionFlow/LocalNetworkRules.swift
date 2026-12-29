import Collaboration
import Foundation

struct LocalNetworkRules {
    static var ofThisUser: LocalNetworkRules? {
        guard let archive = try? Data(contentsOf: URL(filePath: "/Library/Preferences/com.apple.networkextension.plist")),
              let user = userID else { return nil }
        return LocalNetworkRules(archive: archive, user: user)
    }

    private static let userID = CBUserIdentity(posixUID: getuid(), authority: .default())?.uniqueIdentifier

    private let rules: [LocalNetworkRule]

    init?(archive: Data, user: UUID) {
        guard let plist = try? PropertyListSerialization.propertyList(from: archive, format: nil) as? [String: Any],
              let configurations = plist["$top"] as? [String: Any],
              let reader = try? NSKeyedUnarchiver(forReadingFrom: archive) else { return nil }
        reader.requiresSecureCoding = false
        reader.setClass(LocalNetworkConfiguration.self, forClassName: "NEConfiguration")
        reader.setClass(LocalNetworkRuleList.self, forClassName: "NEPathController")
        reader.setClass(LocalNetworkRule.self, forClassName: "NEPathRule")
        let ofUser = configurations.keys.lazy.filter { UUID(uuidString: $0) != nil }
            .compactMap { reader.decodeObject(forKey: $0) as? LocalNetworkConfiguration }
            .first { $0.name == "com.apple.preferences.networkprivacy-\(user.uuidString)" }
        guard let rules = ofUser?.pathController?.rules, !rules.isEmpty else { return nil }
        self.rules = rules
    }

    func decision(on program: SignedProgram) -> Decision {
        let own = rules.filter { $0.identifier == program.identifier && ($0.path ?? program.path) == program.path }
        guard !own.isEmpty, own.allSatisfy(\.isDecided) else { return .undecided }
        return own.contains(where: \.isDenied) ? .denied : .allowed
    }
}

final class LocalNetworkConfiguration: NSObject, NSCoding {
    let name: String?
    let pathController: LocalNetworkRuleList?

    init(coder: NSCoder) {
        name = coder.decodeObject(forKey: "Name") as? String
        pathController = coder.decodeObject(forKey: "PathController") as? LocalNetworkRuleList
    }

    func encode(with coder: NSCoder) {}
}

final class LocalNetworkRuleList: NSObject, NSCoding {
    let rules: [LocalNetworkRule]

    init(coder: NSCoder) {
        rules = coder.decodeObject(forKey: "Rules") as? [LocalNetworkRule] ?? []
    }

    func encode(with coder: NSCoder) {}
}

final class LocalNetworkRule: NSObject, NSCoding {
    let identifier: String?
    let path: String?
    let isDecided: Bool
    let isDenied: Bool

    init(coder: NSCoder) {
        identifier = coder.decodeObject(forKey: "SigningIdentifier") as? String
        path = (coder.decodeObject(forKey: "Path") as? String).map { URL(filePath: $0).realPath }
        isDecided = coder.decodeBool(forKey: "MulticastPreferenceSet")
        isDenied = coder.decodeBool(forKey: "DenyMulticast")
    }

    func encode(with coder: NSCoder) {}
}
