import Foundation

struct RGBColor: Codable, Equatable, Sendable {
    var r: UInt8
    var g: UInt8
    var b: UInt8

    static let ufoGreen = RGBColor(r: 0, g: 255, b: 100)
    static let presets: [(name: String, value: RGBColor)] = [
        ("빨강", RGBColor(r: 255, g: 0, b: 0)),
        ("초록", RGBColor(r: 0, g: 255, b: 0)),
        ("파랑", RGBColor(r: 0, g: 0, b: 255)),
        ("보라", RGBColor(r: 255, g: 0, b: 255)),
        ("분홍", RGBColor(r: 255, g: 0, b: 80)),
        ("흰색", RGBColor(r: 255, g: 255, b: 255)),
    ]
    var hex: String { String(format: "#%02X%02X%02X", Int(r), Int(g), Int(b)) }
}

enum LightMode: String, Codable, CaseIterable, Sendable {
    case auto, manual
    var title: String { self == .auto ? "자동" : "수동" }
    var symbol: String { self == .auto ? "sensor.fill" : "hand.tap" }
}

enum Brightness: String, Codable, CaseIterable, Sendable {
    case low, medium, high
    var title: String {
        switch self { case .low: "은은하게"; case .medium: "적당하게"; case .high: "환하게" }
    }
    var intensity: Double {
        switch self { case .low: 0.3; case .medium: 0.65; case .high: 1 }
    }
}

struct LightState: Codable, Equatable, Sendable {
    var mode: LightMode = .auto
    var ledOn = false
    var brightness: Brightness = .medium
    var color: RGBColor = .ufoGreen
    var autoOffSeconds = 10
    var distanceCm: Double? = 100
    var remainingSeconds = 0

    var isNear: Bool { distanceCm.map { $0.isFinite && $0 > 0 && $0 <= 40 } ?? false }
    var isValid: Bool {
        [10, 30, 60].contains(autoOffSeconds) &&
        (0...autoOffSeconds).contains(remainingSeconds) &&
        (distanceCm.map { $0.isFinite && $0 > 0 && $0 <= 400 } ?? true)
    }
}

struct LightPatch: Encodable, Sendable {
    var mode: LightMode?
    var ledOn: Bool?
    var brightness: Brightness?
    var autoOffSeconds: Int?
    var color: RGBColor?
}

enum BLEWireError: LocalizedError {
    case invalidPacket, rejected, disconnected, timeout, busy
    var errorDescription: String? {
        switch self {
        case .invalidPacket: "호환되지 않는 BLE 데이터입니다. 앱과 펌웨어 버전을 확인해 주세요."
        case .rejected: "자동 모드에서는 전원과 조명 색상을 직접 변경할 수 없어요."
        case .disconnected: "조명과 연결되지 않았어요."
        case .timeout: "보드의 적용 응답을 받지 못했어요. 상태를 다시 확인해 주세요."
        case .busy: "이전 명령을 처리하고 있어요."
        }
    }
}

struct BLEReport: Sendable {
    let state: LightState
    let acknowledged: UInt16
    let result: UInt8
}

// Fixed-size packets fit the default ATT MTU without JSON fragmentation.
enum BLEWire {
    static let service = "A7E00001-6A0F-4F85-9A76-88F145C95DB2"
    static let command = "A7E00002-6A0F-4F85-9A76-88F145C95DB2"
    static let state = "A7E00003-6A0F-4F85-9A76-88F145C95DB2"

    static func encode(_ patch: LightPatch, sequence: UInt16) throws -> Data {
        guard sequence != 0 else { throw BLEWireError.invalidPacket }
        var b = [UInt8](repeating: 0, count: 11)
        b[0] = 1; b[1] = UInt8(sequence & 255); b[2] = UInt8(sequence >> 8)
        if let mode = patch.mode { b[3] |= 1; b[4] = mode == .manual ? 1 : 0 }
        if let power = patch.ledOn { b[3] |= 2; b[5] = power ? 1 : 0 }
        if let brightness = patch.brightness {
            b[3] |= 4; b[6] = brightness == .low ? 0 : brightness == .medium ? 1 : 2
        }
        if let color = patch.color { b[3] |= 8; b[7] = color.r; b[8] = color.g; b[9] = color.b }
        if let seconds = patch.autoOffSeconds {
            guard [10, 30, 60].contains(seconds) else { throw BLEWireError.invalidPacket }
            b[3] |= 16; b[10] = UInt8(seconds)
        }
        guard b[3] != 0 else { throw BLEWireError.invalidPacket }
        return Data(b)
    }

    static func decode(_ data: Data) throws -> BLEReport {
        let b = Array(data)
        guard b.count == 14, b[0] == 1, b[1] <= 1, b[2] <= 1, b[3] <= 2,
              [10, 30, 60].contains(Int(b[7])), b[10] <= b[7], b[13] <= 2 else {
            throw BLEWireError.invalidPacket
        }
        let mm = UInt16(b[8]) | UInt16(b[9]) << 8
        guard mm == .max || (20...4000).contains(mm) else { throw BLEWireError.invalidPacket }
        let ack = UInt16(b[11]) | UInt16(b[12]) << 8
        guard (ack == 0) == (b[13] == 0) else { throw BLEWireError.invalidPacket }
        var state = LightState()
        state.mode = b[1] == 0 ? .auto : .manual; state.ledOn = b[2] == 1
        state.brightness = Brightness.allCases[Int(b[3])]
        state.color = RGBColor(r: b[4], g: b[5], b: b[6])
        state.autoOffSeconds = Int(b[7])
        state.distanceCm = mm == .max ? nil : Double(mm) / 10
        state.remainingSeconds = Int(b[10])
        guard state.isValid, (state.mode == .auto && state.ledOn) || state.remainingSeconds == 0 else {
            throw BLEWireError.invalidPacket
        }
        return BLEReport(state: state, acknowledged: ack, result: b[13])
    }
}

// Demo only. Hardware mode always displays the board's authoritative state.
struct DemoController {
    var state = LightState()
    private var lastDetected: TimeInterval?
    private var manualColor = RGBColor.ufoGreen

    mutating func apply(_ patch: LightPatch, now: TimeInterval) {
        let resultingMode = patch.mode ?? state.mode
        guard resultingMode != .auto || (patch.ledOn == nil && patch.color == nil) else { return }
        if let mode = patch.mode, mode != state.mode {
            if state.mode == .manual { manualColor = state.color }
            state.mode = mode
            state.color = mode == .auto ? .ufoGreen : manualColor
            if mode == .auto {
                state.ledOn = state.isNear
                lastDetected = state.isNear ? now : nil
            }
        }
        if state.mode == .manual, let on = patch.ledOn { state.ledOn = on }
        if let brightness = patch.brightness { state.brightness = brightness }
        if let color = patch.color { state.color = color; manualColor = color }
        if let seconds = patch.autoOffSeconds, [10, 30, 60].contains(seconds) {
            state.autoOffSeconds = seconds
        }
        tick(now: now)
    }

    mutating func setDistance(_ distance: Double, now: TimeInterval) {
        state.distanceCm = distance
        tick(now: now)
    }

    mutating func tick(now: TimeInterval) {
        guard state.mode == .auto else { state.remainingSeconds = 0; return }
        if state.isNear { state.ledOn = true; lastDetected = now }
        let elapsed = lastDetected.map { max(0, now - $0) } ?? .infinity
        if elapsed >= Double(state.autoOffSeconds) { state.ledOn = false }
        state.remainingSeconds = state.ledOn ? max(0, Int(ceil(Double(state.autoOffSeconds) - elapsed))) : 0
    }
}
