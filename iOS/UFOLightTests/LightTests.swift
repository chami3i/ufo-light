import XCTest
@testable import UFOLight

final class LightTests: XCTestCase {
    func testApproachAndTimeout() {
        var demo = DemoController()
        demo.setDistance(40, now: 0)
        XCTAssertTrue(demo.state.ledOn)
        demo.tick(now: 5)
        demo.setDistance(41, now: 6)
        demo.tick(now: 14.9)
        XCTAssertTrue(demo.state.ledOn)
        demo.tick(now: 15)
        XCTAssertFalse(demo.state.ledOn)
    }

    func testContinuousApproachRefreshesTimer() {
        var demo = DemoController()
        demo.setDistance(20, now: 0)
        demo.tick(now: 100)
        XCTAssertTrue(demo.state.ledOn)
        XCTAssertEqual(demo.state.remainingSeconds, 10)
    }

    func testManualIgnoresSensorAndTimeout() {
        var demo = DemoController()
        demo.apply(LightPatch(mode: .manual, ledOn: true), now: 0)
        demo.setDistance(150, now: 1)
        demo.tick(now: 100)
        XCTAssertTrue(demo.state.ledOn)
        demo.apply(LightPatch(ledOn: false), now: 101)
        demo.setDistance(10, now: 102)
        XCTAssertFalse(demo.state.ledOn)
    }

    func testAutoReturnReevaluatesDistance() {
        var demo = DemoController()
        demo.apply(LightPatch(mode: .manual, ledOn: true), now: 0)
        demo.apply(LightPatch(mode: .auto), now: 1)
        XCTAssertFalse(demo.state.ledOn)
        demo.apply(LightPatch(ledOn: true), now: 2)
        XCTAssertFalse(demo.state.ledOn)
    }

    func testShorteningTimerUsesLastDetection() {
        var demo = DemoController()
        demo.apply(LightPatch(autoOffSeconds: 30), now: 0)
        demo.setDistance(10, now: 0)
        demo.setDistance(100, now: 1)
        demo.apply(LightPatch(autoOffSeconds: 10), now: 11)
        XCTAssertFalse(demo.state.ledOn)
    }

    func testAPIValidationAndPartialPatch() throws {
        var state = LightState()
        XCTAssertTrue(state.isValid)
        state.distanceCm = -1
        XCTAssertFalse(state.isValid)
        state.distanceCm = nil
        XCTAssertTrue(state.isValid)
        state.remainingSeconds = 61
        XCTAssertFalse(state.isValid)
        let data = try JSONEncoder().encode(LightPatch(mode: .manual))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        XCTAssertEqual(json, ["mode": "manual"])
    }

    func testBLECommandMatchesFirmwareFixture() throws {
        let patch = LightPatch(mode: .manual, ledOn: true, brightness: .low, autoOffSeconds: 60,
                               color: RGBColor(r: 1, g: 2, b: 3))
        XCTAssertEqual(try BLEWire.encode(patch, sequence: 0x1234), Data([1,0x34,0x12,31,1,1,0,1,2,3,60]))
        XCTAssertThrowsError(try BLEWire.encode(LightPatch(), sequence: 1))
        XCTAssertThrowsError(try BLEWire.encode(LightPatch(mode: .auto), sequence: 0))
        XCTAssertThrowsError(try BLEWire.encode(LightPatch(autoOffSeconds: 11), sequence: 1))
    }

    func testBLEStateMatchesFirmwareFixture() throws {
        let initial = try BLEWire.decode(Data([1,0,0,2,0,255,100,10,255,255,0,0,0,0]))
        XCTAssertNil(initial.state.distanceCm)
        XCTAssertEqual(initial.state.autoOffSeconds, 10)
        let report = try BLEWire.decode(Data([1,1,1,0,1,2,3,60,254,0,0,0x34,0x12,1]))
        XCTAssertEqual(report.state.mode, .manual)
        XCTAssertTrue(report.state.ledOn)
        XCTAssertEqual(report.state.color, RGBColor(r: 1, g: 2, b: 3))
        XCTAssertEqual(report.state.distanceCm, 25.4)
        XCTAssertEqual(report.acknowledged, 0x1234)
        XCTAssertEqual(report.result, 1)
    }

    func testBLERejectsMalformedStatus() throws {
        let valid: [UInt8] = [1,0,0,2,0,255,100,10,255,255,0,0,0,0]
        XCTAssertThrowsError(try BLEWire.decode(Data(valid.dropLast())))
        for (index, value) in [(0,2),(1,2),(2,2),(3,3),(7,11),(10,11),(13,3),(11,1)] {
            var bad = valid; bad[index] = UInt8(value)
            XCTAssertThrowsError(try BLEWire.decode(Data(bad)))
        }
        var bad = valid; bad[8] = 1; bad[9] = 0
        XCTAssertThrowsError(try BLEWire.decode(Data(bad)))
    }

    func testColorPersistsThroughPowerAndModeChanges() {
        var demo = DemoController()
        let purple = RGBColor(r: 168, g: 85, b: 247)
        demo.apply(LightPatch(mode: .manual, color: purple), now: 0)
        XCTAssertFalse(demo.state.ledOn) // Selecting a color must not turn on the light.
        demo.apply(LightPatch(mode: .auto), now: 0)
        demo.setDistance(20, now: 1)
        XCTAssertTrue(demo.state.ledOn)
        XCTAssertEqual(demo.state.color, .ufoGreen)
        demo.setDistance(100, now: 2)
        demo.tick(now: 31)
        XCTAssertFalse(demo.state.ledOn)
        demo.apply(LightPatch(mode: .manual, ledOn: true, brightness: .low), now: 32)
        XCTAssertEqual(demo.state.color, purple)
        XCTAssertEqual(demo.state.brightness, .low)
    }

    func testAutoColorIsFixedAndRejectsAtomicColorPatch() {
        var demo = DemoController()
        demo.apply(LightPatch(brightness: .high, color: RGBColor(r: 255, g: 0, b: 0)), now: 0)
        XCTAssertEqual(demo.state.color, .ufoGreen)
        XCTAssertEqual(demo.state.brightness, .medium) // Entire invalid patch is ignored.
        demo.setDistance(20, now: 1)
        XCTAssertEqual(demo.state.color.hex, "#00FF64")
    }

    func testColorJSONAndInvalidChannelValues() throws {
        let state = LightState()
        XCTAssertEqual(try JSONDecoder().decode(LightState.self, from: JSONEncoder().encode(state)), state)
        let data = try JSONEncoder().encode(LightPatch(color: RGBColor(r: 255, g: 0, b: 128)))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: [String: Int]])
        XCTAssertEqual(json, ["color": ["r": 255, "g": 0, "b": 128]])
        for bad in ["{\"r\":256,\"g\":0,\"b\":0}", "{\"r\":-1,\"g\":0,\"b\":0}", "{\"r\":1.5,\"g\":0,\"b\":0}"] {
            XCTAssertThrowsError(try JSONDecoder().decode(RGBColor.self, from: Data(bad.utf8)))
        }
        XCTAssertEqual(RGBColor(r: 0, g: 255, b: 100).hex, "#00FF64")
    }
}
