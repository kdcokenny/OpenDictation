import Foundation

public struct NetworkHelper {
    public let program: URL
    public let ask: @MainActor () -> Void

    public init(program: URL, ask: @escaping @MainActor () -> Void) {
        self.program = program
        self.ask = ask
    }

    var nameInSystemSettings: String {
        (program.pathExtension == "app" ? program.deletingPathExtension() : program).lastPathComponent
    }
}
