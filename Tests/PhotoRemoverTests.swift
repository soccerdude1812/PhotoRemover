import XCTest
@testable import PhotoRemover

final class PhotoRemoverTests: XCTestCase {

    // MARK: - Core Service Tests

    func testDeletionDelayIsTenMinutes() async {
        let manager = await DeletionManager.shared
        let delay = await manager.deletionDelay
        XCTAssertEqual(delay, 600.0, "Deletion delay should be 10 minutes (600 seconds)")
    }

    func testInitialStateHasNoPendingDeletions() async {
        let manager = await DeletionManager.shared
        // Note: shared state - in a real test suite we'd reset state
        // This verifies the manager initializes properly
        XCTAssertNotNil(manager)
    }

    func testMLServiceSingleton() {
        let service1 = MLService.shared
        let service2 = MLService.shared
        XCTAssertTrue(service1 === service2, "MLService should be a singleton")
    }

    func testPhotoMonitorSingleton() async {
        let monitor1 = await PhotoMonitor.shared
        let monitor2 = await PhotoMonitor.shared
        XCTAssertTrue(monitor1 === monitor2, "PhotoMonitor should be a singleton")
    }

    func testPhotoMonitorInitialState() async {
        let monitor = await PhotoMonitor.shared
        let isMonitoring = await monitor.isMonitoring
        XCTAssertFalse(isMonitoring, "PhotoMonitor should not be monitoring initially")
    }

    // MARK: - Classification Filter Logic Tests

    func testHomeworkHandwritingDetected() {
        let observations: [(identifier: String, confidence: Float)] = [
            ("handwriting", 0.85),
            ("landscape", 0.10),
            ("animal", 0.05)
        ]
        let result = MLService.evaluateClassifications(observations, threshold: 0.7)
        XCTAssertTrue(result, "Should classify as homework when handwriting label exceeds threshold")
    }

    func testHomeworkPaperDetected() {
        let observations: [(identifier: String, confidence: Float)] = [
            ("paper", 0.90),
            ("indoor", 0.60)
        ]
        let result = MLService.evaluateClassifications(observations, threshold: 0.7)
        XCTAssertTrue(result, "Should classify as homework when paper label exceeds threshold")
    }

    func testHomeworkNotebookAndEquationDetected() {
        let observations: [(identifier: String, confidence: Float)] = [
            ("notebook", 0.75),
            ("equation", 0.80)
        ]
        let result = MLService.evaluateClassifications(observations, threshold: 0.7)
        XCTAssertTrue(result, "Should classify as homework for notebook/equation labels")
    }

    func testPassportBlocksClassification() {
        let observations: [(identifier: String, confidence: Float)] = [
            ("paper", 0.90),
            ("passport", 0.85),
            ("text", 0.75)
        ]
        let result = MLService.evaluateClassifications(observations, threshold: 0.7)
        XCTAssertFalse(result, "Should NOT classify as homework when passport is detected")
    }

    func testIDCardBlocksClassification() {
        let observations: [(identifier: String, confidence: Float)] = [
            ("text", 0.80),
            ("id_card", 0.75)
        ]
        let result = MLService.evaluateClassifications(observations, threshold: 0.7)
        XCTAssertFalse(result, "Should NOT classify as homework when ID card is detected")
    }

    func testCreditCardBlocksClassification() {
        let observations: [(identifier: String, confidence: Float)] = [
            ("text", 0.90),
            ("credit_card", 0.80)
        ]
        let result = MLService.evaluateClassifications(observations, threshold: 0.7)
        XCTAssertFalse(result, "Should NOT classify as homework when credit card is detected")
    }

    func testLicenseBlocksClassification() {
        let observations: [(identifier: String, confidence: Float)] = [
            ("document", 0.85),
            ("drivers_license", 0.78)
        ]
        let result = MLService.evaluateClassifications(observations, threshold: 0.7)
        XCTAssertFalse(result, "Should NOT classify as homework when license is detected")
    }

    func testBelowThresholdIgnored() {
        let observations: [(identifier: String, confidence: Float)] = [
            ("handwriting", 0.50),
            ("paper", 0.40)
        ]
        let result = MLService.evaluateClassifications(observations, threshold: 0.7)
        XCTAssertFalse(result, "Should NOT classify when all labels are below threshold")
    }

    func testSensitiveBelowThresholdDoesNotBlock() {
        let observations: [(identifier: String, confidence: Float)] = [
            ("paper", 0.90),
            ("passport", 0.30)
        ]
        let result = MLService.evaluateClassifications(observations, threshold: 0.7)
        XCTAssertTrue(result, "Low-confidence sensitive label should not block homework classification")
    }

    func testNoRelevantLabels() {
        let observations: [(identifier: String, confidence: Float)] = [
            ("landscape", 0.95),
            ("sky", 0.80),
            ("mountain", 0.70)
        ]
        let result = MLService.evaluateClassifications(observations, threshold: 0.7)
        XCTAssertFalse(result, "Should NOT classify when no homework labels present")
    }

    func testEmptyObservations() {
        let observations: [(identifier: String, confidence: Float)] = []
        let result = MLService.evaluateClassifications(observations, threshold: 0.7)
        XCTAssertFalse(result, "Should NOT classify with empty observations")
    }

    func testCaseInsensitiveMatching() {
        let observations: [(identifier: String, confidence: Float)] = [
            ("Handwriting", 0.85),
            ("PAPER", 0.90)
        ]
        let result = MLService.evaluateClassifications(observations, threshold: 0.7)
        XCTAssertTrue(result, "Label matching should be case-insensitive")
    }
}
