import XCTest
@testable import OpenDictation

final class ContextDetectorTests: XCTestCase {

    func testRecognizesDeveloperApps() {
        let bundleIDs = [
            "com.visualstudio.code.oss",
            "com.vscodium",
            "com.vscodium.VSCodiumInsiders",
            "io.alacritty",
            "org.alacritty",
            "com.jetbrains.intellij",
            "com.jetbrains.intellij.ce",
            "com.jetbrains.pycharm",
            "com.jetbrains.pycharm.ce"
        ]
        for bundleID in bundleIDs {
            XCTAssertEqual(ContextDetector.profile(forBundleID: bundleID), .code, bundleID)
        }
    }

    func testOtherAppsUseProse() {
        for bundleID in ["com.apple.TextEdit", "com.vscodium.other", "org.alacritty.other", nil] {
            XCTAssertEqual(
                ContextDetector.profile(forBundleID: bundleID),
                .prose,
                bundleID ?? "no frontmost app"
            )
        }
    }
}
