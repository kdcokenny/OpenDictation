import AppKit

public struct FlowContent {
    public struct Row: Identifiable, Decodable {
        public let permission: Permission
        public let purpose: String
        public var id: Permission { permission }

        public init(_ permission: Permission, purpose: String) {
            self.permission = permission
            self.purpose = purpose
        }
    }

    public let appName: String
    public let appURL: URL
    public let subtitle: String
    public let rows: [Row]
    public var networkHelper: NetworkHelper?
    public let disclosure: String
    public let learnMore: URL

    public init(
        appName: String = Bundle.main.nameInSystemSettings,
        appURL: URL = Bundle.main.bundleURL,
        subtitle: String,
        rows: [Row],
        networkHelper: NetworkHelper? = nil,
        disclosure: String,
        learnMore: URL
    ) {
        self.appName = appName
        self.appURL = appURL
        self.subtitle = subtitle
        self.rows = rows
        self.networkHelper = networkHelper
        self.disclosure = disclosure
        self.learnMore = learnMore
    }

    func nameInSystemSettings(for permission: Permission) -> String {
        permission == .localNetwork ? networkHelper?.nameInSystemSettings ?? appName : appName
    }
}

extension FlowContent: Decodable {
    private enum Key: CodingKey { case subtitle, rows, disclosure, learnMore }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        self.init(
            subtitle: try values.decode(String.self, forKey: .subtitle),
            rows: try values.decode([Row].self, forKey: .rows),
            disclosure: try values.decode(String.self, forKey: .disclosure),
            learnMore: try values.decode(URL.self, forKey: .learnMore)
        )
    }
}

public extension Bundle {
    var nameInSystemSettings: String {
        ["CFBundleDisplayName", "CFBundleName"].lazy.compactMap { self.object(forInfoDictionaryKey: $0) as? String }.first
            ?? bundleURL.deletingPathExtension().lastPathComponent
    }
}
