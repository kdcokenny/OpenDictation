import XCTest
@testable import OpenDictation

final class SystemCapabilitiesTests: XCTestCase {
    func testChipGenerationComesFromTheBrandString() {
        XCTAssertEqual(SystemCapabilities.chipGeneration(fromBrand: "Apple M1"), 1)
        XCTAssertEqual(SystemCapabilities.chipGeneration(fromBrand: "Apple M4 Pro"), 4)
        XCTAssertEqual(SystemCapabilities.chipGeneration(fromBrand: "Apple M5 Pro (Virtual)"), 5)
        XCTAssertEqual(SystemCapabilities.chipGeneration(fromBrand: "Apple M10"), 10)
        XCTAssertNil(SystemCapabilities.chipGeneration(fromBrand: "Apple A18 Pro"))
    }

    func testRecommendedTier() {
        XCTAssertEqual(SystemCapabilities(ramGB: 7, chipGeneration: 5).recommendedTier, .tiny)
        XCTAssertEqual(SystemCapabilities(ramGB: 15, chipGeneration: 2).recommendedTier, .base)
        XCTAssertEqual(SystemCapabilities(ramGB: 8, chipGeneration: 2).recommendedTier, .base)
        XCTAssertEqual(SystemCapabilities(ramGB: 16, chipGeneration: 2).recommendedTier, .large)
        XCTAssertEqual(SystemCapabilities(ramGB: 8, chipGeneration: 3).recommendedTier, .large)
        XCTAssertEqual(SystemCapabilities(ramGB: 24, chipGeneration: 5).recommendedTier, .large)
        XCTAssertEqual(SystemCapabilities(ramGB: 24, chipGeneration: nil).recommendedTier, .base)
    }
}
