import XCTest
import KeyboardShortcuts
@testable import OpenDictation

@MainActor
final class HotkeyTests: XCTestCase {

    private var defaults: UserDefaults!
    private let defaultsSuiteName = "HotkeyTests"
    
    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: defaultsSuiteName)!
        defaults.removePersistentDomain(forName: defaultsSuiteName)
    }
    
    override func tearDown() {
        defaults.removePersistentDomain(forName: defaultsSuiteName)
        defaults = nil
        super.tearDown()
    }
    
    // MARK: - Shortcut Registration
    
    func testDefaultShortcutRegistration() {
        let defaultShortcut = KeyboardShortcuts.Name.toggleDictation.defaultShortcut
        
        XCTAssertEqual(defaultShortcut?.key, .space)
        XCTAssertEqual(defaultShortcut?.modifiers, [.option])
    }
    
    // MARK: - Activation Mode
    
    func testActivationModeDefaultsToToggle() {
        XCTAssertEqual(DictationActivationMode.current(in: defaults), .toggle)
    }

    func testActivationModeReadsStoredHoldValue() {
        defaults.set("hold", forKey: "dictationActivationMode")

        XCTAssertEqual(DictationActivationMode.current(in: defaults), .hold)
        XCTAssertEqual(DictationActivationMode.hold.rawValue, "hold")
    }

    func testInvalidActivationModeFallsBackToToggle() {
        defaults.set("unsupported", forKey: "dictationActivationMode")

        XCTAssertEqual(DictationActivationMode.current(in: defaults), .toggle)
    }
}
