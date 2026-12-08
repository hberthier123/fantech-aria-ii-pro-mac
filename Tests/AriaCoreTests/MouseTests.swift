import XCTest
@testable import AriaCore

final class MouseTests: XCTestCase {
    func testSensorRecords() throws {
        XCTAssertEqual(Record.dpi(800), [15, 15, 0, 55])
        for dpi in stride(from: 50, through: 26000, by: 50) {
            XCTAssertEqual(try Record.decodeDPI(Record.dpi(dpi)), dpi)
        }
        XCTAssertThrowsError(try Record.decodeDPI([15, 15, 0, 0]))
        XCTAssertThrowsError(try Record.decodeDPI(Record.checked([15, 7, 0])))
    }

    func testReadReplyMustMatchRequest() {
        let request = Packet.request(8, address: 10, length: 10, data: [])
        let captured: [UInt8] = [8,8,0,0,10,10,1,84,15,15,0,55,7,7,0,71,50]
        XCTAssertTrue(Packet.matches(captured, request: request))
        var corrupt = captured
        corrupt[7] = 0
        XCTAssertFalse(Packet.matches(corrupt, request: request))
        XCTAssertFalse(Packet.matches(captured, request: Packet.request(8, address: 0, length: 10, data: [])))
        XCTAssertFalse(Packet.matches(captured, request: Packet.request(8, address: 10, length: 4, data: [])))
    }

    func testEditsOnlyTouchRequestedRecords() throws {
        let old = MouseSettings(pollingRate: 1000, stageCount: 1, activeStage: 0,
                                dpi: [800, 400, 1600, 3200], liftOff: 1, debounce: 8,
                                motionSync: false, angleSnapping: false, rippleControl: false)
        XCTAssertTrue(Mouse.changes(from: old, to: old).isEmpty)
        var new = old
        new.stageCount = 4
        new.activeStage = 1
        new.dpi[1] = 26000
        new.pollingRate = 8000
        XCTAssertThrowsError(try new.validate(maxRate: 1000))
        try new.validate(maxRate: 8000)
        let changes = Mouse.changes(from: old, to: new)
        XCTAssertEqual(changes.map { $0.address }, [16, 2, 0])
        XCTAssertEqual(changes.map { $0.bytes }, [[7, 7, 136, 191], [4, 81, 1, 84], [64, 21]])
        new.stageCount = 1
        XCTAssertThrowsError(try new.validate(maxRate: 8000))
    }

    func testReceiverRoundTrip() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ARIA_TEST_MOUSE"] == "1")
        let original = try Mouse.read()
        var trial = original.settings
        let stage = trial.activeStage
        trial.dpi[stage] = trial.dpi[stage] == 26000 ? 25950 : trial.dpi[stage] + 50
        trial.pollingRate = trial.pollingRate == original.maxRate ? 500 : original.maxRate
        trial.stageCount = trial.stageCount == 4 ? 3 : 4
        trial.activeStage = trial.activeStage == 0 ? 1 : 0
        trial.debounce = trial.debounce == 20 ? 19 : trial.debounce + 1
        trial.liftOff = trial.liftOff == 1 ? 2 : 1
        trial.motionSync.toggle()
        trial.angleSnapping.toggle()
        trial.rippleControl.toggle()
        // Restore even if a write succeeded and its acknowledgement was lost.
        defer {
            do {
                let observed = try Mouse.read()
                guard observed.deviceID == original.deviceID, observed.profile == original.profile,
                      observed.radioAddress == original.radioAddress else { throw Record.invalid }
                XCTAssertEqual(try Mouse.apply(original.settings, to: observed).settings, original.settings)
            } catch { XCTFail("Restoring settings failed: \(error)") }
        }
        let saved = try Mouse.apply(trial, to: original)
        XCTAssertEqual(saved.settings, trial)
        XCTAssertEqual(try Mouse.read().settings, trial)
    }
}
