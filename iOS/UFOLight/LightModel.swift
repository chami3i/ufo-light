import Foundation
import Combine

@MainActor
final class LightModel: ObservableObject {
    @Published private(set) var state = LightState()
    @Published private(set) var isDemo = true
    @Published private(set) var isOnline = false
    @Published private(set) var busy = false
    @Published private(set) var scanning = false
    @Published private(set) var connecting = false
    @Published private(set) var devices: [DiscoveredBoard] = []
    @Published private(set) var message = "데모 모드 · 실제 보드에는 명령을 보내지 않아요."
    @Published var showConnection = false
    private var demo = DemoController()
    private let client = BoardClient()
    private var suspended = false
    var canControl: Bool { !busy && !connecting && (isDemo || isOnline) }
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    var connectionTitle: String { isDemo ? "데모 모드" : isOnline ? "BLE 연결됨" : connecting ? "연결 중" : "보드 찾기" }

    init() {
        client.onDevices = { [weak self] in self?.devices = $0 }
        client.onState = { [weak self] state in
            guard let self, !self.isDemo else { return }
            self.state = state
            if self.client.isReady { self.isOnline = true }
        }
        client.onStatus = { [weak self] ready, scanning, connecting, message in
            guard let self, !self.isDemo else { return }
            self.isOnline = ready; self.scanning = scanning; self.connecting = connecting
            self.message = message
            if ready { self.showConnection = false }
        }
    }
    func setDistance(_ cm: Double) {
        guard isDemo else { return }
        demo.setDistance(cm, now: now); state = demo.state
    }
    func send(_ patch: LightPatch) async {
        guard canControl else { return }
        if isDemo { demo.apply(patch, now: now); state = demo.state; return }
        busy = true
        defer { busy = false }
        do {
            state = try await client.write(patch)
            message = "보드에 설정을 적용했어요."
        } catch BLEWireError.rejected { message = BLEWireError.rejected.localizedDescription }
        catch { isOnline = false; message = error.localizedDescription }
    }
    func startScan() { guard !busy else { return }; isDemo = false; client.startScan() }
    func stopScan() { client.stopScan() }
    func connect(to id: UUID) { guard !busy else { return }; client.connect(to: id) }
    func disconnect() { guard !busy else { return }; client.disconnect() }
    func returnToDemo() {
        guard !busy else { return }
        isDemo = true; client.disconnect()
        demo = DemoController(); state = demo.state
        isOnline = false; scanning = false; connecting = false; devices = []
        message = "데모 모드 · 실제 보드에는 명령을 보내지 않아요."
        showConnection = false
    }
    func setActive(_ active: Bool) {
        suspended = !active
        guard !isDemo else { return }
        if active { client.refresh() }
        else { if scanning { client.stopScan() }; isOnline = false }
    }
    func run() async {
        while !Task.isCancelled {
            if !suspended {
                if isDemo { demo.tick(now: now); state = demo.state }
                else { client.checkFreshness() }
            }
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        }
    }
}
