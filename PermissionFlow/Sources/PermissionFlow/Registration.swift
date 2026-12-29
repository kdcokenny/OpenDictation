import Foundation

enum Registration {
    static func forget(_ services: [String]) async {
        guard let app = Bundle.main.bundleIdentifier else { return }
        for service in services { await SystemTool.run("/usr/bin/tccutil", ["reset", service, app]) }
    }
}

enum FreshProcess {
    @discardableResult
    static func isTrusted() async -> Bool { await answer(to: "AXIsProcessTrusted", in: "ApplicationServices") }

    static func mayCaptureTheScreen() async -> Bool { await answer(to: "CGPreflightScreenCaptureAccess", in: "CoreGraphics") }

    private static func answer(to function: String, in framework: String) async -> Bool {
        let question = "ObjC.import('\(framework)'); ObjC.bindFunction('\(function)', ['bool', []]); $.\(function)()"
        return await SystemTool.run("/usr/bin/osascript", ["-l", "JavaScript", "-e", question]) == "true"
    }
}
